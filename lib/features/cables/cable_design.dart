import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/model/cable_fold.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../../core/storage/label_check.dart';

/// What people choose for a cable label, and the label it makes. The text is
/// there once; [CableFold] puts it on the label as often as needed.
@immutable
class CableDesign {
  const CableDesign({
    required this.text,
    this.motif,
    this.fold = const CableFold(),
    this.media = LabelMedia.standard,
    this.mirrored = false,
    this.size,
  });

  /// Reads a label made by [draw]. Null when it was changed in the editor:
  /// its elements could not be laid out again without losing that.
  /// Without a picture nothing tells whether it is [mirrored].
  static CableDesign? of(LabelDocument label, {bool mirrored = false}) {
    final fold = label.cable;
    if (fold == null) return null;
    // Several cables have a screen of their own.
    if (label.series.others.isNotEmpty) return null;
    final texts = label.elements.whereType<TextElement>();
    final style = texts.firstOrNull?.style;
    final motifs = label.elements.whereType<MotifElement>();
    for (final mirrored in [mirrored, !mirrored]) {
      final design = CableDesign(
        text: texts.firstOrNull?.text ?? '',
        motif: motifs.firstOrNull?.motifId,
        fold: fold,
        media: label.media,
        mirrored: mirrored,
        size: style == null || style.autoFit ? null : style.size,
      );
      final drawn = design
          .draw(label.id)
          .copyWith(name: label.name, series: label.series);
      if (labelContent(drawn) == labelContent(label)) return design;
    }
    return null;
  }

  /// Smaller letters than this, about 1.4 mm high, are hard to read.
  static const double leastLetters = 16;

  /// Left and right of the words. The copy has the end of the label on its
  /// other side, so both are the same.
  static const double _end = 4;
  static const double _gap = 6;

  final String text;
  final String? motif;
  final CableFold fold;
  final LabelMedia media;

  /// Reads from right to left: the picture comes first on the right.
  final bool mirrored;

  /// Font size in dots; null for as large as fits.
  final double? size;

  static const _style = InkTextStyle(fontId: 'oswald', size: 88, bold: true);

  LabelDocument draw(String id) {
    final motif = this.motif;
    final wrap = fold.styleOn(media) == CableStyle.wrap;
    final panel = fold.panelDots(media).toDouble();
    // On a wrapped label the words run along the cable, so everything is
    // laid out lying and then stood up.
    final width = wrap ? media.dotsY - 2 * _end : panel - 2 * _end;
    final height = wrap ? panel - 8 : media.dotsY - 12.0;
    final wide = width > height * 1.3;
    final picture = motif == null
        ? 0.0
        : wide
        ? _upTo(math.min(height, 72), width * 0.34)
        : _upTo(width, height * 0.38);
    final beside = motif == null ? 0.0 : picture + _gap;

    ElementBox place(double x, double y, double w, double h) {
      if (mirrored) x = width - x - w;
      w = w < 1 ? 1 : w;
      h = h < 1 ? 1 : h;
      if (!wrap) return ElementBox(_end + x, 6 + y, w, h);
      // From the bottom of the label to its top.
      final centerX = 4 + y + h / 2;
      final centerY = media.dotsY - _end - x - w / 2;
      return ElementBox(centerX - w / 2, centerY - h / 2, w, h, turns: 270);
    }

    return LabelDocument(
      id: id,
      media: media,
      cable: fold,
      elements: [
        if (motif != null)
          MotifElement(
            id: 'motif',
            motifId: motif,
            box: wide
                ? place(
                    0,
                    ((height - picture) / 2).floorToDouble(),
                    picture,
                    picture,
                  )
                : place(
                    ((width - picture) / 2).floorToDouble(),
                    0,
                    picture,
                    picture,
                  ),
          ),
        TextElement(
          id: 'text',
          text: text,
          box: wide
              ? place(beside, 0, width - beside, height)
              : place(0, beside, width, height - beside),
          style: (size == null ? _style : _style.fixedAt(size!)).copyWith(
            align: wide && motif != null ? InkAlign.start : InkAlign.center,
          ),
        ),
      ],
    );
  }

  /// [size] in whole dots, but not more than [most]. That is below 0 when a
  /// thick cable leaves nothing of the label.
  static double _upTo(double most, double size) =>
      math.max(0.0, math.min(size, most)).floorToDouble();

  CableDesign copyWith({
    String? text,
    String? Function()? motif,
    CableFold? fold,
    LabelMedia? media,
    double? Function()? size,
  }) => CableDesign(
    text: text ?? this.text,
    motif: motif == null ? this.motif : motif(),
    fold: fold ?? this.fold,
    media: media ?? this.media,
    mirrored: mirrored,
    size: size == null ? this.size : size(),
  );
}
