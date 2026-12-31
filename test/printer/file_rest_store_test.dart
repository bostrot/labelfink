import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/label_renderer.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/storage/label_check.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/design/theme.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/file_rest_store.dart';
import 'package:labelfink/printer/p21_printer_service.dart';
import 'package:labelfink/printer/practice_printer.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../features/print/open_print.dart';
import '../support/harness.dart';

/// What is left of a job outlives the app.
void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('labelfink-rests'));
  tearDown(() => folder.deleteSync(recursive: true));

  List<String> files() {
    final jobs = Directory('${folder.path}/jobs');
    if (!jobs.existsSync()) return const [];
    return [for (final file in jobs.listSync()) file.path.split('.').last]
      ..sort();
  }

  /// As after a new start of the app.
  List<PrintOutcome> read() => FileRestStore(folder).rests;

  final label = LabelDocument.text('a', 'Box');
  MonoBitmap page(int number, {int height = 96}) => MonoBitmap(320, height)
    ..set(number, 0)
    ..set(0, height - 1)
    ..set(319, number);
  PrintJob series(int count, {int height = 96}) => PrintJob.series(
    [for (var i = 0; i < count; i++) page(i, height: height)],
    media: LabelMedia.standard,
    density: 9,
    label: label,
    names: [for (var i = 1; i <= count; i++) 'Box $i'],
  );
  PrintJob copies(int count) => PrintJob(
    bitmap: page(3),
    media: LabelMedia.standard,
    copies: count,
    label: label,
  );

  test('everything comes back as it was', () {
    // 90 is not a whole number of bytes for the head.
    const problem = PrintException(
      PrintFailure.printer,
      PrinterStatus.noPaper,
      4,
      6,
      1,
    );
    FileRestStore(folder).keep(
      PrintOutcome(
        series(6, height: 90).from(2, density: 5, anyRoll: true),
        4,
        problem,
      ),
    );
    final rest = read().single;
    expect((rest.done, rest.maybe, rest.total), (4, 1, 6));
    expect(rest.problem!.failure, PrintFailure.printer);
    expect(rest.problem!.status, PrinterStatus.noPaper);
    final job = rest.job;
    expect((job.start, job.density, job.anyRoll), (2, 5, true));
    expect(job.isRest, isTrue);
    expect(job.media, LabelMedia.standard);
    expect(job.names, [for (var i = 1; i <= 6; i++) 'Box $i']);
    expect(labelContent(job.label!), labelContent(label));
    for (var i = 0; i < 6; i++) {
      final now = job.page(i);
      expect((now.width, now.height), (320, 90));
      expect(now.dots, page(i, height: 90).dots, reason: '$i');
    }
  });

  test('equal labels need their dots once', () {
    FileRestStore(folder).keep(PrintOutcome(copies(500), 7));
    final rest = read().single;
    expect((rest.done, rest.total, rest.problem), (7, 500, null));
    expect(rest.job.pages, isNull);
    expect(rest.job.page(499).dots, page(3).dots);
    final size = Directory('${folder.path}/jobs')
        .listSync()
        .whereType<File>()
        .fold(0, (sum, file) => sum + file.lengthSync());
    expect(size, lessThan(20000));
  });

  test('the newest is first, and each can go', () async {
    final store = FileRestStore(folder);
    final (one, two) = (copies(3), copies(5));
    store.keep(PrintOutcome(one, 1));
    await Future<void>.delayed(const Duration(milliseconds: 2));
    store.keep(PrintOutcome(two, 1));
    expect([for (final rest in read()) rest.total], [5, 3]);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    store.keep(PrintOutcome(one.from(1), 2));
    expect(
      [for (final rest in read()) (rest.total, rest.done)],
      [(3, 2), (5, 1)],
    );
    final later = FileRestStore(folder);
    later.drop(later.rests.first.job);
    expect([for (final rest in read()) rest.total], [5]);
  });

  test('a broken one hides no other', () {
    FileRestStore(folder).keep(PrintOutcome(copies(3), 1));
    final jobs = '${folder.path}/jobs';
    File('$jobs/1.json').writeAsStringSync('{"copies": ');
    File('$jobs/1.at').writeAsStringSync('{}');
    File('$jobs/2.json.new').writeAsStringSync('half');
    File('$jobs/3.at').writeAsStringSync('{}');
    expect(read(), hasLength(1));
    expect(files(), ['at', 'json']);
  });

  test('broken ones hide no other, in whatever order they come', () {
    final store = FileRestStore(folder);
    for (var count = 3; count < 8; count++) {
      store.keep(PrintOutcome(copies(count), 1));
    }
    final jobs = Directory('${folder.path}/jobs');
    final whole = {
      for (final file in jobs.listSync().whereType<File>())
        file.path: file.readAsStringSync(),
    };
    final names = [
      for (final path in whole.keys)
        if (path.endsWith('.json')) path.replaceFirst(RegExp(r'json$'), ''),
    ];
    // Each once: the order of the files is up to the disk.
    for (final broken in names) {
      whole.forEach((path, text) => File(path).writeAsStringSync(text));
      File('${broken}json').writeAsStringSync('{"copies": ');
      expect(read(), hasLength(4));
      expect(files(), hasLength(8));
    }
  });

  test('a damaged one does not put its text into the log', () {
    FileRestStore(folder).keep(
      PrintOutcome(
        PrintJob(
          bitmap: page(3),
          media: LabelMedia.standard,
          copies: 3,
          label: LabelDocument.text('a', 'Secret'),
        ),
        1,
      ),
    );
    final file = Directory('${folder.path}/jobs')
        .listSync()
        .whereType<File>()
        .singleWhere((file) => file.path.endsWith('.json'));
    final text = file.readAsStringSync();
    final at = text.indexOf('Secret') + 'Secret'.length;
    file.writeAsStringSync('${text.substring(0, at)}\n${text.substring(at)}');
    final lines = <String?>[];
    final before = debugPrint;
    debugPrint = (line, {wrapWidth}) => lines.add(line);
    addTearDown(() => debugPrint = before);
    expect(read(), isEmpty);
    debugPrint = before;
    expect(lines, isNotEmpty);
    expect(lines.join(), isNot(contains('Secret')));
  });

  test('an unknown reason leaves the labels in question', () {
    FileRestStore(folder).keep(
      PrintOutcome(
        copies(5),
        2,
        const PrintException(
          PrintFailure.uncertain,
          PrinterStatus.unknown,
          2,
          5,
          1,
        ),
      ),
    );
    final file = Directory('${folder.path}/jobs')
        .listSync()
        .whereType<File>()
        .singleWhere((file) => file.path.endsWith('.at'));
    final text = file.readAsStringSync();
    for (final reason in ['"someday"', 'null', '7']) {
      file.writeAsStringSync(text.replaceFirst('"uncertain"', reason));
      final rest = read().single;
      expect((rest.done, rest.maybe), (2, 1), reason: reason);
      expect(rest.problem!.failure, PrintFailure.closed);
    }
  });

  group('when the note cannot be written any more', () {
    File note() =>
        Directory('${folder.path}/jobs')
            .listSync()
            .whereType<File>()
            .singleWhere((file) => file.path.endsWith('.at'));

    test('the old one goes, and a new one may come', () {
      final store = FileRestStore(folder);
      final job = copies(9);
      store.keep(PrintOutcome(job, 2));
      // In the way of the new note, as a full disk would be.
      final block = Directory('${note().path}.new')..createSync();
      final lines = <String?>[];
      final before = debugPrint;
      debugPrint = (line, {wrapWidth}) => lines.add(line);
      addTearDown(() => debugPrint = before);
      store.keep(PrintOutcome(job, 8));
      debugPrint = before;
      // Only what kind of error it was.
      expect(lines, ['The rest is not kept: FileSystemException']);
      // Never "2 of 9": labels 3 to 8 would come twice.
      expect(FileRestStore(folder).rests, isEmpty);
      if (block.existsSync()) block.deleteSync();
      store.keep(PrintOutcome(job, 8));
      expect(read().single.done, 8);
    });

    test('half a file does not stay', () {
      final store = FileRestStore(folder);
      final job = copies(9);
      store.keep(PrintOutcome(job, 2));
      // Written, but it cannot take its place.
      final at = note()..deleteSync();
      Directory('${at.path}/x').createSync(recursive: true);
      store.keep(PrintOutcome(job, 8));
      expect(files(), ['at']);
    });

    test('also when nothing can be deleted', () {
      final store = FileRestStore(folder);
      final job = copies(9);
      store.keep(PrintOutcome(job, 2));
      final jobs = '${folder.path}/jobs';
      Process.runSync('chmod', ['555', jobs]);
      addTearDown(() => Process.runSync('chmod', ['755', jobs]));
      store.keep(PrintOutcome(job, 8));
      Process.runSync('chmod', ['755', jobs]);
      expect(read().where((rest) => rest.done != 8), isEmpty);
    });
  });

  test('a full disk or no folder does not stop the job', () {
    File('${folder.path}/jobs').writeAsStringSync('in the way');
    final store = FileRestStore(folder);
    expect(store.rests, isEmpty);
    store.keep(PrintOutcome(copies(3), 1));
    store.drop(copies(3));
  });

  group('while printing', () {
    Future<void> play(
      WidgetTester tester,
      PrintJob job,
      Future<void> Function(FakeTransport printer, P21PrinterService service)
      body, {
      FoundPrinter? on,
    }) async {
      final fake = FakeTransport(printers: [?on, ...FakeTransport().printers]);
      final service = P21PrinterService(fake, store: FileRestStore(folder));
      service.connect(fake.printers.first).ignore();
      await tester.pump(const Duration(seconds: 2));
      expect(service.state.value.isConnected, isTrue);
      service.print(job).ignore();
      await body(fake, service);
      service.dispose();
      await tester.pump(const Duration(minutes: 5));
    }

    Future<void> until(WidgetTester tester, bool Function() what) async {
      for (var i = 0; i < 6000 && !what(); i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(what(), isTrue);
    }

    testWidgets('closed at any moment, the rest is known', (tester) async {
      await play(tester, series(4), (printer, service) async {
        for (var out = 1; out <= 4; out++) {
          await until(tester, () => printer.prints.length == out);
          await tester.pump(const Duration(milliseconds: 100));
          final rest = read().single;
          expect(rest.problem!.failure, PrintFailure.closed);
          expect(rest.doubt, isTrue);
          // Never said to be out when it may not be, never lost.
          expect(rest.done, lessThan(out));
          expect(rest.done + rest.maybe, out);
          // The one before it is only just out: the roll may have been empty.
          if (out > 1) expect(rest.maybe, greaterThan(1));
          expect(rest.job.names![rest.done], 'Box ${rest.done + 1}');
        }
        await until(tester, () => !service.state.value.printing);
        // The roll may still turn out to be empty.
        expect(service.state.value.settling, isTrue);
        expect(read().single.doubt, isTrue);
        await until(tester, () => !service.state.value.settling);
        expect(read(), isEmpty);
        expect(files(), isEmpty);
      });
    });

    testWidgets('stopped, the rest stays until it is dropped', (tester) async {
      await play(tester, copies(5), (printer, service) async {
        await until(tester, () => printer.prints.length == 2);
        service.stopPrinting();
        await until(tester, () => !service.state.value.printing);
        await until(tester, () => !service.state.value.settling);
        final rest = read().single;
        expect((rest.done, rest.maybe, rest.problem), (2, 0, null));
        service.dropRest(service.state.value.rests.single);
        expect(files(), isEmpty);
      });
    });

    testWidgets('an empty roll after the last label', (tester) async {
      await play(tester, copies(3), (printer, service) async {
        printer
          ..labelsLeft = 2
          ..emptyDelay = const Duration(seconds: 2);
        await until(tester, () => service.state.value.rests.isNotEmpty);
        await tester.pump(const Duration(seconds: 10));
        final now = service.state.value.rests.single;
        final rest = read().single;
        expect((rest.done, rest.maybe), (now.done, now.maybe));
        expect(rest.problem!.failure, now.problem!.failure);
      });
    });

    testWidgets('a rest that is printed is gone', (tester) async {
      FileRestStore(folder).keep(PrintOutcome(copies(3), 1));
      final fake = FakeTransport();
      final service = P21PrinterService(fake, store: FileRestStore(folder));
      final rest = service.state.value.rests.single;
      service.connect(fake.printers.first).ignore();
      await tester.pump(const Duration(seconds: 2));
      expect(service.state.value.rests, hasLength(1));
      service.print(rest.job.from(rest.done)).ignore();
      await until(tester, () => fake.prints.length == 2);
      await tester.pump(const Duration(seconds: 20));
      expect(fake.prints, hasLength(2));
      expect(service.state.value.rests, isEmpty);
      expect(files(), isEmpty);
      service.dispose();
      await tester.pump(const Duration(minutes: 5));
    });

    testWidgets('one label and practice leave nothing', (tester) async {
      await play(tester, copies(1), (printer, service) async {
        await until(tester, () => printer.prints.isNotEmpty);
        expect(files(), isEmpty);
      });
      await play(tester, copies(3), on: practicePrinter, (printer, _) async {
        await until(tester, () => printer.prints.length == 2);
        expect(files(), isEmpty);
      });
    });
  });

  group('after a new start', () {
    late final Harness harness;
    setUpAll(() async => harness = await Harness.load());

    testWidgets('the home screen offers it', (tester) async {
      FileRestStore(folder).keep(
        PrintOutcome(
          series(5),
          2,
          const PrintException(
            PrintFailure.closed,
            PrinterStatus.unknown,
            2,
            5,
            1,
          ),
        ),
      );
      final app = await harness.pump(
        tester,
        at: Routes.home,
        labels: [label],
        rests: FileRestStore(folder),
      );
      await tap(
        tester,
        app,
        find.text('The app was closed while printing'),
        12,
      );
      expect(find.text('Did “Box 3” come out?'), findsOneWidget);
      await tap(tester, app, find.text('No, print the remaining 3'));
      for (var i = 0; i < 500 && app.printer.prints.length < 3; i++) {
        await app.settle(tester, 1);
      }
      await app.settle(tester, 130);
      expect(
        [for (final print in app.printer.prints) print.bitmap.isInk(2, 0)],
        [true, false, false],
      );
      expect(app.printer.prints, hasLength(3));
      expect(files(), isEmpty);
      await app.close(tester);
    });

    group('a deleted label takes its rest along,', () {
      LabelDocument labelOf(String id) => LabelDocument.text(id, 'Box');
      PrintJob of(String id) => PrintJob(
        bitmap: page(3),
        media: LabelMedia.standard,
        copies: 5,
        label: labelOf(id),
      );

      testWidgets('on the screen and on the disk', (tester) async {
        FileRestStore(folder)
          ..keep(PrintOutcome(of('a'), 2))
          ..keep(PrintOutcome(of('b'), 3));
        expect(files(), hasLength(4));
        final app = await harness.pump(
          tester,
          at: Routes.home,
          labels: [labelOf('a'), labelOf('b')],
          rests: FileRestStore(folder),
        );
        // Changing a label is no reason.
        await app.store.save(labelOf('a').copyWith(name: 'New'));
        await app.settle(tester);
        expect(read(), hasLength(2));
        await app.store.delete('a');
        await app.settle(tester);
        expect(read().single.job.label!.id, 'b');
        final context = tester.element(find.byType(Scaffold).last);
        final state = ProviderScope.containerOf(context).read(printerProvider);
        expect(state.rests.single.job.label!.id, 'b');
        await app.close(tester);
      });

      testWidgets('also when it was deleted before the app closed', (
        tester,
      ) async {
        FileRestStore(folder)
          ..keep(PrintOutcome(of('a'), 2))
          ..keep(PrintOutcome(of('b'), 3));
        final app = await harness.pump(
          tester,
          at: Routes.home,
          labels: [labelOf('b')],
          // Nothing else happens that could be the reason.
          printer: null,
          rests: FileRestStore(folder),
        );
        expect(read().single.job.label!.id, 'b');
        await app.close(tester);
      });

      testWidgets('also when it is deleted while it prints', (tester) async {
        final app = await harness.openPrint(
          tester,
          rests: FileRestStore(folder),
        );
        for (var i = 0; i < 3; i++) {
          await tap(tester, app, find.byTooltip('More copies'), 1);
        }
        await tap(tester, app, find.text('Print 4 labels'));
        await app.until(tester, find.text('Label 2 of 4'));
        await app.store.delete('a');
        await tap(tester, app, find.text('Stop after this label'));
        await app.until(tester, find.text('Print 4 labels'));
        await app.settle(tester, 120);
        expect(app.printer.prints.length, inInclusiveRange(1, 3));
        expect(app.store.labels.value, isEmpty);
        expect(files(), isEmpty);
        expect(find.textContaining('Print the remaining'), findsNothing);
        await app.close(tester);
      });
    });

    Future<TestApp> printFour(WidgetTester tester) async {
      final app = await harness.openPrint(tester);
      for (var i = 0; i < 3; i++) {
        await tap(tester, app, find.byTooltip('More copies'), 1);
      }
      return app;
    }

    testWidgets('the label is there from the first one on', (tester) async {
      final app = await printFour(tester);
      final changes = <DateTime?>[];
      app.store.labels.addListener(
        () => changes.add(app.store.labels.value.single.printedAt),
      );
      await tap(tester, app, find.text('Print 4 labels'));
      await app.until(tester, find.text('Label 1 of 4'));
      expect(changes, [null]);
      await app.until(tester, find.text('Label 4 of 4'));
      // Not in between: people leave the app then.
      expect(changes, [null]);
      await app.settle(tester, 150);
      expect(changes, [null, isNotNull]);
      await app.close(tester);
    });

    testWidgets('not when nothing was printed', (tester) async {
      final app = await printFour(tester);
      app.printer.status = PrinterStatus.lidOpen;
      await tap(tester, app, find.text('Print 4 labels'), 30);
      expect(app.printer.prints, isEmpty);
      expect(app.store.labels.value, isEmpty);
      await app.close(tester);
    });

    testWidgets('saving a label draws nothing', (tester) async {
      final drawn = _Counting(harness.renderer());
      Widget view(LabelDocument label) => ProviderScope(
        overrides: [rendererProvider.overrideWithValue(drawn)],
        child: MaterialApp(
          theme: finkTheme(Brightness.light),
          home: LabelView(label: label),
        ),
      );
      await tester.pumpWidget(view(label));
      expect(drawn.count, 1);
      await tester.pumpWidget(
        view(label.copyWith(printedAt: DateTime(2026), pinned: true)),
      );
      await tester.runAsync(() => Future<void>.delayed(Durations.long2));
      await tester.pump();
      expect(drawn.count, 1);
      await tester.pumpWidget(view(LabelDocument.text('a', 'Other')));
      await tester.runAsync(() => Future<void>.delayed(Durations.long2));
      await tester.pump();
      expect(drawn.count, 2);
    });
  });
}

class _Counting implements LabelRenderer {
  _Counting(this._real);

  final LabelRenderer _real;
  int count = 0;

  @override
  Future<MonoBitmap> render(LabelDocument label, {DateTime? today}) {
    count++;
    return _real.render(label, today: today);
  }

  @override
  Future<TextFit?> fit(LabelElement element, {bool onCable = false}) =>
      _real.fit(element, onCable: onCable);

  @override
  Future<void> prepare(Iterable<TextElement> texts, {bool onCable = false}) =>
      _real.prepare(texts, onCable: onCable);

  @override
  Future<double> capital(InkTextStyle style) => _real.capital(style);
}
