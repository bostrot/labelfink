import 'dart:convert';

import 'package:flutter/services.dart';

import 'motif.dart';
import 'motif_search.dart';

/// All motifs of the app, read from `assets/motifs/`.
class MotifCatalog {
  MotifCatalog({
    required Iterable<Motif> motifs,
    required this.sources,
    Map<String, Map<String, String>> words = const {},
  }) : _words = {...words},
       _raw = const {},
       _byId = {for (final motif in motifs) motif.id: motif};

  MotifCatalog._({
    required Iterable<Motif> motifs,
    required this.sources,
    required Map<String, List<String>> raw,
  }) : _words = {},
       _raw = raw,
       _byId = {for (final motif in motifs) motif.id: motif};

  final Map<String, AssetSource> sources;
  final Map<String, Motif> _byId;

  /// Language code to motif id to search words; the first one is the name.
  final Map<String, Map<String, String>> _words;

  /// Language code to the contents of its files. A phone needs two of the
  /// eight languages, so they are read when asked for.
  final Map<String, List<String>> _raw;

  final Map<String, MotifIndex> _indexes = {};

  /// In this order on screen; a category without motifs is left out.
  static const categoryOrder = [
    'household',
    'kitchen',
    'food',
    'spices',
    'office',
    'cables',
    'tools',
    'garden',
    'moving',
    'children',
    'animals',
    'seasons',
    'warnings',
    'arrows',
    'laundry',
    'health',
  ];

  late final List<Motif> all = List.unmodifiable(_byId.values);

  Motif? operator [](String id) => _byId[id];

  late final List<String> categories = () {
    final there = {for (final motif in all) motif.category};
    return List<String>.unmodifiable(categoryOrder.where(there.contains));
  }();

  List<Motif> inCategory(String category) => [
    for (final motif in all)
      if (motif.category == category) motif,
  ];

  String nameOf(String id, String language) {
    final words = _wordsOf(language)[id] ?? _wordsOf('en')[id] ?? '';
    return words.split(',').first.trim();
  }

  Map<String, String> _wordsOf(String language) => _words[language] ??= {
    for (final file in _raw[language] ?? const <String>[])
      ...(jsonDecode(file) as Map).cast<String, String>(),
  };

  MotifIndex _indexOf(String language) =>
      _indexes[language] ??= MotifIndex(_wordsOf(language));

  /// Motifs that have every word of [query] in [language] or in English, best
  /// first. Accents do not matter. When nothing fits, words with small typing
  /// mistakes count too.
  List<Motif> search(String query, String language) {
    final folded = foldForSearch(query).replaceAll(',', ' ').trim();
    final parts = [
      for (final word in folded.split(' '))
        if (word.isNotEmpty) QueryPart(word, language),
    ];
    if (parts.isEmpty) return all;
    final own = _indexOf(language);
    final english = language == 'en' ? null : _indexOf('en');
    final exact = [
      for (final part in parts)
        _best(own.find(part, inside: true), english?.find(part, inside: false)),
    ];
    var points = _inAll(exact);
    if (points.isEmpty) {
      points = _inAll([
        for (final (index, part) in parts.indexed)
          exact[index].isNotEmpty
              ? exact[index]
              : _best(own.findSimilar(part), english?.findSimilar(part)),
      ]);
    }
    for (final id in points.keys) {
      if (own.isNamed(id, folded)) points[id] = points[id]! + 10;
    }
    final hits = [
      for (final (place, motif) in all.indexed)
        if (points[motif.id] case final sum?) (sum, place, motif),
    ]..sort((a, b) => a.$1 == b.$1 ? a.$2 - b.$2 : b.$1 - a.$1);
    return [for (final (_, _, motif) in hits) motif];
  }

  /// The higher points of both; the user's own language wins a tie.
  static Map<String, int> _best(Map<String, int> own, Map<String, int>? other) {
    final best = {
      for (final MapEntry(:key, :value) in own.entries) key: value * 2,
    };
    for (final MapEntry(:key, :value) in (other ?? const {}).entries) {
      final points = value * 2 - 1;
      if (points > (best[key] ?? 0)) best[key] = points;
    }
    return best;
  }

  /// Sums for the motifs that are in each of [parts].
  static Map<String, int> _inAll(List<Map<String, int>> parts) => {
    for (final id in parts.first.keys)
      if (parts.every((part) => part.containsKey(id)))
        id: parts.fold(0, (sum, part) => sum + part[id]!),
  };

  static Future<MotifCatalog> load(AssetBundle bundle) async {
    final manifest = await AssetManifest.loadFromAssetBundle(bundle);
    final files = [
      for (final file in manifest.listAssets())
        if (file.startsWith('assets/motifs/') && file.endsWith('.json')) file,
    ];
    final contents = await Future.wait([
      for (final file in files) bundle.loadString(file, cache: false),
    ]);
    final motifs = <Motif>[];
    final sources = <String, AssetSource>{};
    final raw = <String, List<String>>{};
    for (final (index, file) in files.indexed) {
      if (file.startsWith('assets/motifs/words/')) {
        // words/<category>.<language>.json
        final language = file.split('.').reversed.elementAt(1);
        (raw[language] ??= []).add(contents[index]);
        continue;
      }
      final json = (jsonDecode(contents[index]) as Map).cast<String, Object?>();
      final category = json['category']! as String;
      for (final entry in (json['sources']! as Map).entries) {
        sources[entry.key as String] = AssetSource.fromJson(
          entry.key as String,
          (entry.value as Map).cast<String, Object?>(),
        );
      }
      for (final item in json['motifs']! as List) {
        motifs.add(
          Motif.fromJson(category, (item as Map).cast<String, Object?>()),
        );
      }
    }
    return MotifCatalog._(motifs: motifs, sources: sources, raw: raw);
  }
}
