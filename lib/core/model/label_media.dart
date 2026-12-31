import 'package:flutter/foundation.dart';

/// How the roll is cut.
enum MediaKind { gapped, continuous, blackMark, cable }

/// Colour of the label material, as far as the roll tells.
enum MediaColor { white, transparent, pink, blue, yellow, unknown }

/// The size and kind of one label on the roll.
///
/// The app always thinks in reading direction: [lengthMm] runs left to right
/// (along the feed), [widthMm] top to bottom (across the print head).
@immutable
class LabelMedia {
  const LabelMedia({
    required this.widthMm,
    required this.lengthMm,
    this.gapMm = 5,
    this.kind = MediaKind.gapped,
    this.color = MediaColor.white,
    this.tailMm = 0,
  });

  /// The roll in the box.
  static const standard = LabelMedia(widthMm: 14, lengthMm: 40);

  static const presets = <LabelMedia>[
    LabelMedia(widthMm: 12, lengthMm: 40),
    LabelMedia(widthMm: 14, lengthMm: 30),
    standard,
    LabelMedia(widthMm: 14, lengthMm: 50),
    LabelMedia(widthMm: 14, lengthMm: 75),
    LabelMedia(widthMm: 15, lengthMm: 30),
    LabelMedia(widthMm: 15, lengthMm: 40),
    LabelMedia(widthMm: 12, lengthMm: 40, gapMm: 0, kind: MediaKind.continuous),
    LabelMedia(widthMm: 14, lengthMm: 75, kind: MediaKind.cable, tailMm: 47),
  ];

  static const double dotsPerMm = 203 / 25.4;

  /// The print head is 12 mm wide, whatever the label is.
  static const int headDots = 96;
  static const double headMm = 12;

  final double widthMm;
  final double lengthMm;
  final double gapMm;
  final MediaKind kind;
  final MediaColor color;

  /// Length of the tail of a cable label. It comes on top of [lengthMm],
  /// nothing is printed on it.
  final double tailMm;

  /// Printable size in dots, in reading direction.
  int get dotsX => (lengthMm * dotsPerMm).round();
  int get dotsY => headDots;

  /// Room left free at the left and right end, for looks only: the printer
  /// reaches further.
  int get safeInset => kind == MediaKind.continuous ? 0 : 8;

  LabelMedia copyWith({
    double? widthMm,
    double? lengthMm,
    double? gapMm,
    MediaKind? kind,
    MediaColor? color,
    double? tailMm,
  }) => LabelMedia(
    widthMm: widthMm ?? this.widthMm,
    lengthMm: lengthMm ?? this.lengthMm,
    gapMm: gapMm ?? this.gapMm,
    kind: kind ?? this.kind,
    color: color ?? this.color,
    tailMm: tailMm ?? this.tailMm,
  );

  /// Same paper size, whatever its colour.
  bool fits(LabelMedia other) =>
      widthMm == other.widthMm &&
      lengthMm == other.lengthMm &&
      kind == other.kind;

  Map<String, Object?> toJson() => {
    'width': widthMm,
    'length': lengthMm,
    'gap': gapMm,
    'kind': kind.name,
    'color': color.name,
    if (tailMm > 0) 'tail': tailMm,
  };

  factory LabelMedia.fromJson(Map<String, Object?> json) => LabelMedia(
    widthMm: (json['width']! as num).toDouble(),
    lengthMm: (json['length']! as num).toDouble(),
    gapMm: (json['gap'] as num?)?.toDouble() ?? 5,
    kind: MediaKind.values.asNameMap()[json['kind']] ?? MediaKind.gapped,
    color: MediaColor.values.asNameMap()[json['color']] ?? MediaColor.unknown,
    tailMm: (json['tail'] as num?)?.toDouble() ?? 0,
  );

  @override
  bool operator ==(Object other) =>
      other is LabelMedia &&
      fits(other) &&
      gapMm == other.gapMm &&
      color == other.color &&
      tailMm == other.tailMm;

  @override
  int get hashCode =>
      Object.hash(widthMm, lengthMm, gapMm, kind, color, tailMm);
}
