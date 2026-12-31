import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_series.dart';
import 'package:labelfink/core/render/label_pages.dart';
import 'package:labelfink/printer/screen_light.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import '../../support/slow_renderer.dart';
import 'open_print.dart';

const _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

/// Print was tapped while the sizes of a long list are still worked out.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  const preparing = 'Getting the labels ready …';

  Future<(TestApp, SlowRenderer)> start(
    WidgetTester tester, {
    InkTextStyle style = const InkTextStyle(size: 88),
    DateTime Function()? now,
  }) async {
    final slow = SlowRenderer();
    final app = await harness.openPrint(
      tester,
      label: LabelDocument.text('list', 'Salt', style: style).copyWith(
        series: const LabelSeries(
          on: 'text',
          others: ['Peppercorns', 'Worcestershire sauce'],
        ),
      ),
      renderer: slow.over,
      now: now,
    );
    await tester.tap(find.text('Print 3 labels'));
    await tester.pump();
    expect(find.text(preparing), findsOneWidget, reason: 'at once');
    expect(find.text('Cancel'), findsOneWidget);
    await app.settle(tester);
    expect(find.text(preparing), findsOneWidget);
    expect(app.printer.prints, isEmpty);
    return (app, slow);
  }

  testWidgets('says so, then prints', (tester) async {
    final (app, slow) = await start(tester);
    slow.go();
    await app.settle(tester, 150);
    expect(find.text(preparing), findsNothing);
    expect(app.printer.prints, hasLength(3));
    await app.close(tester);
  });

  testWidgets('Cancel ends it for good', (tester) async {
    final (app, slow) = await start(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump();
    expect(find.text(preparing), findsNothing);
    expect(find.text('Print 3 labels'), findsOneWidget);
    slow.go();
    await app.settle(tester, 100);
    expect(app.printer.prints, isEmpty);
    // The next tap prints once.
    await tap(tester, app, find.text('Print 3 labels'));
    await app.settle(tester, 150);
    expect(app.printer.prints, hasLength(3));
    await app.close(tester);
  });

  testWidgets('going back ends it, and that is said', (tester) async {
    final (app, slow) = await start(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    slow.go();
    await app.settle(tester, 10);
    expect(find.text('Not printed'), findsOneWidget);
    await app.settle(tester, 100);
    expect(app.printer.prints, isEmpty);
    await app.close(tester);
  });

  const away = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  for (final (what, states, seconds, comes) in [
    ('another app for 10 seconds', away, 10, true),
    ('another app for more than a minute', away, 75, false),
    ('a dark screen for 10 seconds', away, 10, true),
    ('a dark screen for hours', away, 9000, false),
    (
      'a question of Android for 10 seconds',
      [AppLifecycleState.inactive],
      10,
      true,
    ),
    (
      'a question of Android for more than a minute',
      [AppLifecycleState.inactive],
      75,
      false,
    ),
  ]) {
    testWidgets(what, variant: _both, (tester) async {
      var now = DateTime(2026);
      final (app, slow) = await start(tester, now: () => now);
      void become(AppLifecycleState state) =>
          tester.binding.handleAppLifecycleStateChanged(state);
      states.forEach(become);
      slow.go();
      await app.settle(tester, 30);
      expect(app.printer.prints, isEmpty, reason: 'not while it is away');
      now = now.add(Duration(seconds: seconds));
      states.reversed.skip(1).forEach(become);
      become(AppLifecycleState.resumed);
      await app.settle(tester, comes ? 200 : 100);
      expect(app.printer.prints, hasLength(comes ? 3 : 0));
      expect(find.text('Not printed'), comes ? findsNothing : findsOneWidget);
      await app.close(tester);
    });
  }

  testWidgets('the screen stays on from the tap on Print', (tester) async {
    final light = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      ScreenLight.channel,
      (call) async {
        light.add(call.arguments);
        return null;
      },
    );
    final (app, slow) = await start(tester);
    expect(light, [true]);
    await tester.tap(find.text('Cancel'));
    await app.settle(tester, 3);
    expect(light, [true, false]);
    await tap(tester, app, find.text('Print 3 labels'));
    slow.go();
    await app.settle(tester, 150);
    expect(app.printer.prints, hasLength(3));
    expect(light, [true, false, true, false], reason: 'no gap in between');
    await app.close(tester);
  });

  testWidgets('stops when words turn out not to fit', (tester) async {
    final (app, slow) = await start(
      tester,
      style: const InkTextStyle(size: 88).fixedAt(84),
    );
    slow.go();
    await app.settle(tester, 20);
    expect(find.text('The text does not fit on 2 labels'), findsOneWidget);
    expect(find.text('Not printed'), findsOneWidget);
    await app.settle(tester, 100);
    expect(app.printer.prints, isEmpty);
    await app.close(tester);
  });

  testWidgets('more numbered labels get their size anew', (tester) async {
    final label = LabelDocument.text(
      'a',
      'Shelf 8',
    ).copyWith(series: const LabelSeries(sameSize: true));
    final app = await harness.openPrint(tester, label: label);
    await tap(tester, app, find.byType(Switch).first);
    for (var i = 0; i < 3; i++) {
      await tap(tester, app, find.byTooltip('More copies'));
    }
    await tap(tester, app, find.text('Print 4 labels'));
    await app.settle(tester, 200);
    final expected = await tester.runAsync(() async {
      final renderer = harness.renderer();
      return [
        for (final page in await settle(
          renderer,
          label,
          pages: [
            for (var i = 8; i < 12; i++)
              label.copyWith(
                elements: [
                  (label.elements.single as TextElement).copyWith(
                    text: 'Shelf $i',
                  ),
                ],
              ),
          ],
        ))
          (await renderer.render(page.label)).dots,
      ];
    });
    expect([for (final p in app.printer.prints) p.bitmap.dots], expected);
    await app.close(tester);
  });
}
