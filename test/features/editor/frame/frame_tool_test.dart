import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/features/editor/tools/frame/frame_key.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<TestApp> open(WidgetTester tester, {String language = 'en'}) async {
    final app = await harness.pump(
      tester,
      at: Routes.editor,
      language: language,
      size: const Size(360, 640),
    );
    await tester.tap(find.byIcon(Icons.crop_din_rounded).last);
    await app.settle(tester);
    return app;
  }

  Future<FrameElement> frame(WidgetTester tester, TestApp app) async {
    await tester.pump(const Duration(seconds: 1));
    await app.settle(tester, 2);
    return app.store.labels.value.first.elements.single as FrameElement;
  }

  Finder key(FrameShape shape) => find.byWidgetPredicate(
    (widget) => widget is FrameKey && widget.shape == shape,
  );

  testWidgets('a divider is flat, a frame goes around the label', (
    tester,
  ) async {
    final app = await open(tester);
    expect((await frame(tester, app)).box, const ElementBox(8, 2, 304, 92));
    await tester.ensureVisible(key(FrameShape.wave));
    await tester.tap(key(FrameShape.wave));
    final wave = await frame(tester, app);
    expect(wave.shape, FrameShape.wave);
    expect(wave.box, const ElementBox(8, 40, 304, 16));
    await tester.ensureVisible(find.text('8 dots'));
    await tester.tap(find.text('8 dots'));
    expect((await frame(tester, app)).box.height, 32);
    await tester.ensureVisible(key(FrameShape.stamp));
    await tester.tap(key(FrameShape.stamp));
    expect((await frame(tester, app)).box, const ElementBox(8, 2, 304, 92));
    await app.close(tester);
  });

  testWidgets('filled is only offered where there is an inside', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.ensureVisible(find.text('Filled'));
    await tester.tap(find.text('Filled'));
    expect((await frame(tester, app)).filled, isTrue);
    await tester.ensureVisible(key(FrameShape.corners));
    await tester.tap(key(FrameShape.corners));
    await app.settle(tester);
    expect(find.text('Filled'), findsNothing);
    await app.close(tester);
  });

  testWidgets('keys have names and are large enough, also in Arabic', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final language in ['en', 'ar']) {
      final app = await open(tester, language: language);
      expect(tester.takeException(), isNull);
      for (final element in find.byType(FrameKey).evaluate()) {
        expect((element.widget as FrameKey).name, isNotEmpty);
        expect(element.size!.shortestSide, greaterThanOrEqualTo(48));
      }
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await app.close(tester);
    }
    handle.dispose();
  });
}
