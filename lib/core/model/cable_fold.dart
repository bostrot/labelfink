import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../render/mono_bitmap.dart';
import 'label_media.dart';

/// How a label sits on a cable. Saved by name: only add at the end.
enum CableStyle {
  /// Folded round the cable, both ends stuck together.
  flag,

  /// All the way round, the same words again and again.
  wrap,
}

/// Makes a label one for a cable: what is on it is drawn once, in the first
/// [panelDots], and the printer gets it several times.
@immutable
class CableFold {
  const CableFold({
    this.style = CableStyle.flag,
    this.thicknessMm = 6,
    this.turnBack = false,
    this.otherEnd,
  });

  /// Usual thicknesses. A power cord with three wires has 6.5 to 8 mm.
  static const double thinMm = 4;
  static const double networkMm = 6;
  static const double powerMm = 7;

  static const double thinnestMm = 1;
  static const double thickestMm = 30;

  /// Left over at the cable on top of its circumference, so that the words
  /// do not bend round it.
  static const double spareMm = 2;

  /// Less than this is no room for words.
  static const int leastDots = 40;

  final CableStyle style;
  final double thicknessMm;

  /// The second half of a flag stands on its head.
  final bool turnBack;

  /// Words for the label at the other end of the cable. Null for one label,
  /// empty for the same words at both ends.
  final String? otherEnd;

  double get aroundMm => thicknessMm * math.pi;

  /// A label with a tail has the tail round the cable, so it can only be a
  /// flag.
  CableStyle styleOn(LabelMedia media) =>
      media.tailMm > 0 ? CableStyle.flag : style;

  /// The middle of a flag that nothing is printed on.
  double emptyMm(LabelMedia media) => switch (styleOn(media)) {
    CableStyle.wrap => 0,
    CableStyle.flag => spareMm + (media.tailMm > 0 ? 0 : aroundMm),
  };

  /// How often the words are on the label.
  int times(LabelMedia media) {
    if (styleOn(media) == CableStyle.flag) return 2;
    // Three times round the cable: one of them always faces the reader.
    final step = math.max(
      aroundMm / 3 * LabelMedia.dotsPerMm,
      leastDots.toDouble(),
    );
    return math.max(1, (media.dotsX / step).floor());
  }

  /// Width of the part to draw on, from the start of the label.
  int panelDots(LabelMedia media) => switch (styleOn(media)) {
    CableStyle.wrap => media.dotsX ~/ times(media),
    CableStyle.flag => math.max(
      0,
      (media.dotsX - (emptyMm(media) * LabelMedia.dotsPerMm).ceil()) ~/ 2,
    ),
  };

  bool hasRoom(LabelMedia media) => panelDots(media) >= leastDots;

  /// Whether the label is long enough to meet itself behind the cable.
  bool reachesRound(LabelMedia media) =>
      styleOn(media) == CableStyle.flag || media.lengthMm >= aroundMm;

  /// The whole label from what was drawn in the first panel. Dot by dot, so
  /// that every copy is exactly the same.
  MonoBitmap arrange(MonoBitmap drawn, LabelMedia media) {
    final out = MonoBitmap(drawn.width, drawn.height);
    final panel = panelDots(media);
    final flag = styleOn(media) == CableStyle.flag;
    for (var y = 0; y < drawn.height; y++) {
      for (var x = 0; x < panel; x++) {
        if (!drawn.isInk(x, y)) continue;
        out.set(x, y);
        if (!flag) {
          for (var i = 1; i < times(media); i++) {
            out.set(x + i * panel, y);
          }
        } else if (turnBack) {
          out.set(drawn.width - 1 - x, drawn.height - 1 - y);
        } else {
          out.set(drawn.width - panel + x, y);
        }
      }
    }
    return out;
  }

  CableFold copyWith({
    CableStyle? style,
    double? thicknessMm,
    bool? turnBack,
    String? Function()? otherEnd,
  }) => CableFold(
    style: style ?? this.style,
    thicknessMm: thicknessMm ?? this.thicknessMm,
    turnBack: turnBack ?? this.turnBack,
    otherEnd: otherEnd == null ? this.otherEnd : otherEnd(),
  );

  Map<String, Object?> toJson() => {
    'style': style.name,
    'thickness': thicknessMm,
    if (turnBack) 'turnBack': true,
    'otherEnd': ?otherEnd,
  };

  factory CableFold.fromJson(Map<String, Object?> json) => CableFold(
    style: CableStyle.values.asNameMap()[json['style']] ?? CableStyle.flag,
    thicknessMm: ((json['thickness'] as num?)?.toDouble() ?? networkMm).clamp(
      thinnestMm,
      thickestMm,
    ),
    turnBack: json['turnBack'] as bool? ?? false,
    otherEnd: json['otherEnd'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is CableFold &&
      style == other.style &&
      thicknessMm == other.thicknessMm &&
      turnBack == other.turnBack &&
      otherEnd == other.otherEnd;

  @override
  int get hashCode => Object.hash(style, thicknessMm, turnBack, otherEnd);
}
