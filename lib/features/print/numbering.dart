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

  /// Null when there is no text to put a number on.
  static Numbering? of(LabelDocument label) {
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
    if (plain == null) return null;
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
