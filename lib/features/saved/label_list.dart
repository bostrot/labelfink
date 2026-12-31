import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/storage/settings_store.dart';

/// Labels with every word of [query] somewhere on them or in their name,
/// favorites first.
List<LabelDocument> findLabels(
  List<LabelDocument> labels, {
  String query = '',
  LabelSort sort = LabelSort.changed,
  bool favoritesOnly = false,
}) {
  final words = plainLetters(query).split(RegExp(r'\s+'));
  final names = <LabelDocument, String>{};
  final found = [
    for (final label in labels)
      if ((!favoritesOnly || label.pinned) && _hasAll(label, words)) label,
  ];
  final never = DateTime.fromMillisecondsSinceEpoch(0);
  int newest(DateTime? a, DateTime? b) => (b ?? never).compareTo(a ?? never);
  String name(LabelDocument label) =>
      names[label] ??= plainLetters(label.title);
  // Labels without a name come last.
  int byName(LabelDocument a, LabelDocument b) =>
      name(a).isEmpty == name(b).isEmpty
      ? name(a).compareTo(name(b))
      : (name(a).isEmpty ? 1 : -1);
  return found..sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    final order = switch (sort) {
      LabelSort.changed => 0,
      LabelSort.name => byName(a, b),
      LabelSort.printed => newest(a.printedAt, b.printedAt),
    };
    return order != 0 ? order : newest(a.updatedAt, b.updatedAt);
  });
}

bool _hasAll(LabelDocument label, List<String> words) {
  if (words.every((word) => word.isEmpty)) return true;
  final text = plainLetters(
    [
      label.name,
      ?label.cable?.otherEnd,
      ...label.series.others,
      for (final element in label.elements)
        switch (element) {
          TextElement(:final text) => text,
          CodeElement(:final data) => data,
          DateElement(:final prefix) => prefix,
          _ => '',
        },
    ].join(' '),
  );
  return words.every(text.contains);
}

const _plain = {
  'a': 'àáâãäå',
  'c': 'ç',
  'e': 'èéêë',
  'i': 'ìíîï',
  'n': 'ñ',
  'o': 'òóôõö',
  'u': 'ùúûü',
  'y': 'ýÿ',
  'ss': 'ß',
  'oe': 'œ',
  'ae': 'æ',
  'ا': 'أإآ',
};

final _letters = {
  for (final MapEntry(key: plain, value: letters) in _plain.entries)
    for (final letter in letters.split('')) letter: plain,
};

/// Combining accents, and the vowel signs Arabic mostly leaves out.
final _marks = RegExp('[\u0300-\u036f\u064b-\u0652\u0640]');

/// Small letters without accents: "Crème" is found by "creme".
String plainLetters(String text) => text
    .toLowerCase()
    .replaceAll(_marks, '')
    .split('')
    .map((letter) => _letters[letter] ?? letter)
    .join();
