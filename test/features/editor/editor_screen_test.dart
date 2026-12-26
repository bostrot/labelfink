import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  const salt = LabelDocument(
    id: 'a',
    elements: [
      FrameElement(id: 'f', box: ElementBox(8, 4, 304, 88)),
      TextElement(id: 't', box: ElementBox(80, 24, 80, 40), text: 'Salt'),
    ],
  );

  Future<TestApp> open(
    WidgetTester tester, {
    LabelDocument label = salt,
    String language = 'en',
    Size size = const Size(412, 892),
    ThemeMode theme = ThemeMode.light,
  }) async {
    final app = await harness.pump(
      tester,
      at: Routes.home,
      labels: [label],
      language: language,
      size: size,
      theme: theme,
    );
    await tester.ensureVisible(find.text(label.title));
    await tester.pump();
    await tester.tap(find.text(label.title));
    await app.settle(tester);
    return app;
  }

  ElementBox box(TestApp app, String id) => app
      .store
      .labels
      .value
      .first
      .elements
      .firstWhere((element) => element.id == id)
      .box;

  Future<void> tap(WidgetTester tester, String name) async {
    final button = find.byWidgetPredicate(
      (widget) =>
          widget is Tooltip && widget.message == name ||
          widget is Semantics && widget.properties.label == name,
    );
    await tester.ensureVisible(button.first);
    await tester.tap(button.first);
    await tester.pump();
  }

  testWidgets('everything works without dragging and saves itself', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.tap(find.text('Arrange'));
    await tester.pump();
    await tap(tester, 'One dot to the right');
    await tap(tester, 'One dot down');
    await tap(tester, 'Wider');
    await tap(tester, 'Turn right by 90°');
    await tester.pump(const Duration(seconds: 1));
    final now = box(app, 't');
    expect(now.turns, 90);
    expect(now.width, 82);
    expect(now.centerX, 121);
    expect(now.centerY, 45);
    await tap(tester, 'Select the one before');
    await tap(tester, 'Remove');
    await tester.pump(const Duration(seconds: 1));
    expect(app.store.labels.value.first.elements.single.id, 't');
    await app.close(tester);
  });

  testWidgets('a key held down goes on, as one step', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Arrange'));
    await tester.pump();
    final key = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.arrow_forward_rounded)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await key.up();
    await tester.pump(const Duration(seconds: 1));
    expect(box(app, 't').x, greaterThan(86));
    await tap(tester, 'Undo');
    await tester.pump(const Duration(seconds: 1));
    expect(box(app, 't').x, 80);
    await app.close(tester);
  });

  testWidgets('is saved when the app goes out of sight', (tester) async {
    final app = await open(tester);
    await tester.enterText(find.byType(TextField), 'Sugar');
    expect(app.store.labels.value.first.title, 'Salt');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(app.store.labels.value.first.title, 'Sugar');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await app.close(tester);
  });

  testWidgets('going back saves, and keeps when it was printed', (
    tester,
  ) async {
    final app = await open(tester);
    final printed = DateTime(2026, 5, 4);
    await app.store.save(salt.copyWith(printedAt: printed, pinned: true));
    await tester.enterText(find.byType(TextField), 'Sugar');
    await tester.pageBack();
    await app.settle(tester);
    final label = app.store.labels.value.first;
    expect(label.title, 'Sugar');
    expect(label.printedAt, printed);
    expect(label.pinned, isTrue);
    await app.close(tester);
  });

  testWidgets('warns about what is off the label', (tester) async {
    final app = await open(
      tester,
      label: salt.copyWith(
        elements: [
          const TextElement(
            id: 't',
            box: ElementBox(290, 24, 80, 40),
            text: 'Salt',
          ),
        ],
      ),
    );
    expect(find.textContaining('partly off the label'), findsOneWidget);
    await tester.tap(find.text('Bring back'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('partly off the label'), findsNothing);
    expect(box(app, 't').x, 232);
    await app.close(tester);
  });

  testWidgets('the label does not jump while something is moved', (
    tester,
  ) async {
    final app = await open(tester);
    final paper = find.byType(LabelView);
    await tester.tapAt(tester.getRect(paper).topCenter - const Offset(0, 60));
    await app.settle(tester, 3);
    expect(find.textContaining('Tap something'), findsOneWidget);
    final before = tester.getRect(paper);
    final finger = await tester.startGesture(
      before.center - const Offset(40, 0),
    );
    await finger.moveBy(const Offset(11, 0));
    await tester.pump();
    await finger.moveBy(const Offset(50, 0));
    await tester.pump();
    expect(tester.getRect(paper), before);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TextField), findsOneWidget);
    expect(box(app, 't').x, greaterThan(110));
    await app.close(tester);
  });

  testWidgets('another size is one step', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('14 × 40 mm'));
    await app.settle(tester);
    await tester.tap(find.text('14 × 30 mm'));
    await app.settle(tester);
    expect(box(app, 'f').width, 224);
    await tap(tester, 'Undo');
    expect(find.text('14 × 40 mm'), findsOneWidget);
    await app.close(tester);
  });

  for (final language in ['de', 'ar', 'hi', 'fr']) {
    testWidgets('fits a small phone with large letters: $language', (
      tester,
    ) async {
      final app = await open(
        tester,
        language: language,
        size: const Size(360, 640),
        theme: ThemeMode.dark,
        label: salt.copyWith(
          elements: [
            ...salt.elements,
            const TextElement(
              id: 'o',
              box: ElementBox(290, 24, 80, 40),
              text: 'Off',
            ),
          ],
        ),
      );
      // The home screen is not part of this test.
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.settle(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.open_with_rounded));
      await app.settle(tester);
      expect(tester.takeException(), isNull);
      // With the keyboard open.
      await tester.tap(find.byIcon(Icons.open_with_rounded));
      tester.view.viewInsets = const FakeViewPadding(bottom: 560);
      await app.settle(tester);
      expect(tester.takeException(), isNull);
      await app.close(tester);
    });
  }

  testWidgets('buttons are large enough and have names', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await open(tester);
    await tester.tap(find.text('Arrange'));
    await app.settle(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await app.close(tester);
    handle.dispose();
  });
}
