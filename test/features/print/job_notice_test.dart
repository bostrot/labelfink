import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/features/print/print_screen.dart';
import 'package:labelfink/features/printer/job_notice.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/practice_printer.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import 'open_print.dart';

const _android = TargetPlatformVariant({TargetPlatform.android});
const _ios = TargetPlatformVariant({TargetPlatform.iOS});

/// The job goes on out of sight, and the notification tells the truth. The
/// Android side of it is tried on an emulator, see docs/plan.md.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final calls = <MethodCall>[];
  var asks = true;
  setUp(() {
    calls.clear();
    asks = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(JobNotice.channel, (call) async {
          calls.add(call);
          return call.method == 'ask' ? asks : null;
        });
  });

  List<Object?> told(String method, [String? what]) => [
    for (final call in calls)
      if (call.method == method)
        what == null ? call.arguments : (call.arguments as Map)[what],
  ];

  Future<TestApp> start(
    WidgetTester tester,
    int count, {
    FoundPrinter printer = const FoundPrinter(id: 'fake-p21', name: 'P21'),
    String language = 'en',
    int labelsLeft = 130,
  }) async {
    final app = await harness.openPrint(
      tester,
      label: LabelDocument.text('a', 'Secret'),
      transport: FakeTransport(printers: [printer])..labelsLeft = labelsLeft,
      printer: printer,
      language: language,
    );
    // Once at the start, for the job before; see below.
    calls.clear();
    for (var i = 1; i < count; i++) {
      await tap(tester, app, find.byIcon(Icons.add_rounded).last, 1);
    }
    await tap(tester, app, find.byIcon(Icons.print_rounded).last);
    final l10n = lookupAppL10n(Locale(language));
    if (count > 1) {
      await app.until(tester, find.text(l10n.printProgress(1, count)));
    }
    return app;
  }

  Future<void> untilPrinted(WidgetTester tester, TestApp app, int count) async {
    for (var i = 0; i < 2000 && app.printer.prints.length < count; i++) {
      await app.settle(tester, 1);
    }
    expect(app.printer.prints, hasLength(count));
  }

  /// No more pictures from here on, as on a phone.
  void leave(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void comeBack(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  Future<void> fromAndroid(WidgetTester tester, String method) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        JobNotice.channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
        (_) {},
      );

  Future<void> untilEnd(WidgetTester tester, TestApp app) async {
    for (var i = 0; i < 2000 && told('end').isEmpty; i++) {
      await app.settle(tester, 1);
    }
    expect(told('end'), hasLength(1));
  }

  testWidgets('counts along, then ends', variant: _android, (tester) async {
    final app = await start(tester, 3);
    expect(told('show'), [
      {
        'channel': 'Printing',
        'title': 'Label 1 of 3',
        'text': null,
        'done': 0,
        'total': 3,
        'stop': 'Stop',
      },
    ]);
    await untilEnd(tester, app);
    // Nothing is left to stop at the last one, and that shows at once.
    expect(told('show', 'title'), ['Label 1 of 3', 'Label 3 of 3']);
    expect(told('show', 'done'), [0, 2]);
    expect(told('show', 'stop'), ['Stop', null]);
    // The app is in front and says it itself.
    expect(told('end', 'title'), [null]);
    await app.close(tester);
  });

  testWidgets(
    'a new number comes at most every 15 seconds',
    variant: _android,
    (tester) async {
      final app = await start(tester, 12);
      final times = <Duration>[];
      final titles = <Object?>[];
      final began = tester.binding.clock.now();
      while (told('end').isEmpty) {
        await app.settle(tester, 1);
        final shown = told('show', 'title');
        if (shown.length == titles.length) continue;
        titles.add(shown.last);
        times.add(tester.binding.clock.now().difference(began));
      }
      expect(app.printer.prints, hasLength(12));
      // The last label, which cannot be stopped, does not wait.
      for (var i = 2; i < times.length - 2; i++) {
        final pause = times[i] - times[i - 1];
        expect(pause.inMilliseconds, inInclusiveRange(14800, 15400));
      }
      // It never stands still for good.
      expect(titles.toSet().length, greaterThan(3));
      expect(titles.last, 'Label 12 of 12');
      await app.close(tester);
    },
  );

  testWidgets('goes on out of sight and says how it ended', variant: _android, (
    tester,
  ) async {
    final app = await start(tester, 3);
    leave(tester);
    await untilEnd(tester, app);
    expect(app.printer.prints, hasLength(3));
    expect(told('end', 'title'), ['Printed']);
    expect(told('end', 'text'), ['3 of 3 labels printed']);
    expect(told('clear'), isEmpty);
    comeBack(tester);
    expect(told('clear'), hasLength(1));
    await app.close(tester);
  });

  testWidgets('stays until the last look at the roll', variant: _android, (
    tester,
  ) async {
    // The third seems to come out, and then the roll turns out to be empty.
    final app = await start(tester, 3, labelsLeft: 3);
    app.printer.emptyDelay = const Duration(seconds: 2);
    leave(tester);
    await untilEnd(tester, app);
    expect(app.printer.prints, hasLength(3));
    expect(told('end', 'title'), ['No labels left']);
    expect(told('end', 'text'), ['2 of 3 labels printed']);
    comeBack(tester);
    await app.close(tester);
  });

  testWidgets('Stop does the same as in the app', variant: _android, (
    tester,
  ) async {
    final app = await start(tester, 5);
    leave(tester);
    await untilPrinted(tester, app, 2);
    await fromAndroid(tester, 'stop');
    expect(told('show', 'text').last, 'Stopping after this label …');
    expect(told('show', 'stop').last, isNull);
    await untilEnd(tester, app);
    final done = app.printer.prints.length;
    expect(done, lessThan(5));
    expect(told('end', 'title'), ['Stopped']);
    expect(told('end', 'text'), ['$done of 5 labels printed']);
    comeBack(tester);
    await app.until(tester, find.text('Print the remaining ${5 - done}'));
    await tap(tester, app, find.text('Print the remaining ${5 - done}'));
    await untilPrinted(tester, app, 5);
    await app.settle(tester, 60);
    expect(app.printer.prints, hasLength(5));
    await app.close(tester);
  });

  group('left right after Print', () {
    var now = DateTime(2026);

    /// Print, and gone before anything is drawn.
    Future<TestApp> startAndLeave(
      WidgetTester tester, {
      bool one = false,
      bool numbered = false,
      FoundPrinter printer = const FoundPrinter(id: 'fake-p21', name: 'P21'),
    }) async {
      now = DateTime(2026);
      final app = await harness.openPrint(
        tester,
        label: LabelDocument.text('a', numbered ? 'Secret 1' : 'Secret'),
        now: () => now,
        printer: printer,
        transport: FakeTransport(printers: [printer]),
      );
      calls.clear();
      if (numbered) await tap(tester, app, find.byType(Switch), 1);
      if (!one) await tap(tester, app, find.byIcon(Icons.add_rounded).last, 1);
      // On the way out already, or the only picture may still get through.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.tap(find.byIcon(Icons.print_rounded).last);
      leave(tester);
      await app.settle(tester, 40);
      expect(app.printer.prints, isEmpty);
      return app;
    }

    for (final one in [true, false]) {
      testWidgets('says that it waits, one: $one', variant: _android, (
        tester,
      ) async {
        final app = await startAndLeave(tester, one: one);
        expect(told('end'), [
          {
            'channel': 'Printing',
            'title': 'Not printed yet',
            'text':
                'You left before the labels were ready. '
                'Open the app to go on.',
          },
        ]);
        now = now.add(const Duration(seconds: 50));
        comeBack(tester);
        expect(told('clear'), hasLength(1));
        await untilPrinted(tester, app, one ? 1 : 2);
        await app.settle(tester, 80);
        await app.close(tester);
      });
    }

    testWidgets('says when it is too late', variant: _android, (tester) async {
      final app = await startAndLeave(tester);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 2));
      expect(told('end', 'title'), ['Not printed yet', 'Not printed']);
      now = now.add(const Duration(minutes: 2));
      comeBack(tester);
      expect(told('clear'), hasLength(1));
      await app.until(tester, find.text('Not printed'));
      await app.settle(tester, 80);
      expect(app.printer.prints, isEmpty);
      // It is said once.
      calls.clear();
      leave(tester);
      await app.settle(tester, 30);
      expect(told('end'), isEmpty);
      comeBack(tester);
      await app.close(tester);
    });

    testWidgets('numbered labels do not come later', variant: _android, (
      tester,
    ) async {
      final app = await startAndLeave(tester, numbered: true);
      now = now.add(const Duration(minutes: 1));
      comeBack(tester);
      await app.until(tester, find.text('Not printed'));
      await app.settle(tester, 80);
      expect(app.printer.prints, isEmpty);
      await app.close(tester);
    });

    testWidgets('after a minute nothing prints by itself', variant: _android, (
      tester,
    ) async {
      final app = await startAndLeave(tester);
      app.printer.status = PrinterStatus.lidOpen;
      now = now.add(const Duration(hours: 3));
      comeBack(tester);
      await app.until(tester, find.text('Not printed'));
      await app.settle(tester, 80);
      expect(app.printer.prints, isEmpty);
      expect(app.store.labels.value, isEmpty);
      expect(told('show'), isEmpty);
      // It does not hide what is in the way of the next one.
      await tap(tester, app, find.text('Print 2 labels'), 30);
      expect(app.printer.prints, isEmpty);
      expect(find.text('Not printed'), findsNothing);
      app.printer.status = PrinterStatus.ready;
      await app.settle(tester, 40);
      // A new tap prints, and only what it says.
      await tap(tester, app, find.text('Print 2 labels'));
      await untilPrinted(tester, app, 2);
      await app.settle(tester, 80);
      expect(app.printer.prints, hasLength(2));
      await app.close(tester);
    });

    testWidgets('practice says nothing', variant: _android, (tester) async {
      final app = await startAndLeave(tester, printer: practicePrinter);
      expect(told('end'), isEmpty);
      comeBack(tester);
      await app.settle(tester, 100);
      await app.close(tester);
    });

    testWidgets('nothing waits, nothing is said', variant: _android, (
      tester,
    ) async {
      final app = await harness.pump(tester, at: Routes.home);
      calls.clear();
      leave(tester);
      await app.settle(tester, 40);
      expect(calls, isEmpty);
      comeBack(tester);
      await app.close(tester);
    });
  });

  testWidgets('an old result goes when the app is opened', variant: _android, (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.home);
    expect(told('clear'), hasLength(1));
    await app.close(tester);
  });

  testWidgets('a lost connection ends it', variant: _android, (tester) async {
    final app = await start(tester, 4);
    leave(tester);
    await untilPrinted(tester, app, 2);
    app.printer.away = true;
    await app.printer.link!.close();
    await untilEnd(tester, app);
    expect(told('end', 'title'), ['The printer stopped answering']);
    expect(told('end', 'text').single, endsWith('of 4 labels printed'));
    comeBack(tester);
    await app.close(tester);
  });

  testWidgets('never says what is on the label', variant: _android, (
    tester,
  ) async {
    final app = await start(tester, 2);
    leave(tester);
    await untilEnd(tester, app);
    expect(
      '${[for (final call in calls) call.arguments]}'.contains('Secret'),
      isFalse,
    );
    comeBack(tester);
    await app.close(tester);
  });

  testWidgets('one label: no question, no notification', variant: _android, (
    tester,
  ) async {
    final app = await start(tester, 1);
    leave(tester);
    await untilPrinted(tester, app, 1);
    await app.settle(tester, 80);
    expect(calls, isEmpty);
    comeBack(tester);
    await app.close(tester);
  });

  testWidgets('one label: an error out of sight is told', variant: _android, (
    tester,
  ) async {
    final app = await start(tester, 1);
    leave(tester);
    await app.printer.link!.close();
    await untilEnd(tester, app);
    expect(told('show'), isEmpty);
    expect(told('end', 'title'), ['The printer stopped answering']);
    comeBack(tester);
    await app.close(tester);
  });

  testWidgets('asks once, and prints after a no', variant: _android, (
    tester,
  ) async {
    final app = await start(tester, 2);
    expect(told('ask'), hasLength(1));
    // Android shows the running job before the question.
    expect(calls.first.method, 'show');
    await untilPrinted(tester, app, 2);
    await app.settle(tester, 80);
    expect(app.settings.read().noticeAsked, isTrue);
    await tap(tester, app, find.byIcon(Icons.add_rounded).last, 1);
    await tap(tester, app, find.byIcon(Icons.print_rounded).last);
    // The notification of a new job does not wait for the one before.
    await app.until(tester, find.text('Label 1 of 3'));
    expect(told('show', 'title').last, 'Label 1 of 3');
    await untilPrinted(tester, app, 4);
    expect(told('ask'), hasLength(1));
    await app.settle(tester, 120);
    await app.close(tester);
  });

  testWidgets('asks again until there is an answer', variant: _android, (
    tester,
  ) async {
    // Older than Android 13, or closed by a tap on the icon of the app.
    asks = false;
    final app = await start(tester, 2);
    expect(told('ask'), hasLength(1));
    expect(app.settings.read().noticeAsked, isFalse);
    await app.settle(tester, 120);
    asks = true;
    await tap(tester, app, find.text('Print 2 labels'));
    await untilPrinted(tester, app, 4);
    expect(told('ask'), hasLength(2));
    expect(app.settings.read().noticeAsked, isTrue);
    await app.settle(tester, 80);
    await app.close(tester);
  });

  testWidgets('practice needs none of it', variant: _android, (tester) async {
    final app = await start(tester, 2, printer: practicePrinter);
    leave(tester);
    await app.settle(tester, 100);
    comeBack(tester);
    expect(calls.where((call) => call.method != 'clear'), isEmpty);
    await app.close(tester);
  });

  testWidgets('an iPhone hears nothing of it', variant: _ios, (tester) async {
    final app = await start(tester, 2);
    leave(tester);
    await app.settle(tester, 150);
    comeBack(tester);
    expect(calls, isEmpty);
    await app.close(tester);
  });

  testWidgets('works when Android refuses everything', variant: _android, (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          JobNotice.channel,
          (_) async => throw PlatformException(code: 'no'),
        );
    final app = await start(tester, 2);
    await untilPrinted(tester, app, 2);
    await app.until(tester, find.text('Printed'));
    await app.close(tester);
  });

  testWidgets('a tap opens the running job', variant: _android, (tester) async {
    final app = await start(tester, 3);
    await fromAndroid(tester, 'open');
    await app.settle(tester);
    // It is there already: no second one on top.
    expect(find.byType(PrintScreen, skipOffstage: false), findsOneWidget);
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    expect(find.byType(PrintScreen), findsNothing);
    await fromAndroid(tester, 'open');
    await app.settle(tester);
    expect(find.byType(PrintScreen), findsOneWidget);
    expect(find.textContaining('of 3'), findsOneWidget);
    await app.settle(tester, 150);
    await app.close(tester);
  });

  testWidgets('a tap opens what is left', variant: _android, (tester) async {
    final app = await start(tester, 5);
    await untilPrinted(tester, app, 1);
    await tester.binding.handlePopRoute();
    await app.settle(tester, 2);
    leave(tester);
    await fromAndroid(tester, 'stop');
    await untilEnd(tester, app);
    comeBack(tester);
    await fromAndroid(tester, 'open');
    await app.settle(tester);
    expect(find.byType(PrintScreen), findsOneWidget);
    expect(find.textContaining('Print the remaining'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a tap with nothing to show opens the app', variant: _android, (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.home);
    await fromAndroid(tester, 'open');
    await app.settle(tester);
    expect(find.byType(PrintScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await app.close(tester);
  });

  testWidgets('a new window finds the printer again', variant: _android, (
    tester,
  ) async {
    final app = await start(tester, 2);
    leave(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await untilEnd(tester, app);
    app.printer.link!.close().ignore();
    await app.settle(tester, 5);
    // Straight from nothing to the front.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await app.settle(tester, 60);
    final context = tester.element(find.byType(Scaffold).last);
    final state = ProviderScope.containerOf(context).read(printerProvider);
    expect(state.connection, PrinterConnection.connected);
    await app.close(tester);
  });

  for (final locale in appLocales) {
    testWidgets('speaks $locale', variant: _android, (tester) async {
      final app = await start(tester, 2, language: locale.languageCode);
      final l10n = lookupAppL10n(locale);
      final first = told('show').first! as Map;
      expect(first['channel'], l10n.noticeChannel);
      expect(first['title'], l10n.printProgress(1, 2));
      expect(first['stop'], l10n.noticeStop);
      await app.settle(tester, 120);
      await app.close(tester);
    });
  }
}
