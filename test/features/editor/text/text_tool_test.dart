import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/label_canvas.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  EditorController controller(WidgetTester tester) =>
      tester.widget<LabelCanvas>(find.byType(LabelCanvas)).controller;
  TextElement element(WidgetTester tester) =>
      controller(tester).selected! as TextElement;

  Future<TestApp> open(
    WidgetTester tester, {
    String language = 'en',
    String tool = 'Text',
    Size size = const Size(412, 892),
  }) async {
    final app = await harness.pump(
      tester,
      at: Routes.editor,
      language: language,
      size: size,
    );
    if (find.byType(TextField).evaluate().isEmpty) {
      await tester.tap(find.text(tool));
      await app.settle(tester, 4);
    }
    return app;
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  testWidgets('typing in one go is one step to undo', (tester) async {
    final app = await open(tester);
    final before = element(tester).text;
    await tester.tap(find.byType(TextField));
    await tester.pump();
    for (final text in ['S', 'Sa', 'Salt']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField), 'Salt 2');
    await tester.pump(const Duration(seconds: 1));
    expect(element(tester).text, 'Salt 2');
    controller(tester).undo();
    await tester.pump();
    expect(element(tester).text, 'Salt');
    expect(find.widgetWithText(TextField, 'Salt'), findsOneWidget);
    controller(tester).undo();
    await tester.pump();
    expect(element(tester).text, before);
    await app.close(tester);
  });

  testWidgets('leaving the text while typing ends the step', (tester) async {
    final app = await open(tester);
    await tester.enterText(find.byType(TextField), 'Salt');
    controller(tester).select(null);
    await tester.pump();
    await tester.pump();
    final id = controller(tester).label.elements.last.id;
    controller(tester)
      ..remove(id)
      ..undo();
    await tester.pump();
    final text = controller(tester).label.elements.last as TextElement;
    expect(text.text, 'Salt');
    await app.close(tester);
  });

  testWidgets('the sample word is replaced by the first letter', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.enterText(find.byType(TextField), 'Text');
    await tester.pump(const Duration(seconds: 1));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(
      field.controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    await app.close(tester);
  });

  testWidgets('spacing', (tester) async {
    final app = await open(tester);
    await tap(tester, find.byTooltip('Spacing'));
    await tap(tester, find.byTooltip('Space between letters: more'));
    await tap(tester, find.byTooltip('Space between letters: more'));
    expect(element(tester).style.letterSpacing, 2);
    await tap(tester, find.byTooltip('Space between lines: more'));
    expect(element(tester).style.lineHeight, 1.15);
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    controller(tester).undo();
    expect(element(tester).style.letterSpacing, 0, reason: 'one step');
    expect(element(tester).style.lineHeight, 1.05);
    await app.close(tester);
  });

  testWidgets('a fixed size begins with the one before, one step to undo', (
    tester,
  ) async {
    final app = await open(tester);
    final before = element(tester).style;
    await tap(tester, find.text('Automatic'));
    await tap(tester, find.text('Fixed size'));
    await app.settle(tester, 4);
    final size = element(tester).style.size;
    expect(element(tester).style.autoFit, isFalse);
    expect(find.textContaining(' mm'), findsWidgets);
    await tap(tester, find.byTooltip('Letter height: more'));
    expect(element(tester).style.size, greaterThan(size));
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    controller(tester).undo();
    expect(element(tester).style.toJson(), before.toJson());
    await app.close(tester);
  });

  testWidgets('another font keeps the height in millimetres', (tester) async {
    final app = await open(tester);
    await tap(tester, find.text('Automatic'));
    await tap(tester, find.text('Fixed size'));
    await app.settle(tester, 4);
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    final renderer = harness.renderer();
    Future<double> height() async => (await tester.runAsync(
      () async =>
          element(tester).style.size *
          await renderer.capital(element(tester).style),
    ))!;
    final before = await height();
    final size = element(tester).style.size;
    await tap(tester, find.byIcon(Icons.font_download_outlined));
    await app.settle(tester, 8);
    await tester.tap(find.text('Narrow').first);
    await app.settle(tester, 8);
    await tester.tap(find.byKey(const ValueKey('condensed-oswald')));
    await app.settle(tester, 12);
    expect(element(tester).style.fontId, 'oswald');
    expect(element(tester).style.size, isNot(size));
    expect(await height(), closeTo(before, 0.01));
    await app.close(tester);
  });

  testWidgets('says that the text does not fit, also while typing', (
    tester,
  ) async {
    final app = await open(tester);
    await tap(tester, find.text('Automatic'));
    await tap(tester, find.text('Fixed size'));
    await app.settle(tester, 4);
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    expect(find.text('The text does not fit at this size.'), findsNothing);
    await tester.enterText(
      find.byType(TextField),
      'Something much longer than before',
    );
    await app.settle(tester, 4);
    expect(find.text('The text does not fit at this size.'), findsOneWidget);
    await tap(tester, find.text('Make it fit'));
    await app.settle(tester, 4);
    expect(find.text('The text does not fit at this size.'), findsNothing);
    expect(element(tester).style.autoFit, isFalse);
    await app.close(tester);
  });

  testWidgets('no letter spacing for joined scripts', (tester) async {
    final app = await open(tester);
    await tester.enterText(find.byType(TextField), 'ملح');
    await app.settle(tester);
    await tap(tester, find.byTooltip('Spacing'));
    expect(find.text('Space between letters'), findsNothing);
    expect(find.text('Space between lines'), findsOneWidget);
    await app.close(tester);
  });

  for (final (language, tool, automatic, fixed) in [
    ('de', 'Text', 'Automatisch', 'Feste Größe'),
    ('ar', 'نص', 'تلقائي', 'حجم ثابت'),
  ]) {
    testWidgets('large letters on a small phone: $language', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await open(
        tester,
        language: language,
        tool: tool,
        size: const Size(360, 640),
      );
      await tap(tester, find.text(automatic));
      await tap(tester, find.text(fixed));
      await app.settle(tester, 4);
      expect(element(tester).style.autoFit, isFalse);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await app.close(tester);
    });
  }
}
