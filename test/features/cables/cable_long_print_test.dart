import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/features/cables/cable_design.dart';
import 'package:labelfink/features/printer/job_notice.dart';
import 'package:labelfink/printer/file_rest_store.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import '../print/open_print.dart';

const _android = TargetPlatformVariant({TargetPlatform.android});

/// Many labels for cables in one go: they go on when the app is left, and
/// nothing is missing or comes twice.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(JobNotice.channel, (call) async {
          calls.add(call);
          return call.method == 'ask' ? true : null;
        });
  });

  LabelDocument pair(String here, String there, [LabelMedia? media]) =>
      CableDesign(
        text: here,
        media: media ?? LabelMedia.standard,
        fold: CableFold(otherEnd: there),
      ).draw('a');

  Future<TestApp> start(
    WidgetTester tester,
    LabelDocument label, {
    int cables = 1,
    bool numbered = false,
    RestStore? rests,
    DateTime Function()? now,
  }) async {
    final app = await harness.openPrint(
      tester,
      label: label,
      rests: rests,
      now: now,
    );
    calls.clear();
    for (var i = 1; i < cables; i++) {
      await tap(tester, app, find.byTooltip('More copies'), 1);
    }
    if (numbered) await tap(tester, app, find.byType(Switch).first);
    return app;
  }

  Future<void> press(WidgetTester tester, TestApp app, int labels) async {
    await tap(tester, app, find.text('Print $labels labels'));
    await app.until(tester, find.text('Label 1 of $labels'));
  }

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

  Future<void> untilPrinted(WidgetTester tester, TestApp app, int count) async {
    for (var i = 0; i < 2000 && app.printer.prints.length < count; i++) {
      await app.settle(tester, 1);
    }
    expect(app.printer.prints, hasLength(count));
  }

  /// Dot for dot, in this order.
  Future<void> expectTexts(
    WidgetTester tester,
    TestApp app,
    List<String> texts,
  ) async {
    final wanted = await tester.runAsync(
      () async => [
        for (final text in texts)
          (await harness.renderer().render(CableDesign(text: text).draw('b')))
              .dots,
      ],
    );
    expect([for (final p in app.printer.prints) p.bitmap.dots], wanted);
  }

  testWidgets('numbered pairs go on out of sight', variant: _android, (
    tester,
  ) async {
    final app = await start(
      tester,
      pair('Port 1', 'Desk 1'),
      cables: 3,
      numbered: true,
    );
    await press(tester, app, 6);
    leave(tester);
    for (var i = 0; i < 2000 && !calls.any((c) => c.method == 'end'); i++) {
      await app.settle(tester, 1);
    }
    final end = calls.singleWhere((call) => call.method == 'end');
    expect((end.arguments as Map)['text'], '6 of 6 labels printed');
    // Never what is on the label.
    expect('${calls.map((call) => call.arguments)}', isNot(contains('Desk')));
    comeBack(tester);
    await expectTexts(tester, app, [
      'Port 1',
      'Desk 1',
      'Port 2',
      'Desk 2',
      'Port 3',
      'Desk 3',
    ]);
    await app.close(tester);
  });

  testWidgets('left before a pair is drawn: nothing comes later', (
    tester,
  ) async {
    var now = DateTime(2026);
    final app = await start(
      tester,
      pair('Port', 'Desk'),
      cables: 2,
      now: () => now,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.tap(find.text('Print 4 labels'));
    leave(tester);
    await app.settle(tester, 20);
    now = now.add(const Duration(minutes: 1));
    comeBack(tester);
    await app.until(tester, find.text('Not printed'));
    await app.settle(tester, 60);
    expect(app.printer.prints, isEmpty);
    await app.close(tester);
  }, variant: _android);

  testWidgets('stopped inside a pair: the other end comes next', (
    tester,
  ) async {
    final app = await start(
      tester,
      pair('Port 1', 'Desk 1'),
      cables: 2,
      numbered: true,
    );
    await press(tester, app, 4);
    await tap(tester, app, find.text('Stop after this label'));
    await app.until(tester, find.text('Print the remaining 3'));
    expect(app.printer.prints, hasLength(1));
    expect(find.textContaining('Next: “Desk 1”'), findsOneWidget);
    await tap(tester, app, find.text('Print the remaining 3'));
    await untilPrinted(tester, app, 4);
    await app.settle(tester, 60);
    await expectTexts(tester, app, ['Port 1', 'Desk 1', 'Port 2', 'Desk 2']);
    await app.close(tester);
  });

  for (final (name, here, there, cables, question) in [
    ('one pair', 'Port', 'Desk', 1, 'Did “Port” come out?'),
    // The same words come again, so only counting helps.
    ('two pairs', 'Port', 'Desk', 2, 'Did “Label 1 of 4” come out?'),
    ('the same on both ends', 'Port', '', 1, 'Did “Label 1 of 2” come out?'),
  ]) {
    testWidgets('a lost connection, $name', (tester) async {
      final app = await start(tester, pair(here, there), cables: cables);
      await press(tester, app, cables * 2);
      await untilPrinted(tester, app, 1);
      await app.printer.link!.close();
      await app.until(tester, find.text(question));
      await app.close(tester);
    });
  }

  testWidgets('what is left of a pair outlives the app', (tester) async {
    final folder = Directory.systemTemp.createTempSync('labelfink-cables');
    addTearDown(() => folder.deleteSync(recursive: true));
    const tail = LabelMedia(
      kind: MediaKind.cable,
      widthMm: 14,
      lengthMm: 75,
      tailMm: 47,
    );
    final label = pair('Port 1', 'Desk 1', tail);
    final job = PrintJob.series(
      (await tester.runAsync(
        () async => [
          for (final end in label.ends) await harness.renderer().render(end),
        ],
      ))!,
      media: tail,
      label: label,
      names: const ['Port 1', 'Desk 1'],
    );
    FileRestStore(folder).keep(PrintOutcome(job, 1));
    final rest = FileRestStore(folder).rests.single;
    expect(rest.job.label!.cable!.otherEnd, 'Desk 1');
    expect(rest.job.media, tail);
    expect(rest.job.names, ['Port 1', 'Desk 1']);
    expect(rest.job.page(1).dots, job.page(1).dots);
  });
}
