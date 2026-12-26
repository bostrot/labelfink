import 'package:labelfink/core/catalog/motif.dart';
import 'package:labelfink/core/catalog/motif_catalog.dart';
import 'package:labelfink/l10n/l10n.dart';

/// [count] made-up motifs: the real drawings again and again, each with words
/// that no other motif has.
MotifCatalog manyMotifs(MotifCatalog real, int count) {
  final motifs = <Motif>[];
  final words = {
    for (final code in languageNames.keys) code: <String, String>{},
  };
  for (var i = 0; i < count; i++) {
    final from = real.all[i % real.all.length];
    final id = '${from.category}-made-up-$i';
    motifs.add(
      Motif(
        id: id,
        category: from.category,
        sourceId: from.sourceId,
        width: from.width,
        height: from.height,
        shapes: from.shapes,
      ),
    );
    for (final MapEntry(key: code, value: list) in words.entries) {
      final name = real.nameOf(from.id, code);
      final own = String.fromCharCodes([
        for (var n = i + 1000; n > 0; n ~/= 26) 97 + n % 26,
      ]);
      list[id] = [
        '$name $own',
        for (final tail in ['ung', 'baum', 'kasten', 'e', 'lich', 'tor'])
          '$own$tail',
      ].join(', ');
    }
  }
  return MotifCatalog(motifs: motifs, sources: real.sources, words: words);
}
