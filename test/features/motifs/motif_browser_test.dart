import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/core/catalog/motif_catalog.dart';
import 'package:labelfink/core/catalog/motif_shelf.dart';
import 'package:labelfink/design/keys.dart';
import 'package:labelfink/design/theme.dart';
import 'package:labelfink/features/motifs/motif_browser.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/harness.dart';
import 'many_motifs.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<List<String>> pump(
    WidgetTester tester, {
    MotifCatalog? catalog,
    String language = 'en',
    ThemeMode theme = ThemeMode.light,
    double textScale = 1,
    Map<String, Object> saved = const {},
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues(saved);
    final picked = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          motifCatalogProvider.overrideWithValue(catalog ?? harness.motifs),
        ],
        child: MaterialApp(
          theme: finkTheme(Brightness.light),
          darkTheme: finkTheme(Brightness.dark),
          themeMode: theme,
          locale: Locale(language),
          localizationsDelegates: const [
            AppL10n.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: appLocales,
          home: Scaffold(body: MotifBrowser(onPick: picked.add)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return picked;
  }

  List<String> shown(WidgetTester tester) => [
    for (final tile in tester.widgetList<MotifTile>(find.byType(MotifTile)))
      tile.motif.id,
  ];

  Finder tile(String id) => find.byWidgetPredicate(
    (widget) => widget is MotifTile && widget.motif.id == id,
  );

  Future<List<String>?> saved(String key) async =>
      (await SharedPreferences.getInstance()).getStringList(key);

  testWidgets('used motifs come back under Recent', (tester) async {
    final picked = await pump(tester);
    expect(find.text('Recent'), findsNothing);
    await tester.enterText(find.byType(TextField), 'hedgehog');
    await tester.pump();
    await tester.tap(tile('animals-hedgehog'));
    await tester.enterText(find.byType(TextField), 'apple');
    await tester.pump();
    await tester.tap(tile('food-apple'));
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(picked, ['animals-hedgehog', 'food-apple']);

    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    expect(shown(tester), ['food-apple', 'animals-hedgehog']);
    expect(await saved(MotifShelfController.recentKey), [
      'food-apple',
      'animals-hedgehog',
    ]);
  });

  testWidgets('touch and hold makes a favorite', (tester) async {
    final picked = await pump(tester);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(find.text('No favorites yet'), findsOneWidget);

    await tester.tap(find.text('All'));
    await tester.enterText(find.byType(TextField), 'apple');
    await tester.pumpAndSettle();
    await tester.longPress(tile('food-apple'));
    await tester.pumpAndSettle();
    expect(find.text('apple'), findsWidgets);
    await tester.tap(find.text('Add to favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from favorites'), findsOneWidget);
    expect(await saved(MotifShelfController.favoritesKey), ['food-apple']);
    expect(picked, isEmpty);

    await tester.tap(find.text('Use motif'));
    await tester.pumpAndSettle();
    expect(picked, ['food-apple']);
    expect(find.text('Use motif'), findsNothing);

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(shown(tester), ['food-apple']);
    expect(
      find.descendant(
        of: tile('food-apple'),
        matching: find.byIcon(Icons.star_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('saved ones are there again, missing motifs left out', (
    tester,
  ) async {
    await pump(
      tester,
      saved: {
        MotifShelfController.recentKey: ['gone', 'food-apple'],
        MotifShelfController.favoritesKey: ['animals-cat', 'gone'],
      },
    );
    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    expect(shown(tester), ['food-apple']);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(shown(tester), ['animals-cat']);
  });

  test('no more than 24 recent motifs, each once', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final shelf = container.read(motifShelfProvider.notifier);
    for (var i = 0; i < 30; i++) {
      await shelf.used('m$i');
    }
    await shelf.used('m20');
    final recent = container.read(motifShelfProvider).recent;
    expect(recent, hasLength(MotifShelfController.maxRecent));
    expect(recent.take(3), ['m20', 'm29', 'm28']);
    expect(recent.toSet(), hasLength(recent.length));
  });

  testWidgets('no match here but elsewhere: one tap shows it', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Kitchen'));
    await tester.enterText(find.byType(TextField), 'hedgehog');
    await tester.pumpAndSettle();
    expect(find.text('No motif found'), findsOneWidget);
    await tester.tap(find.text('Search all motifs'));
    await tester.pumpAndSettle();
    expect(shown(tester).first, 'animals-hedgehog');

    await tester.enterText(find.byType(TextField), 'qqqqqq');
    await tester.pumpAndSettle();
    expect(find.text('No motif found'), findsOneWidget);
    expect(find.text('Search all motifs'), findsNothing);
  });

  testWidgets('a screen reader gets names, favorites and a menu', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'apple');
    await tester.pumpAndSettle();
    SemanticsData data() =>
        tester.getSemantics(tile('food-apple')).getSemanticsData();
    expect(data().label, 'apple');
    expect(data().value, isEmpty);
    final action = data().customSemanticsActionIds!.single;
    expect(CustomSemanticsAction.getAction(action)!.label, 'Add to favorites');
    tester.widget<MotifTile>(tile('food-apple')).onFavorite();
    await tester.pumpAndSettle();
    expect(data().value, 'Favorites');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  for (final language in languageNames.keys) {
    testWidgets('fits with large text: $language', (tester) async {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        // Without this the app before keeps its state.
        await tester.pumpWidget(const SizedBox());
        await pump(tester, language: language, theme: theme, textScale: 2);
        final l10n = lookupAppL10n(Locale(language));
        await tester.longPress(find.byType(MotifTile).first);
        await tester.pumpAndSettle();
        expect(find.text(l10n.motifsUse), findsOneWidget);
        await tester.tap(
          find.widgetWithText(KeyButton, l10n.motifsAddFavorite),
        );
        await tester.pumpAndSettle();
        expect(find.text(l10n.motifsRemoveFavorite), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('1,500 motifs open, search and scroll at once', (tester) async {
    final watch = Stopwatch()..start();
    await pump(tester, catalog: manyMotifs(harness.motifs, 1500));
    // Only what is on screen is built.
    expect(find.byType(MotifTile).evaluate().length, lessThan(80));

    await tester.enterText(find.byType(TextField), 'apple');
    await tester.pump();
    expect(shown(tester), isNotEmpty);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    final list = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(list.position.maxScrollExtent, greaterThan(20000));
    for (var i = 0; i < 20; i++) {
      await tester.fling(find.byType(GridView), const Offset(0, -400), 4000);
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(MotifTile).evaluate().length, lessThan(80));
    }
    await tester.pumpAndSettle();
    expect(list.position.pixels, greaterThan(4000));
    // Far above what it takes, but far below building every motif each time.
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
  });
}
