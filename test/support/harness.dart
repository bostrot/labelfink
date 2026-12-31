import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/features/print/job_drawing.dart';
import 'package:labelfink/app/app.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/core/catalog/font_catalog.dart';
import 'package:labelfink/core/catalog/motif_catalog.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/render/label_renderer.dart';
import 'package:labelfink/core/storage/label_store.dart';
import 'package:labelfink/core/storage/settings_store.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app with a fake printer, a store in memory and the real assets.
///
///     late final Harness harness;
///     setUpAll(() async => harness = await Harness.load());
///     testWidgets('...', (tester) async {
///       final app = await harness.pump(tester);
///       ...
///       await app.close(tester);
///     });
class Harness {
  Harness._(this.motifs, this.fonts);

  final MotifCatalog motifs;
  final FontCatalog fonts;

  static Future<Harness> load() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    final rubik = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/brand/Rubik.ttf'));
    final (motifs, fonts, _, _) = await (
      MotifCatalog.load(rootBundle),
      FontCatalog.load(rootBundle),
      icons.load(),
      rubik.load(),
    ).wait;
    return Harness._(motifs, fonts);
  }

  InkLabelRenderer renderer({LabelStore? store, String locale = 'en'}) =>
      InkLabelRenderer(
        fonts: fonts,
        motifs: motifs,
        readImage: (store ?? MemoryLabelStore()).readImage,
        locale: locale,
      );

  Future<TestApp> pump(
    WidgetTester tester, {
    String? at,
    String language = 'en',
    ThemeMode theme = ThemeMode.light,
    FoundPrinter? printer = const FoundPrinter(id: 'fake-p21', name: 'P21'),
    List<LabelDocument> labels = const [],
    FakeTransport? transport,
    RestStore? rests,
    DateTime Function()? now,
    Size size = const Size(412, 892),
    double pixels = 2,
    LabelRenderer Function(LabelRenderer real)? renderer,
    Widget Function(Widget app)? wrap,
  }) async {
    tester.view.devicePixelRatio = pixels;
    tester.view.physicalSize = size * pixels;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsStore(prefs);
    await settings.write(
      AppSettings(
        language: language,
        themeMode: theme,
        printer: printer,
        introDone: true,
      ),
    );
    final fake = transport ?? FakeTransport();
    final store = MemoryLabelStore(labels);
    final watched = _WatchedFonts(rootBundle, fonts.everything);
    final app = ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(settings),
        labelStoreProvider.overrideWithValue(store),
        motifCatalogProvider.overrideWithValue(motifs),
        // A new one each time: it remembers futures, and those belong to the
        // clock of the test that made them.
        fontCatalogProvider.overrideWithValue(watched),
        restStoreProvider.overrideWithValue(rests),
        if (renderer != null)
          rendererProvider.overrideWith(
            (ref) => renderer(
              InkLabelRenderer(
                fonts: watched,
                motifs: motifs,
                readImage: store.readImage,
                locale: language,
              ),
            ),
          ),
        jobDrawingProvider.overrideWithValue(JobDrawing(now: now)),
        printerTransportProvider.overrideWithValue(fake),
      ],
      child: LabelfinkApp(initialLocation: at),
    );
    await tester.pumpWidget(wrap == null ? app : wrap(app));
    final running = TestApp._(fake, store, settings, watched);
    await running.settle(tester);
    return running;
  }
}

class TestApp {
  TestApp._(this.printer, this.store, this.settings, this._fonts);

  final FakeTransport printer;
  final MemoryLabelStore store;
  final SettingsStore settings;
  final _WatchedFonts _fonts;

  /// Labels are drawn in real time, everything else in test time: let both
  /// move on.
  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Until [what] is there. Better than guessing how long drawing takes.
  Future<void> until(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 1000 && what.evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    expect(what, findsWidgets);
  }

  /// Ends the timers of the printer; the last line of every test.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    // Flutter shows a text of its own after a test, and a font that arrives
    // there makes the test fail.
    for (var i = 0, quiet = 0; i < 400 && quiet < 2; i++) {
      quiet = _fonts.loading == 0 ? quiet + 1 : 0;
      await settle(tester, 1);
    }
    expect(_fonts.loading, 0, reason: 'a font never arrived');
    await tester.pump(const Duration(minutes: 5));
  }
}

/// Knows whether fonts are still on their way.
class _WatchedFonts extends FontCatalog {
  _WatchedFonts(super.bundle, super.fonts);

  int loading = 0;

  @override
  Future<void> ensureLoaded(String id, {String text = ''}) async {
    loading++;
    try {
      await super.ensureLoaded(id, text: text);
    } finally {
      loading--;
    }
  }
}
