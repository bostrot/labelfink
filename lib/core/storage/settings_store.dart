import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../printer/printer_transport.dart';

/// Order of the saved labels; favourites always come first.
enum LabelSort { changed, name, printed }

@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.language,
    this.density = 12,
    this.printer,
    this.introDone = false,
    this.labelSort = LabelSort.changed,
    this.noticeAsked = false,
  });

  final ThemeMode themeMode;

  /// A language code, or null to follow the phone.
  final String? language;

  /// 1 to 15.
  final int density;

  /// Connected again when the app opens.
  final FoundPrinter? printer;
  final bool introDone;
  final LabelSort labelSort;

  /// Android's question about notifications came up once.
  final bool noticeAsked;

  AppSettings copyWith({
    ThemeMode? themeMode,
    String? Function()? language,
    int? density,
    FoundPrinter? Function()? printer,
    bool? introDone,
    LabelSort? labelSort,
    bool? noticeAsked,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    language: language == null ? this.language : language(),
    density: density ?? this.density,
    printer: printer == null ? this.printer : printer(),
    introDone: introDone ?? this.introDone,
    labelSort: labelSort ?? this.labelSort,
    noticeAsked: noticeAsked ?? this.noticeAsked,
  );
}

class SettingsStore {
  SettingsStore(this._prefs);

  final SharedPreferences _prefs;

  AppSettings read() {
    final printerId = _prefs.getString('printerId');
    return AppSettings(
      themeMode:
          ThemeMode.values.asNameMap()[_prefs.getString('themeMode')] ??
          ThemeMode.system,
      language: _prefs.getString('language'),
      density: (_prefs.getInt('density') ?? 12).clamp(1, 15),
      printer: printerId == null
          ? null
          : FoundPrinter(
              id: printerId,
              name: _prefs.getString('printerName') ?? '',
            ),
      introDone: _prefs.getBool('introDone') ?? false,
      labelSort:
          LabelSort.values.asNameMap()[_prefs.getString('labelSort')] ??
          LabelSort.changed,
      noticeAsked: _prefs.getBool('noticeAsked') ?? false,
    );
  }

  Future<void> write(AppSettings settings) async {
    Future<void> text(String key, String? value) =>
        value == null ? _prefs.remove(key) : _prefs.setString(key, value);
    await Future.wait([
      text('themeMode', settings.themeMode.name),
      text('labelSort', settings.labelSort.name),
      text('language', settings.language),
      text('printerId', settings.printer?.id),
      text('printerName', settings.printer?.name),
      _prefs.setInt('density', settings.density),
      _prefs.setBool('introDone', settings.introDone),
      _prefs.setBool('noticeAsked', settings.noticeAsked),
    ]);
  }
}
