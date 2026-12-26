import 'dart:convert';

import 'package:flutter/services.dart';

import '../model/label_element.dart';

/// Sections of the font picker, in this order.
enum FontGroup { clean, condensed, serif, rounded, handwriting, mono, display }

/// A font that ships with the app.
class LabelFont {
  LabelFont({
    required this.id,
    required this.name,
    required this.group,
    required this.files,
    required this.scripts,
    required this.author,
    required this.license,
    required this.url,
    this.copyright = '',
    this.covers = '',
    this.fallback = false,
  });

  final String id;
  final String name;
  final FontGroup group;

  /// File names in `assets/fonts/files/`, regular first, then bold.
  final List<String> files;

  /// ISO 15924 codes of the scripts the font has every letter of, such as
  /// `Latn` or `Deva`; checked by `tool/assets/import_fonts.py`.
  final List<String> scripts;
  final String author;
  final String license;
  final String url;

  /// The copyright line in the font file; empty when it has none.
  final String copyright;

  /// The characters in the file as hex ranges, `20-7e a0`. Without Chinese
  /// characters: [scripts] tells about those.
  final String covers;

  /// Used for letters the chosen font does not have; not in the picker.
  final bool fallback;

  /// Whether bold looks any different: a font with one file has one weight.
  bool get hasBold => files.length > 1;

  late final List<(int, int)> _ranges = [
    for (final part in covers.split(' '))
      if (part.split('-') case [final first, ...final rest]
          when first.isNotEmpty)
        (
          int.parse(first, radix: 16),
          int.parse(rest.firstOrNull ?? first, radix: 16),
        ),
  ];

  /// Whether the font can write [rune] itself. Rare Chinese characters may
  /// still come from the fallback.
  bool has(int rune) {
    if (_isChinese(rune)) return scripts.contains('Hans');
    var low = 0;
    var high = _ranges.length - 1;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      final (first, last) = _ranges[middle];
      if (rune < first) {
        high = middle - 1;
      } else if (rune > last) {
        low = middle + 1;
      } else {
        return true;
      }
    }
    return false;
  }

  /// Whether all of [text] comes out in this font.
  bool canWrite(String text) =>
      text.runes.every((rune) => _isInvisible(rune) || has(rune));

  static bool _isChinese(int rune) => rune >= 0x2e80 && rune <= 0x9fff;

  /// Line breaks, joiners and direction marks.
  static bool _isInvisible(int rune) =>
      rune < 0x20 ||
      rune >= 0x200b && rune <= 0x200f ||
      rune >= 0x202a && rune <= 0x202e ||
      rune >= 0x2060 && rune <= 0x2069 ||
      rune >= 0xfe00 && rune <= 0xfe0f;

  /// The Flutter family name.
  String get family => 'label-$id';

  factory LabelFont.fromJson(Map<String, Object?> json) => LabelFont(
    id: json['id']! as String,
    name: json['name']! as String,
    group: FontGroup.values.asNameMap()[json['group']] ?? FontGroup.clean,
    files: (json['files']! as List).cast<String>(),
    scripts: (json['scripts'] as List? ?? const ['Latn']).cast<String>(),
    author: json['author'] as String? ?? '',
    license: json['license'] as String? ?? 'OFL-1.1',
    url: json['url'] as String? ?? '',
    copyright: json['copyright'] as String? ?? '',
    covers: json['covers'] as String? ?? '',
    fallback: json['fallback'] as bool? ?? false,
  );
}

/// All fonts of the app, read from `assets/fonts/*.json`. The files
/// themselves are only loaded once a font is used.
class FontCatalog {
  FontCatalog(this._bundle, Iterable<LabelFont> fonts)
    : _byId = {for (final font in fonts) font.id: font};

  final AssetBundle _bundle;
  final Map<String, LabelFont> _byId;
  final Map<String, Future<void>> _loading = {};

  List<LabelFont> get all => [
    for (final font in _byId.values)
      if (!font.fallback) font,
  ];

  List<LabelFont> get everything => _byId.values.toList(growable: false);

  LabelFont? operator [](String id) => _byId[id];

  List<LabelFont> inGroup(FontGroup group) => [
    for (final font in all)
      if (font.group == group) font,
  ];

  /// Families to try after the chosen one, so a label looks the same on
  /// every phone.
  List<String> get fallbackFamilies => [
    for (final font in _byId.values)
      if (font.fallback) font.family,
  ];

  /// Loads [id], and the fallback fonts for letters of [text] it does not
  /// have.
  Future<void> ensureLoaded(String id, {String text = ''}) {
    final font = _byId[id] ?? _byId[InkTextStyle.defaultFontId];
    final missing = {
      for (final rune in text.runes)
        if (!LabelFont._isInvisible(rune) &&
            // Only the fallback has the rare Chinese characters too.
            (font == null || LabelFont._isChinese(rune) || !font.has(rune)))
          rune,
    };
    return Future.wait([
      if (font != null) _load(font),
      for (final other in _byId.values)
        if (other.fallback && missing.any(other.has)) _load(other),
    ]);
  }

  Future<void> _load(LabelFont font) => _loading[font.id] ??= () async {
    final loader = FontLoader(font.family);
    for (final file in font.files) {
      loader.addFont(_bundle.load('assets/fonts/files/$file'));
    }
    await loader.load();
  }();

  static Future<FontCatalog> load(AssetBundle bundle) async {
    final manifest = await AssetManifest.loadFromAssetBundle(bundle);
    final fonts = <LabelFont>[];
    for (final file in manifest.listAssets()) {
      if (!file.startsWith('assets/fonts/') || !file.endsWith('.json')) {
        continue;
      }
      final items = jsonDecode(await bundle.loadString(file)) as List;
      for (final item in items) {
        fonts.add(LabelFont.fromJson((item as Map).cast<String, Object?>()));
      }
    }
    return FontCatalog(bundle, fonts);
  }
}
