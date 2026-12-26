import 'package:flutter/widgets.dart';

import 'gen/app_l10n.dart';

export 'gen/app_l10n.dart' show AppL10n, lookupAppL10n;

extension Words on BuildContext {
  AppL10n get l10n => AppL10n.of(this);
}

/// The app's languages; Chinese is Simplified. English comes first because
/// it stands in for every language that is not here.
const appLocales = [
  Locale('en'),
  Locale('de'),
  Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  Locale('hi'),
  Locale('es'),
  Locale('ar'),
  Locale('fr'),
  Locale('pt'),
];

const languageNames = {
  'en': 'English',
  'de': 'Deutsch',
  'zh': '简体中文',
  'hi': 'हिन्दी',
  'es': 'Español',
  'ar': 'العربية',
  'fr': 'Français',
  'pt': 'Português',
};
