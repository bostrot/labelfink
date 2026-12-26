import 'package:flutter/foundation.dart';

import 'label_element.dart';
import 'label_media.dart';

/// One label: the paper it is made for and what is on it, back to front.
@immutable
class LabelDocument {
  const LabelDocument({
    required this.id,
    this.name = '',
    this.media = LabelMedia.standard,
    this.elements = const [],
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

  LabelDocument copyWith({
    String? id,
    String? name,
    LabelMedia? media,
    List<LabelElement>? elements,
    DateTime? updatedAt,
    DateTime? printedAt,
    bool? pinned,
  }) => LabelDocument(
    id: id ?? this.id,
    name: name ?? this.name,
    media: media ?? this.media,
    elements: elements ?? this.elements,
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
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    printedAt: DateTime.tryParse(json['printedAt'] as String? ?? ''),
    pinned: json['pinned'] as bool? ?? false,
  );
}
