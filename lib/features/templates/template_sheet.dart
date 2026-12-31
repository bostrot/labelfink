import 'dart:math' as math;

import '../../core/model/cable_fold.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../cables/cable_design.dart';
import '../editor/geometry.dart';

/// The few layouts all templates share. They follow the length of the label;
/// 14 × 40 mm is what they are drawn for. In languages that run from right to
/// left the picture comes first on the right.
class TemplateSheet {
  TemplateSheet(this.media, {required this.name, this.mirrored = false});

  final LabelMedia media;
  final String name;
  final bool mirrored;

  /// Nothing is cut off between these two, on any roll.
  static const double _start = 8;
  late final double _width = printableArea(media).width - 2 * _start;

  static const _handwriting = 'pacifico';
  static const _narrow = 'oswald';

  bool get _small => _width < 280;

  /// Room for a picture; the words need the rest.
  double get _picture => _small ? 60 : 76;
  double get _besidePicture => _picture + 12;

  /// [x] counts from the side where reading begins.
  ElementBox _box(double x, double y, double width, double height) =>
      ElementBox(
        _start + (mirrored ? _width - x - width : x),
        y,
        width,
        height,
      );

  LabelDocument _label(String id, List<LabelElement> elements) =>
      LabelDocument(id: id, name: name, media: media, elements: elements);

  MotifElement _motif(String id, ElementBox box) =>
      MotifElement(id: 'motif', box: box, motifId: id);

  MotifElement _motifAtStart(String id) =>
      _motif(id, _box(0, (96 - _picture) / 2, _picture, _picture));

  TextElement _text(
    String text,
    ElementBox box, {
    String id = 'text',
    String font = InkTextStyle.defaultFontId,
    InkAlign align = InkAlign.start,
    bool? bold,
    bool invert = false,
  }) => TextElement(
    id: id,
    box: box,
    text: text,
    style: InkTextStyle(
      fontId: font,
      size: 88,
      align: align,
      bold: bold ?? font != _handwriting,
      invert: invert,
    ),
  );

  DateElement _date(
    ElementBox box, {
    int days = 0,
    int months = 0,
    String pattern = 'yMd',
    InkAlign align = InkAlign.start,
    bool bold = false,
  }) => DateElement(
    id: 'date',
    box: box,
    offsetDays: days,
    offsetMonths: months,
    pattern: pattern,
    style: InkTextStyle(size: 88, align: align, bold: bold),
  );

  /// Picture and words side by side.
  LabelDocument picture(
    String id,
    String motif,
    String text, {
    bool handwritten = false,
    bool narrow = false,
  }) => _label(id, [
    _motifAtStart(motif),
    _text(
      text,
      _box(_besidePicture, 8, _width - _besidePicture, 80),
      font: handwritten ? _handwriting : (narrow ? _narrow : 'rubik'),
    ),
  ]);

  /// Picture, words and a smaller line of words.
  LabelDocument pictureWithLine(
    String id,
    String motif,
    String text,
    String line, {
    bool lineFirst = false,
  }) {
    final width = _width - _besidePicture;
    return _label(id, [
      _motifAtStart(motif),
      _text(
        line,
        _box(_besidePicture, lineFirst ? 8 : 62, width, 26),
        id: 'line',
        bold: false,
      ),
      _text(text, _box(_besidePicture, lineFirst ? 38 : 6, width, 52)),
    ]);
  }

  /// Picture, words and a date worked out when printing.
  LabelDocument pictureWithDate(
    String id,
    String motif,
    String text, {
    int days = 0,
    int months = 0,
    String pattern = 'yMd',
    bool handwritten = false,
  }) {
    final width = _width - _besidePicture;
    return _label(id, [
      _motifAtStart(motif),
      _date(
        _box(_besidePicture, 58, width, 30),
        days: days,
        months: months,
        pattern: pattern,
      ),
      _text(
        text,
        _box(_besidePicture, 6, width, 48),
        font: handwritten ? _handwriting : 'rubik',
      ),
    ]);
  }

  /// Small words above a large date; the date is what matters.
  LabelDocument dateBelow(
    String id,
    String text, {
    String? motif,
    int days = 0,
    int months = 0,
    String pattern = 'yMd',
  }) {
    final from = motif == null ? 0.0 : _besidePicture;
    final align = motif == null ? InkAlign.center : InkAlign.start;
    return _label(id, [
      if (motif != null) _motifAtStart(motif),
      _text(text, _box(from, 8, _width - from, 34), align: align, bold: false),
      _date(
        _box(from, 46, _width - from, 42),
        days: days,
        months: months,
        pattern: pattern,
        align: align,
        bold: true,
      ),
    ]);
  }

  /// Picture and words with a frame around them.
  LabelDocument framed(
    String id,
    String motif,
    String text, {
    bool handwritten = false,
  }) {
    final size = _picture - 14;
    return _label(id, [
      FrameElement(
        id: 'frame',
        box: _box(0, 2, _width, 92),
        stroke: 4,
        radius: 14,
      ),
      _motif(motif, _box(12, (96 - size) / 2, size, size)),
      _text(
        text,
        _box(size + 22, 14, _width - size - 36, 68),
        font: handwritten ? _handwriting : 'rubik',
      ),
    ]);
  }

  /// White words on black: seen from across the room.
  LabelDocument loud(String id, String motif, String text) => _label(id, [
    _motifAtStart(motif),
    _text(
      text,
      _box(_besidePicture, 6, _width - _besidePicture, 84),
      align: InkAlign.center,
      invert: true,
    ),
  ]);

  /// The same picture on both sides.
  LabelDocument between(String id, String motif, String text) {
    final size = _small ? 44.0 : 60.0;
    return _label(id, [
      _motif(motif, _box(0, (96 - size) / 2, size, size)),
      _motif(
        motif,
        _box(_width - size, (96 - size) / 2, size, size),
      ).withId('motif-2'),
      _text(
        text,
        _box(size + 8, 8, _width - 2 * size - 16, 80),
        align: InkAlign.center,
      ),
    ]);
  }

  /// A short number or letter in black, then words.
  LabelDocument badge(String id, String mark, String text) => _label(id, [
    _text(
      mark,
      _box(0, 10, _picture, 76),
      id: 'badge',
      align: InkAlign.center,
      invert: true,
    ),
    _text(text, _box(_besidePicture, 8, _width - _besidePicture, 80)),
  ]);

  /// A black band with small words, and a line to fill in below it.
  LabelDocument band(String id, String title, String text) => _label(id, [
    _text(
      title,
      _box(0, 2, _width, 34),
      id: 'band',
      align: InkAlign.center,
      invert: true,
    ),
    _text(text, _box(0, 40, _width, 52), align: InkAlign.center),
  ]);

  /// Goes round a cable; the words are there more than once. On a label too
  /// short for a flag it starts wrapped.
  LabelDocument cable(String id, String? motif, String text, CableFold fold) =>
      CableDesign(
        text: text,
        motif: motif,
        fold: fold.hasRoom(media)
            ? fold
            : fold.copyWith(style: CableStyle.wrap),
        media: media,
        mirrored: mirrored,
      ).draw(id).copyWith(name: name);

  /// Lines of the same size.
  LabelDocument lines(String id, String text) =>
      _label(id, [_text(text, _box(0, 4, _width, 88), bold: false)]);

  /// The content of the code is what has to be changed, so it comes last.
  LabelDocument qr(String id, String data, String text) => _label(id, [
    _text(text, _box(100, 12, _width - 100, 72)),
    CodeElement(id: 'code', box: _box(0, 4, 88, 88), data: data),
  ]);

  LabelDocument barcode(String id, String data, String text) => _label(id, [
    _text(text, _box(0, 4, _width, 26), align: InkAlign.center),
    CodeElement(
      id: 'code',
      box: _box(0, 34, math.min(_width, 304), 58),
      kind: CodeKind.code128,
      data: data,
      showText: true,
    ),
  ]);
}
