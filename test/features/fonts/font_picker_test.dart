import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/core/catalog/font_catalog.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/design/theme.dart';
import 'package:labelfink/features/fonts/font_picker.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/core/storage/label_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/harness.dart';
import 'counting_bundle.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  late CountingBundle bundle;
  late List<String> picked;

  setUp(() {
    bundle = CountingBundle();
    picked = [];
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    String sample = 'Käse',
    String selected = 'rubik',
    String language = 'en',
    double textScale = 1,
    Brightness brightness = Brightness.light,
    Size size = const Size(360, 640),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          fontCatalogProvider.overrideWithValue(
            FontCatalog(bundle, harness.fonts.everything),
          ),
          motifCatalogProvider.overrideWithValue(harness.motifs),
          labelStoreProvider.overrideWithValue(MemoryLabelStore()),
        ],
        child: MaterialApp(
          theme: finkTheme(brightness),
          locale: Locale(language),
          localizationsDelegates: const [
            AppL10n.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: appLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: FontPicker(
              selected: selected,
              sample: sample,
              onPick: picked.add,
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Finder tile(String key) => find.byKey(ValueKey(key));

  Future<void> scrollTo(WidgetTester tester, Finder what) =>
      tester.scrollUntilVisible(
        what,
        200,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  testWidgets('shows the words of the user, or a sample', (tester) async {
    await open(tester, sample: ' Sea salt ');
    var labels = tester.widgetList<LabelView>(find.byType(LabelView));
    expect(labels.map((view) => view.label.title).toSet(), {'Sea salt'});

    await open(tester, sample: '  ');
    labels = tester.widgetList<LabelView>(find.byType(LabelView));
    expect(labels.map((view) => view.label.title).toSet(), {'Sample'});
  });

  testWidgets('opens with only the fonts in sight', (tester) async {
    await open(tester);
    expect(bundle.fontFiles, isNotEmpty);
    // Most have two files.
    expect(bundle.fontFiles.length, lessThan(40));
    expect(bundle.fontFiles, isNot(contains('noto-sc-600.ttf')));
    expect(bundle.fontFiles, isNot(contains('vt323.ttf')));
  });

  testWidgets('a group shows its fonts only', (tester) async {
    await open(tester);
    await tester.tap(find.text('Narrow').first);
    await settle(tester);
    expect(tile('condensed-oswald'), findsOneWidget);
    expect(tile('recent-rubik'), findsNothing);
    expect(find.text('Rubik'), findsNothing);
  });

  testWidgets('fonts without the letters come last', (tester) async {
    await open(tester, sample: 'ملح');
    expect(tile('clean-cairo'), findsOneWidget);
    expect(tile('clean-atkinson'), findsNothing);
    await scrollTo(tester, find.text('Without these letters'));
    await scrollTo(tester, tile('partly-atkinson'));
    await settle(tester);
    expect(tile('partly-atkinson'), findsOneWidget);
  });

  testWidgets('fonts picked last are on top next time', (tester) async {
    await open(tester);
    await scrollTo(tester, tile('condensed-oswald'));
    await tester.tap(tile('condensed-oswald'));
    await settle(tester);
    expect(picked, ['oswald']);

    await open(tester);
    expect(tile('recent-rubik'), findsOneWidget);
    expect(tile('recent-oswald'), findsOneWidget);
  });

  testWidgets('remembers four, each once, and forgets lost fonts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'recentFonts': ['anton', 'gone', 'chewy', 'bangers'],
    });
    await open(tester);
    expect(tile('recent-gone'), findsNothing);
    await tester.tap(tile('recent-chewy'));
    await settle(tester);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('recentFonts'), [
      'chewy',
      'anton',
      'gone',
      'bangers',
    ]);
  });

  testWidgets('a screen reader hears name and state, and can pick', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(
      tester.getSemantics(tile('recent-rubik')),
      isSemantics(
        label: 'Rubik',
        isButton: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    tester.semantics.tap(find.semantics.byLabel('Rubik').first);
    await settle(tester);
    expect(picked, ['rubik']);
    handle.dispose();
  });

  for (final language in languageNames.keys) {
    testWidgets('fits with very large letters: $language', (tester) async {
      await open(
        tester,
        language: language,
        textScale: 2,
        sample: '',
        brightness: Brightness.dark,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -9000));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
