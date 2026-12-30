import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/catalog/font_catalog.dart';
import '../core/catalog/motif_catalog.dart';
import '../core/model/label_document.dart';
import '../core/render/label_renderer.dart';
import '../core/storage/label_store.dart';
import '../core/storage/settings_store.dart';
import '../printer/p21_printer_service.dart';
import '../printer/printer_service.dart';
import '../printer/printer_transport.dart';

// The first ones are handed in by main() or by a test.

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => throw UnimplementedError('settingsStoreProvider'),
);

final labelStoreProvider = Provider<LabelStore>(
  (ref) => throw UnimplementedError('labelStoreProvider'),
);

final motifCatalogProvider = Provider<MotifCatalog>(
  (ref) => throw UnimplementedError('motifCatalogProvider'),
);

final fontCatalogProvider = Provider<FontCatalog>(
  (ref) => throw UnimplementedError('fontCatalogProvider'),
);

final printerTransportProvider = Provider<PrinterTransport>(
  (ref) => throw UnimplementedError('printerTransportProvider'),
);

/// None in tests that do not ask for one.
final restStoreProvider = Provider<RestStore?>((ref) => null);

class SettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.watch(settingsStoreProvider).read();

  Future<void> change(AppSettings Function(AppSettings) update) {
    state = update(state);
    return ref.read(settingsStoreProvider).write(state);
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);

/// Turns a [ValueListenable] into provider state.
abstract class _ListenableNotifier<T> extends Notifier<T> {
  ValueListenable<T> source();

  @override
  T build() {
    final listenable = source();
    void update() => state = listenable.value;
    listenable.addListener(update);
    ref.onDispose(() => listenable.removeListener(update));
    return listenable.value;
  }
}

class _Labels extends _ListenableNotifier<List<LabelDocument>> {
  @override
  ValueListenable<List<LabelDocument>> source() =>
      ref.watch(labelStoreProvider).labels;
}

/// All saved labels, last changed first.
final labelsProvider = NotifierProvider<_Labels, List<LabelDocument>>(
  _Labels.new,
);

final printerServiceProvider = Provider<PrinterService>((ref) {
  final service = P21PrinterService(
    ref.watch(printerTransportProvider),
    store: ref.watch(restStoreProvider),
  );
  final forget = _dropDeleted(service, ref.watch(labelStoreProvider).labels);
  ref.onDispose(() {
    forget();
    service.dispose();
  });
  return service;
});

/// With a label goes what was left to print of it: a rest holds a copy.
/// Returns what ends this.
VoidCallback _dropDeleted(
  PrinterService service,
  ValueListenable<List<LabelDocument>> labels,
) {
  Set<String> saved() => {for (final label in labels.value) label.id};
  var before = saved();
  final gone = {
    // Deleted during its job, and the app was closed before the end of it.
    for (final rest in service.state.value.rests)
      if (rest.job.label case final label? when !before.contains(label.id))
        label.id,
  };
  void drop() {
    for (final rest in service.state.value.rests) {
      if (gone.contains(rest.job.label?.id)) service.dropRest(rest);
    }
  }

  void look() {
    final now = saved();
    gone
      ..addAll(before.difference(now))
      ..removeAll(now);
    before = now;
    drop();
  }

  drop();
  labels.addListener(look);
  // A job may end after its label was deleted.
  service.state.addListener(drop);
  return () {
    labels.removeListener(look);
    service.state.removeListener(drop);
  };
}

class _Printer extends _ListenableNotifier<PrinterState> {
  @override
  ValueListenable<PrinterState> source() =>
      ref.watch(printerServiceProvider).state;
}

final printerProvider = NotifierProvider<_Printer, PrinterState>(_Printer.new);

/// The language on screen; dates on labels follow it. Set by the app widget.
class LanguageController extends Notifier<String> {
  @override
  String build() => 'en';

  void show(String language) {
    if (state != language) state = language;
  }
}

final languageProvider = NotifierProvider<LanguageController, String>(
  LanguageController.new,
);

final rendererProvider = Provider<LabelRenderer>(
  (ref) => InkLabelRenderer(
    fonts: ref.watch(fontCatalogProvider),
    motifs: ref.watch(motifCatalogProvider),
    readImage: ref.watch(labelStoreProvider).readImage,
    locale: ref.watch(languageProvider),
  ),
);
