import '../../core/catalog/motif_catalog.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../../l10n/l10n.dart';
import 'label_template.dart';
import 'starter_templates.dart';

/// Finds templates by name, group, the words on them and what their pictures
/// show, in the language of the app and in English.
class TemplateSearch {
  TemplateSearch(AppL10n l10n, AppL10n english, MotifCatalog motifs) {
    for (final (words, language) in [
      (l10n, l10n.localeName),
      (english, 'en'),
    ]) {
      final code = language.split('_').first;
      for (final template in labelTemplates(words)) {
        final label = template.draw(LabelMedia.standard);
        _words[template.id] = [
          ?_words[template.id],
          fold(template.name),
          fold(template.group.name(words)),
          fold(_onLabel(label)),
          for (final element in label.elements)
            if (element is MotifElement)
              fold(motifs.nameOf(element.motifId, code)),
        ].join(' ');
      }
    }
  }

  final Map<String, String> _words = {};

  static String _onLabel(LabelDocument label) => [
    for (final element in label.elements)
      if (element is TextElement) element.text,
  ].join(' ');

  /// Whether every word of [query] is somewhere in the words of [template].
  bool matches(LabelTemplate template, String query) {
    final words = _words[template.id] ?? '';
    return fold(query).split(' ').every(words.contains);
  }

  /// Small letters without accents, one space between words.
  static String fold(String text) {
    const from = 'áàâãäåéèêëíìîïóòôõöúùûüçñ';
    const to = 'aaaaaaeeeeiiiiooooouuuucn';
    final out = StringBuffer();
    for (final char in text.toLowerCase().replaceAll('ß', 'ss').split('')) {
      final at = from.indexOf(char);
      out.write(at < 0 ? char : to[at]);
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
