import '../../core/catalog/motif_catalog.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../../l10n/l10n.dart';
import 'geometry.dart';
import 'tools/code/code_content.dart';
import 'tools/editor_tool.dart';

/// "Text, Sea salt": what a screen reader says for an element.
String elementName(AppL10n l10n, MotifCatalog motifs, LabelElement element) {
  final kind = editorTools
      .where((tool) => tool.handles(element))
      .map((tool) => tool.name(l10n))
      .firstOrNull;
  final content = switch (element) {
    TextElement(:final text) => text.trim().replaceAll(RegExp(r'\s+'), ' '),
    MotifElement(:final motifId) when motifs[motifId] != null => motifs.nameOf(
      motifId,
      l10n.localeName.split('_').first,
    ),
    CodeElement(:final data) => codeWords(l10n, data),
    DateElement(:final prefix) => prefix,
    MotifElement() || ImageElement() || FrameElement() => '',
  };
  return [?kind, if (content.isNotEmpty) content].join(', ');
}

/// What may be said aloud about a code. Never the password of a Wi-Fi network,
/// also not of one that the forms cannot read.
String codeWords(AppL10n l10n, String data) {
  if (data.trimLeft().toUpperCase().startsWith('WIFI:')) return l10n.codeWifi;
  return switch (CodeContent.read(data)) {
    ContactContent() => l10n.codeContact,
    _ => data,
  };
}

/// Where an element is and how large, in millimetres from the edge of the
/// printable part.
String elementPlace(AppL10n l10n, ElementBox box) {
  double mm(double dots) => dots / LabelMedia.dotsPerMm;
  final bounds = boundsOf(box);
  return [
    l10n.editorPlace(
      mm(bounds.left),
      mm(bounds.top),
      mm(box.width),
      mm(box.height),
    ),
    if (box.turns != 0) l10n.editorTurned(box.turns.round()),
  ].join(', ');
}
