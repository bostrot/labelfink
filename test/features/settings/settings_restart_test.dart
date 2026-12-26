import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/app.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/storage/label_store.dart';
import 'package:labelfink/core/storage/settings_store.dart';
import 'package:labelfink/design/keys.dart';
import 'package:labelfink/features/settings/usual_media.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<void> tap(WidgetTester tester, TestApp app, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await app.settle(tester);
  }

  testWidgets('every setting survives a restart', (tester) async {
    final app = await harness.pump(tester, at: Routes.settings);

    await tap(tester, app, find.text('14 × 40 mm'));
    await tap(tester, app, find.text('14 × 50 mm'));
    expect(find.text('14 × 50 mm'), findsOneWidget);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(7);
    await tap(tester, app, find.text('Dark'));
    await tap(tester, app, find.text('Deutsch'));
    await app.close(tester);

    // Forgets what is in memory and reads from the phone again.
    SharedPreferences.resetStatic();
    final again = SettingsStore(await SharedPreferences.getInstance());
    final transport = FakeTransport();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(again),
          labelStoreProvider.overrideWithValue(MemoryLabelStore()),
          motifCatalogProvider.overrideWithValue(harness.motifs),
          fontCatalogProvider.overrideWithValue(harness.fonts),
          printerTransportProvider.overrideWithValue(transport),
        ],
        child: const LabelfinkApp(initialLocation: Routes.settings),
      ),
    );
    await app.settle(tester);

    bool chosen(String label) => tester
        .widget<ChoiceKey>(find.widgetWithText(ChoiceKey, label))
        .selected;
    expect(find.text('Einstellungen'), findsWidgets);
    expect(find.text('14 × 50 mm'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 7);
    expect(chosen('Dunkel'), isTrue);
    expect(chosen('Deutsch'), isTrue);
    expect(
      Theme.of(tester.element(find.byType(Slider))).brightness,
      Brightness.dark,
    );
    // The known printer, set by the harness.
    expect(again.read().printer?.name, 'P21');
    await app.close(tester);
  });

  testWidgets('language and look go back to the phone', (tester) async {
    final app = await harness.pump(tester, at: Routes.settings);
    await tap(tester, app, find.text('Like the phone').first);
    await tap(tester, app, find.text('Like the phone').last);
    final settings = app.settings.read();
    expect(settings.themeMode, ThemeMode.system);
    expect(settings.language, isNull);
    await app.close(tester);
  });

  group('usual label size', () {
    Future<LabelMedia> read(Map<String, Object> saved) {
      SharedPreferences.setMockInitialValues(saved);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container.read(usualMediaProvider.future);
    }

    test('is 14 × 40 mm at first', () async {
      expect(await read({}), LabelMedia.standard);
    });

    test('damaged: 14 × 40 mm again', () async {
      for (final bad in ['', '{', '[]', '{"width":"x"}']) {
        expect(await read({'usualMedia': bad}), LabelMedia.standard);
      }
    });

    test('keeps kind, gap and tail', () async {
      for (final media in LabelMedia.presets) {
        SharedPreferences.setMockInitialValues({});
        final first = ProviderContainer();
        await first.read(usualMediaProvider.notifier).choose(media);
        first.dispose();
        SharedPreferences.resetStatic();
        final second = ProviderContainer();
        expect(await second.read(usualMediaProvider.future), media);
        second.dispose();
      }
    });
  });
}
