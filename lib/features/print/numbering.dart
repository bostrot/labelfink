import 'dart:math' as math;

import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';

/// Counts up from label to label: `Box 1`, `Box 2`, `Box 3`.
///
/// A number at the end of a text is the one that counts, with its leading
/// zeros. Without one, the number goes behind the first text. The end of a
/// date, a price or a phone number is left alone.
class Numbering {
  const Numbering._(this._elementId, this._before, this._digits, this.first);

  static final _ending = RegExp(r'(?<!\d)(?<!\d[.,:/ \-])\d{1,6}$');

  static const int highest = 999999;

  /// Null when there is no text to put a number on, or without [add] no number.
  static Numbering? of(LabelDocument label, {bool add = true}) {
    TextElement? plain;
    for (final element in label.elements) {
      if (element is! TextElement) continue;
      final text = element.text.trimRight();
      if (text.isEmpty) continue;
      final number = _ending.stringMatch(text);
      if (number != null) {
        return Numbering._(
          element.id,
          text.substring(0, text.length - number.length),
          number.length,
          int.parse(number),
        );
      }
      plain ??= element;
    }
    if (plain == null || !add) return null;
    return Numbering._(plain.id, '${plain.text.trimRight()} ', 1, 1);
  }

  final String _elementId;
  final String _before;
  final int _digits;

  /// The number already on the label, else 1.
  final int first;

  String text(int number) => '$_before${'$number'.padLeft(_digits, '0')}';

  /// The same on one line, to talk about it.
  String name(int number) =>
      text(number).trim().replaceAll(RegExp(r'\s+'), ' ');

  LabelDocument apply(LabelDocument label, int number) => label.copyWith(
    elements: [
      for (final element in label.elements)
        element is TextElement && element.id == _elementId
            ? element.copyWith(text: text(number))
            : element,
    ],
  );
}

/// The numbers of a whole job. Of a label for both ends of a cable each end
/// counts from its own number: `Port 1` and `Panel 13`, then `Port 2` and
/// `Panel 14`. An end without a number stays as it is.
class JobNumbering {
  const JobNumbering._(this._ends);

  /// Null when nothing on [label] can count.
  static JobNumbering? of(LabelDocument label) {
    final ends = label.ends;
    final all = [
      for (final end in ends) (end, Numbering.of(end, add: ends.length == 1)),
    ];
    return all.every((end) => end.$2 == null) ? null : JobNumbering._(all);
  }

  final List<(LabelDocument, Numbering?)> _ends;

  /// The number the job starts with, on the first end that has one.
  int get first => _ends.map((end) => end.$2).nonNulls.first.first;

  /// Another start than [first] moves the numbers of the other end as far.
  int _number(Numbering end, int start, int index) =>
      math.max(0, end.first + start - first) + index;

  /// Copy [index], counted from 0, of a job that starts with [start]: one
  /// label, or one for each end. With what tells it apart, if it counts.
  List<(LabelDocument, String?)> copy(int start, int index) => [
    for (final (label, end) in _ends)
      if (end == null)
        (label, null)
      else
        (
          end.apply(label, _number(end, start, index)),
          end.name(_number(end, start, index)),
        ),
  ];

  /// The numbers of that copy in words, such as `Port 2 · Panel 14`.
  String name(int start, int index) =>
      {for (final (_, name) in copy(start, index)) ?name}.join(' · ');
}
