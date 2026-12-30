import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/catalog/font_catalog.dart';
import 'core/catalog/motif_catalog.dart';
import 'core/storage/file_label_store.dart';
import 'core/storage/settings_store.dart';
import 'printer/file_rest_store.dart';
import 'printer/transports.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Rubik',
    ], await rootBundle.loadString('assets/licenses/OFL-1.1.txt'));
  });
  final Directory folder = await getApplicationSupportDirectory();
  final store = FileLabelStore(folder);
  final (prefs, motifs, fonts, _) = await (
    SharedPreferences.getInstance(),
    MotifCatalog.load(rootBundle),
    FontCatalog.load(rootBundle),
    store.open(),
  ).wait;
  runApp(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(SettingsStore(prefs)),
        labelStoreProvider.overrideWithValue(store),
        motifCatalogProvider.overrideWithValue(motifs),
        fontCatalogProvider.overrideWithValue(fonts),
        restStoreProvider.overrideWithValue(FileRestStore(folder)),
        printerTransportProvider.overrideWithValue(createTransport()),
      ],
      child: const LabelfinkApp(),
    ),
  );
}
