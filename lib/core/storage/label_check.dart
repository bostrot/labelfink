import 'dart:convert';

import '../model/label_document.dart';

const _longestMm = 1000;
const _widestMm = 100;
const _mostElements = 1000;
const _largestNumber = 100000;

/// Reads one label from JSON that may be damaged, old or made by somebody
/// else. Throws when it cannot be drawn: one impossible number would
/// otherwise take the whole list of labels down with it.
LabelDocument readLabel(Object? json) {
  if (json is! Map) throw const FormatException('Not a label');
  _checkNumbers(json);
  final label = LabelDocument.fromJson(json.cast<String, Object?>());
  final media = label.media;
  if (label.id.isEmpty ||
      media.widthMm < 1 ||
      media.widthMm > _widestMm ||
      media.lengthMm < 1 ||
      media.lengthMm > _longestMm ||
      label.elements.length > _mostElements ||
      label.elements.any((e) => e.box.width < 0 || e.box.height < 0)) {
    throw const FormatException('Not a possible label');
  }
  return label;
}

void _checkNumbers(Object? value) {
  switch (value) {
    case final num number:
      if (!number.isFinite || number.abs() > _largestNumber) {
        throw const FormatException('Not a possible number');
      }
    case final Map<Object?, Object?> map:
      map.values.forEach(_checkNumbers);
    case final List<Object?> list:
      list.forEach(_checkNumbers);
  }
}

/// The paper, the name and everything on it, but not when it was used: equal
/// for two labels that look the same.
String labelContent(LabelDocument label) => jsonEncode(
  label.toJson()
    ..remove('id')
    ..remove('updatedAt')
    ..remove('printedAt')
    ..remove('pinned'),
);
