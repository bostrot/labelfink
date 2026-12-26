import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/design/keys.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/label_canvas.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  EditorController controller(WidgetTester tester) =>
      tester.widget<LabelCanvas>(find.byType(LabelCanvas)).controller;
  DateElement element(WidgetTester tester) =>
      controller(tester).selected! as DateElement;

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Finder key(String label) => find.widgetWithText(ChoiceKey, label);

  Future<TestApp> open(
    WidgetTester tester, {
    String language = 'en',
    Size size = const Size(412, 892),
  }) async {
    final app = await harness.pump(
      tester,
      at: Routes.editor,
      language: language,
      size: size,
    );
    final l10n = lookupAppL10n(Locale(language));
    await tester.tap(find.text(l10n.editorDate));
    await app.settle(tester, 4);
    return app;
  }

  testWidgets('days, months and any number', (tester) async {
    final app = await open(tester);
    await tap(tester, key('In 7 days'));
    expect(element(tester).offsetDays, 7);
    await tap(tester, key('In 3 months'));
    expect(element(tester).offsetMonths, 3);
    expect(element(tester).offsetDays, 0);
    await tap(tester, key('Other time'));
    await tap(tester, key('Days'));
    await tester.enterText(find.byType(TextField), '45');
    await tester.pump();
    expect(element(tester).offsetDays, 45);
    await tap(tester, key('Months'));
    await tester.enterText(find.byType(TextField), '18');
    await tester.pump();
    expect(element(tester).offsetMonths, 18);
    expect(element(tester).offsetDays, 0);
    await tap(tester, find.text('Done'));
    expect(tester.widget<ChoiceKey>(key('In 18 months')).selected, isTrue);
    await app.close(tester);
  });

  testWidgets('a fixed day, and back to today', (tester) async {
    final app = await open(tester);
    await tap(tester, key('Fixed day'));
    await tap(tester, find.text('15'));
    await tap(tester, find.text('OK'));
    expect(element(tester).fixed!.day, 15);
    expect(tester.widget<ChoiceKey>(key('Fixed day')).selected, isTrue);
    await tap(tester, key('Today'));
    expect(element(tester).fixed, isNull);
    await app.close(tester);
  });

  testWidgets('words in front and another look', (tester) async {
    final app = await open(tester);
    await tap(tester, key('Words in front'));
    await tap(tester, key('Best before'));
    expect(element(tester).prefix, 'Best before');
    await tester.enterText(find.byType(TextField), 'Plant out ');
    await tester.pump();
    await tap(tester, find.text('Done'));
    expect(element(tester).prefix, 'Plant out');
    expect(key('Plant out'), findsOneWidget);
    controller(tester).undo();
    await tester.pump();
    expect(element(tester).prefix, '', reason: 'one step');

    await tap(tester, find.byIcon(Icons.event_note_rounded));
    final now = DateTime.now();
    await tap(tester, key('${now.month}/${now.year}'));
    expect(element(tester).pattern, 'yM');
    await app.close(tester);
  });

  for (final language in ['de', 'ar', 'hi']) {
    testWidgets('large letters on a small phone: $language', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await open(
        tester,
        language: language,
        size: const Size(360, 640),
      );
      final l10n = lookupAppL10n(Locale(language));
      for (final sheet in [l10n.dateOther, l10n.dateWords]) {
        await tap(tester, key(sheet));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tap(tester, find.text(l10n.dateDone));
        expect(tester.takeException(), isNull, reason: sheet);
      }
      await app.close(tester);
    });
  }
}
