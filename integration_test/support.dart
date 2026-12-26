import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/app.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/core/catalog/font_catalog.dart';
import 'package:labelfink/core/catalog/motif_catalog.dart';
import 'package:labelfink/core/storage/file_label_store.dart';
import 'package:labelfink/core/storage/settings_store.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/practice_printer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app as `main()` builds it, on the device's own storage, with a fake
/// printer that a test can break.
class Running {
  Running._(this.printer, this.store, this.settings);

  final FakeTransport printer;
  final FileLabelStore store;
  final SettingsStore settings;

  /// [fresh] is the first start after installing. Without it the app comes up
  /// with what the last one left behind, as after a restart.
  static Future<Running> start(
    WidgetTester tester, {
    bool fresh = true,
    FakeTransport? printer,
    AppSettings Function(AppSettings)? settings,
  }) async {
    final support = await getApplicationSupportDirectory();
    final folder = Directory('${support.path}/integration');
    final prefs = await SharedPreferences.getInstance();
    if (fresh) {
      await prefs.clear();
      if (folder.existsSync()) folder.deleteSync(recursive: true);
    }
    folder.createSync(recursive: true);
    final kept = SettingsStore(prefs);
    if (settings != null) await kept.write(settings(kept.read()));
    final store = FileLabelStore(folder);
    final (motifs, fonts, _) = await (
      MotifCatalog.load(rootBundle),
      FontCatalog.load(rootBundle),
      store.open(),
    ).wait;
    final fake =
        printer ?? FakeTransport(printTime: const Duration(seconds: 1));
    await tester.pumpWidget(
      ProviderScope(
        // A new one every time, as a new process would be.
        key: UniqueKey(),
        overrides: [
          settingsStoreProvider.overrideWithValue(kept),
          labelStoreProvider.overrideWithValue(store),
          motifCatalogProvider.overrideWithValue(motifs),
          fontCatalogProvider.overrideWithValue(fonts),
          printerTransportProvider.overrideWithValue(PracticeTransport(fake)),
        ],
        child: const LabelfinkApp(),
      ),
    );
    await wait(tester);
    return Running._(fake, store, kept);
  }

  /// Ends the app; its timers go with it.
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await wait(tester, 500);
  }
}

/// Real time passes here. Spinners never settle, so no `pumpAndSettle`.
Future<void> wait(WidgetTester tester, [int milliseconds = 1200]) async {
  for (var i = 0; i < milliseconds; i += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> until(WidgetTester tester, Finder what, {int seconds = 40}) async {
  for (var i = 0; i < seconds * 10 && what.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(what, findsWidgets);
}

Future<void> tap(WidgetTester tester, Finder what) async {
  await until(tester, what);
  await tester.ensureVisible(what.first);
  await wait(tester, 300);
  await tester.tap(what.first);
  await wait(tester);
}

/// A place in the bottom bar.
Finder place(IconData icon) => find.descendant(
  of: find.byType(NavigationBar),
  matching: find.byIcon(icon),
);

final quickText = find.byKey(const ValueKey('quick-text'));
final quickPrint = find.byKey(const ValueKey('quick-print'));
