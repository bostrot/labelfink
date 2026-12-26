import 'dart:convert';
import 'dart:typed_data';

import '../catalog/motif_shelf.dart';
import '../model/label_document.dart';
import '../model/label_element.dart';
import 'exact_label_store.dart';
import 'label_check.dart';
import 'label_store.dart';

/// Labels with their pictures as one file, to share or to keep.
///
/// Text, one JSON object per line, so a damaged line costs only what is in
/// it and a long file never has to be in memory as a whole:
///
///     {"labelfink":1,"labels":2}
///     {"image":"<id>","data":"<base64>"}      before the labels that use it
///     {"label":{...}}                         as in LabelDocument.toJson
///     {"motifs":{"recent":[],"favorites":[]}} only in a backup
abstract final class LabelFile {
  static const version = 1;
  static const extension = 'labelfink';

  /// With [forOthers], when it was used and whether it is a favourite stay
  /// here.
  static Stream<List<int>> write(
    LabelStore store,
    List<LabelDocument> labels, {
    bool forOthers = false,
    MotifShelf? motifs,
  }) async* {
    List<int> line(Map<String, Object?> json) =>
        utf8.encode('${jsonEncode(json)}\n');
    yield line({'labelfink': version, 'labels': labels.length});
    if (motifs != null) {
      yield line({
        'motifs': {'recent': motifs.recent, 'favorites': motifs.favorites},
      });
    }
    final done = <String>{};
    for (final label in labels) {
      for (final element in label.elements) {
        if (element is! ImageElement || !done.add(element.imageId)) continue;
        final bytes = await store.readImage(element.imageId);
        if (bytes == null) continue;
        yield line({'image': element.imageId, 'data': base64Encode(bytes)});
      }
      final json = label.toJson();
      if (forOthers) {
        json
          ..remove('updatedAt')
          ..remove('printedAt')
          ..remove('pinned');
      }
      yield line({'label': json});
    }
  }

  /// Adds the labels of a file to [store]. Nothing that is there already is
  /// changed: a label that differs from the one with the same id comes in
  /// beside it. Throws a [FormatException] when it is another kind of file.
  static Future<LabelFileResult> read(
    LabelStore store,
    Stream<List<int>> file, {
    required String Function() newId,
  }) async {
    final lines = _notSomethingElse(file)
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
    final now = DateTime.now();
    final images = <String, String>{};
    final found = <LabelDocument>[];
    MotifShelf? motifs;
    int? expected;
    var incomplete = 0;
    await for (final line in lines) {
      if (line.trim().isEmpty) continue;
      if (expected == null) {
        expected = _labelsPromised(line);
        continue;
      }
      try {
        final json = jsonDecode(line) as Map;
        if (json['image'] case final String id) {
          final bytes = base64Decode(json['data'] as String);
          images[id] = await store.putImage(Uint8List.fromList(bytes));
        } else if (json['motifs'] case final Map<String, Object?> shelf) {
          List<String> ids(String key) => [
            ...(shelf[key] as List? ?? const []).whereType<String>(),
          ];
          motifs = MotifShelf(
            recent: ids('recent'),
            favorites: ids('favorites'),
          );
        } else if (json['label'] case final Map<String, Object?> label) {
          final complete = _useImages(label, images);
          final read = readLabel(label);
          if (!complete) incomplete++;
          found.add(
            read.updatedAt == null ? read.copyWith(updatedAt: now) : read,
          );
        }
      } on FormatException {
        // Counted below: it is missing from what the first line promised.
      } on TypeError {
        // The same.
      }
    }
    if (expected == null) throw const FormatException('Empty file');
    final added = _new(store.labels.value, found, newId);
    if (added.isNotEmpty) await store.putBack(added);
    final lost = expected - found.length;
    return LabelFileResult(
      added: added,
      known: found.length - added.length,
      damaged: incomplete + (lost > 0 ? lost : 0),
      motifs: motifs,
    );
  }

  /// Any file can arrive here. A film without a line end must not fill the
  /// memory before somebody looks at it.
  static Stream<List<int>> _notSomethingElse(Stream<List<int>> file) async* {
    var known = false;
    await for (final chunk in file) {
      if (!known) {
        // Spaces, line ends and the byte order mark some editors add.
        final first = chunk.where((byte) => byte > 0x20 && byte < 0x80);
        if (first.isNotEmpty) {
          if (first.first != 0x7b) throw const FormatException('Not text');
          known = true;
        }
      }
      yield chunk;
    }
  }

  static int _labelsPromised(String line) {
    final Object? json;
    try {
      json = jsonDecode(line);
    } on FormatException {
      throw const FormatException('Not a label file');
    }
    if (json is! Map || json['labelfink'] is! int) {
      throw const FormatException('Not a label file');
    }
    final labels = json['labels'];
    return labels is int ? labels : 0;
  }

  /// Another store may give a picture another id. False when one is missing.
  static bool _useImages(Map<String, Object?> label, Map<String, String> ids) {
    var complete = true;
    for (final element in label['elements'] as List? ?? const []) {
      if (element is! Map || element['type'] != 'image') continue;
      final id = ids[element['image']];
      if (id == null) {
        complete = false;
      } else {
        element['image'] = id;
      }
    }
    return complete;
  }

  static List<LabelDocument> _new(
    List<LabelDocument> here,
    List<LabelDocument> found,
    String Function() newId,
  ) {
    final ids = {for (final label in here) label.id};
    late final contents = {for (final label in here) labelContent(label)};
    final added = <LabelDocument>[];
    for (final label in found) {
      if (!ids.contains(label.id) && _goodId.hasMatch(label.id)) {
        ids.add(label.id);
        added.add(label);
      } else if (contents.add(labelContent(label))) {
        final id = newId();
        ids.add(id);
        added.add(label.copyWith(id: id));
      }
    }
    return added;
  }

  static final _goodId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
}

class LabelFileResult {
  const LabelFileResult({
    required this.added,
    required this.known,
    required this.damaged,
    this.motifs,
  });

  final List<LabelDocument> added;

  /// Were here already.
  final int known;

  /// Labels that are missing, or that lack a picture.
  final int damaged;

  /// Recent and favorite motifs, when the file is a backup.
  final MotifShelf? motifs;
}
