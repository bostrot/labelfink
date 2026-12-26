import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/editor/editor_screen.dart';
import 'package:labelfink/features/templates/label_template.dart';
import 'package:labelfink/features/templates/starter_templates.dart';
import 'package:labelfink/features/templates/template_search.dart';
import 'package:labelfink/features/templates/templates_screen.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<TestApp> open(
    WidgetTester tester, {
    String language = 'en',
    Size size = const Size(412, 892),
  }) async {
    final app = await harness.pump(
      tester,
      at: Routes.home,
      language: language,
      size: size,
    );
    Navigator.of(
      tester.element(find.byType(Scaffold).last),
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const TemplatesScreen()));
    await app.settle(tester);
    return app;
  }

  Finder tile(String name) => find.descendant(
    of: find.byType(TemplatesScreen),
    matching: find.text(name),
  );

  testWidgets('search, choose a group, clear', (tester) async {
    final app = await open(tester);
    expect(tile('Jar'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'milk');
    await app.settle(tester);
    expect(tile('Jar'), findsNothing);
    expect(tile('Opened on'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'qqqq');
    await app.settle(tester);
    expect(tile('No template found'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await app.settle(tester);
    await tester.tap(tile('Cables & tech').first);
    await app.settle(tester);
    expect(tile('Jar'), findsNothing);
    expect(tile('Cable'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a tap opens a copy with its words selected', (tester) async {
    final app = await open(tester);
    await tester.tap(tile('Spice jar'));
    await app.settle(tester);
    final editor = tester.widget<EditorScreen>(find.byType(EditorScreen));
    expect(editor.label.id, isNot(startsWith('template')));
    // So that a saved label is called by its own words.
    expect(editor.label.title, 'Chilli');
    await tester.enterText(find.byType(TextField).last, 'Curry');
    await tester.pump(const Duration(seconds: 1));
    await app.settle(tester);
    expect(app.store.labels.value.single.title, 'Curry');
    await app.close(tester);
  });

  testWidgets('every template has a name and is a large button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final app = await open(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(find.bySemanticsLabel('Jar'), findsOneWidget);
    await app.close(tester);
    handle.dispose();
  });

  for (final language in languageNames.keys) {
    testWidgets('fits a small phone with large text: $language', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await open(
        tester,
        language: language,
        size: const Size(360, 640),
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -1500));
      await app.settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(LabelView), findsWidgets);
      await app.close(tester);
    });
  }

  test('search knows the language of the app, English and the pictures', () {
    TemplateSearch search(String code) => TemplateSearch(
      lookupAppL10n(Locale(code)),
      lookupAppL10n(const Locale('en')),
      harness.motifs,
    );
    List<String> found(String code, String query) {
      final words = search(code);
      return [
        for (final LabelTemplate template in labelTemplates(
          lookupAppL10n(Locale(code)),
        ))
          if (words.matches(template, query)) template.id,
      ];
    }

    expect(found('de', 'gewurz'), contains('template-spice'));
    expect(found('de', 'spice jar'), contains('template-spice'));
    expect(found('fr', 'qqqq'), isEmpty);
    expect(found('fr', 'cable'), contains('template-cable'));
    expect(found('es', 'JARDIN'), contains('template-seedling'));
    expect(found('zh', '厨房'), contains('template-jar'));
    expect(found('ar', 'مربى'), contains('template-jar'));
    expect(found('hi', 'रसोई'), contains('template-jar'));
    expect(found('en', ''), hasLength(greaterThanOrEqualTo(40)));
  });
}
