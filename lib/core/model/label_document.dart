import 'package:flutter/foundation.dart';

import 'cable_fold.dart';
import 'label_element.dart';
import 'label_media.dart';
import 'label_series.dart';

/// One label: the paper it is made for and what is on it, back to front.
@immutable
class LabelDocument {
  const LabelDocument({
    required this.id,
    this.name = '',
    this.media = LabelMedia.standard,
    this.elements = const [],
    this.cable,
    this.series = const LabelSeries(),
    this.updatedAt,
    this.printedAt,
    this.pinned = false,
  });

  /// A label with one text that fills it: the quick path.
  factory LabelDocument.text(
    String id,
    String text, {
    LabelMedia media = LabelMedia.standard,
    InkTextStyle style = const InkTextStyle(size: 88),
  }) => LabelDocument(
    id: id,
    media: media,
    elements: [
      TextElement(
        id: 'text',
        box: ElementBox(
          media.safeInset.toDouble(),
          4,
          (media.dotsX - 2 * media.safeInset).toDouble(),
          (media.dotsY - 8).toDouble(),
        ),
        text: text,
        style: style,
      ),
    ],
  );

  static const formatVersion = 1;

  final String id;
  final String name;
  final LabelMedia media;
  final List<LabelElement> elements;

  /// Set for a label on a cable: the elements then fill only its first part,
  /// and the printer gets them again on the others.
  final CableFold? cable;

  /// More labels with other words, and how large the words are.
  final LabelSeries series;
  final DateTime? updatedAt;
  final DateTime? printedAt;
  final bool pinned;

  bool get isEmpty => elements.isEmpty;

  /// The name, or else the first words on the label.
  String get title {
    if (name.isNotEmpty) return name;
    for (final element in elements) {
      if (element is TextElement && element.text.trim().isNotEmpty) {
        return element.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      }
    }
    return '';
  }

  /// False when the cable is so thick that nothing would come out.
  bool get hasRoom => cable?.hasRoom(media) ?? true;

  /// The text that changes from label to label: the one chosen, or else the
  /// last one, which is what people change first on a template.
  TextElement? get seriesText {
    final texts = elements.whereType<TextElement>();
    if (series.on == null) return texts.lastOrNull;
    return texts.where((element) => element.id == series.on).firstOrNull;
  }

  /// The words that change, on one line.
  String get words =>
      (seriesText?.text.trim() ?? title).replaceAll(RegExp(r'\s+'), ' ');

  /// How many labels one copy gives.
  int get count =>
      (seriesText == null ? 1 : 1 + series.others.length) *
      (cable?.otherEnd == null ? 1 : 2);

  /// Every label that comes out: one for each word, and of a cable label one
  /// for each end.
  List<LabelDocument> get pages {
    final text = seriesText;
    return [
      ...ends,
      if (text != null)
        for (final words in series.others)
          ...copyWith(
            elements: [
              for (final element in elements)
                identical(element, text) ? text.copyWith(text: words) : element,
            ],
          ).ends,
    ];
  }

  /// The label for each end of a cable, or only this one.
  List<LabelDocument> get ends {
    final other = cable?.otherEnd;
    if (other == null) return [this];
    if (other.trim().isEmpty) return [this, this];
    final first = elements
        .whereType<TextElement>()
        .where((element) => element.text.trim().isNotEmpty)
        .firstOrNull;
    return [
      this,
      copyWith(
        elements: [
          for (final element in elements)
            identical(element, first) ? first!.copyWith(text: other) : element,
        ],
      ),
    ];
  }

  LabelDocument copyWith({
    String? id,
    String? name,
    LabelMedia? media,
    List<LabelElement>? elements,
    CableFold? Function()? cable,
    LabelSeries? series,
    DateTime? updatedAt,
    DateTime? printedAt,
    bool? pinned,
  }) => LabelDocument(
    id: id ?? this.id,
    name: name ?? this.name,
    media: media ?? this.media,
    elements: elements ?? this.elements,
    cable: cable == null ? this.cable : cable(),
    series: series ?? this.series,
    updatedAt: updatedAt ?? this.updatedAt,
    printedAt: printedAt ?? this.printedAt,
    pinned: pinned ?? this.pinned,
  );

  Map<String, Object?> toJson() => {
    'format': formatVersion,
    'id': id,
    'name': name,
    'media': media.toJson(),
    'elements': [for (final element in elements) element.toJson()],
    'cable': ?cable?.toJson(),
    if (!series.isPlain) 'series': series.toJson(),
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    if (printedAt != null) 'printedAt': printedAt!.toIso8601String(),
    if (pinned) 'pinned': true,
  };

  factory LabelDocument.fromJson(Map<String, Object?> json) => LabelDocument(
    id: json['id']! as String,
    name: json['name'] as String? ?? '',
    media: LabelMedia.fromJson((json['media']! as Map).cast<String, Object?>()),
    elements: [
      for (final item in json['elements'] as List? ?? const [])
        ?LabelElement.fromJson((item as Map).cast<String, Object?>()),
    ],
    cable: switch (json['cable']) {
      final Map<Object?, Object?> cable => CableFold.fromJson(
        cable.cast<String, Object?>(),
      ),
      _ => null,
    },
    series: switch (json['series']) {
      final Map<Object?, Object?> series => LabelSeries.fromJson(
        series.cast<String, Object?>(),
      ),
      _ => const LabelSeries(),
    },
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    printedAt: DateTime.tryParse(json['printedAt'] as String? ?? ''),
    pinned: json['pinned'] as bool? ?? false,
  );
}
