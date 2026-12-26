import 'package:flutter/foundation.dart';

import '../model/label_document.dart';

/// Keeps labels and the pictures on them on this phone.
abstract interface class LabelStore {
  /// All labels, last changed first. Notifies after every change.
  ValueListenable<List<LabelDocument>> get labels;

  /// Reads everything; call once at start.
  Future<void> open();

  /// Adds or replaces by id and sets [LabelDocument.updatedAt].
  Future<LabelDocument> save(LabelDocument label);

  Future<void> delete(String id);

  /// Stores a picture and returns its id; the same bytes give the same id.
  Future<String> putImage(Uint8List bytes);

  Future<Uint8List?> readImage(String imageId);
}

/// For tests and for pictures of the screens.
class MemoryLabelStore implements LabelStore {
  MemoryLabelStore([List<LabelDocument> labels = const []])
    : _labels = ValueNotifier(labels);

  final ValueNotifier<List<LabelDocument>> _labels;
  final Map<String, Uint8List> _images = {};

  @override
  ValueListenable<List<LabelDocument>> get labels => _labels;

  @override
  Future<void> open() async {}

  @override
  Future<LabelDocument> save(LabelDocument label) async {
    final saved = label.copyWith(updatedAt: DateTime.now());
    _labels.value = [
      saved,
      for (final other in _labels.value)
        if (other.id != label.id) other,
    ];
    return saved;
  }

  @override
  Future<void> delete(String id) async => _labels.value = [
    for (final label in _labels.value)
      if (label.id != id) label,
  ];

  @override
  Future<String> putImage(Uint8List bytes) async {
    final id = 'image-${_images.length}';
    _images[id] = bytes;
    return id;
  }

  @override
  Future<Uint8List?> readImage(String imageId) async => _images[imageId];
}
