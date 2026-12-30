import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../model/label_document.dart';
import '../model/label_element.dart';
import 'exact_label_store.dart';
import 'label_check.dart';

/// One JSON file per label in `labels/`, pictures in `images/`.
class FileLabelStore implements ExactLabelStore {
  FileLabelStore(this._root);

  final Directory _root;
  final ValueNotifier<List<LabelDocument>> _labels = ValueNotifier(const []);
  Future<void> _last = Future.value();
  bool _opened = false;

  /// Open at the same time while reading; phones limit open files.
  static const _atOnce = 32;

  Directory get _labelDir => Directory(p.join(_root.path, 'labels'));
  Directory get _imageDir => Directory(p.join(_root.path, 'images'));

  File _file(String id) => File(p.join(_labelDir.path, '${_safe(id)}.json'));

  static String _safe(String id) =>
      id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');

  @override
  ValueListenable<List<LabelDocument>> get labels => _labels;

  @override
  Future<void> open() => _inOrder(() async {
    await _labelDir.create(recursive: true);
    await _imageDir.create(recursive: true);
    await _finishWriting();
    final files = [
      await for (final entry in _labelDir.list())
        if (entry is File && entry.path.endsWith('.json')) entry,
    ];
    final found = <LabelDocument>[];
    for (var i = 0; i < files.length; i += _atOnce) {
      final labels = await files.skip(i).take(_atOnce).map(_read).wait;
      found.addAll(labels.nonNulls);
    }
    // A damaged label may be repaired one day, and needs its pictures then.
    if (found.length == files.length) await _dropUnusedImages(found);
    _labels.value = _sorted(found);
  });

  /// Null for a broken file: it must not hide the others, and it stays on
  /// disk.
  Future<LabelDocument?> _read(File file) async {
    try {
      return readLabel(jsonDecode(await file.readAsString()));
    } on Object catch (error) {
      // Not the error itself: it quotes the text of the label.
      debugPrint('Skipped a label that cannot be read: ${error.runtimeType}');
      return null;
    }
  }

  /// Only when the app starts: later an undo step or a label that is not saved
  /// yet may still need a picture.
  Future<void> _dropUnusedImages(List<LabelDocument> labels) async {
    if (_opened) return;
    _opened = true;
    final used = {
      for (final label in labels)
        for (final element in label.elements)
          if (element is ImageElement) _safe(element.imageId),
    };
    try {
      await for (final entry in _imageDir.list()) {
        if (entry is File && !used.contains(p.basename(entry.path))) {
          await entry.delete();
        }
      }
    } on FileSystemException catch (error) {
      debugPrint('An unused picture stays: $error');
    }
  }

  /// The app was closed between writing a label and putting it in place.
  Future<void> _finishWriting() async {
    final files = [
      await for (final entry in _labelDir.list())
        if (entry is File && entry.path.endsWith('.json.new')) entry,
    ];
    for (final file in files) {
      if (await _read(file) != null) {
        await file.rename(p.withoutExtension(file.path));
      } else {
        await file.delete();
      }
    }
  }

  @override
  Future<LabelDocument> save(LabelDocument label) async {
    final saved = label.copyWith(updatedAt: DateTime.now());
    await putAll([saved]);
    return saved;
  }

  @override
  Future<void> putAll(List<LabelDocument> labels) => _inOrder(() async {
    final written = <String, LabelDocument>{};
    try {
      for (final label in labels) {
        await _write(_file(label.id), utf8.encode(jsonEncode(label.toJson())));
        written[label.id] = label;
      }
    } finally {
      // Also when the phone is full half way: show what is really there.
      _labels.value = _sorted([
        ...written.values,
        for (final other in _labels.value)
          if (!written.containsKey(other.id)) other,
      ]);
    }
  });

  @override
  Future<void> delete(String id) => _inOrder(() async {
    final file = _file(id);
    if (file.existsSync()) await file.delete();
    _labels.value = [
      for (final label in _labels.value)
        if (label.id != id) label,
    ];
  });

  @override
  Future<String> putImage(Uint8List bytes) => _inOrder(() async {
    // FNV-1a, 52 bits: enough to tell a phone's own pictures apart.
    var hash = 0x4bf29ce484222;
    for (final byte in bytes) {
      hash = ((hash ^ byte) * 0x1b3) & 0xfffffffffffff;
    }
    final id = '${hash.toRadixString(16)}-${bytes.length}';
    final file = File(p.join(_imageDir.path, id));
    if (!file.existsSync() || file.lengthSync() != bytes.length) {
      await _write(file, bytes);
    }
    return id;
  });

  @override
  Future<Uint8List?> readImage(String imageId) async {
    final file = File(p.join(_imageDir.path, _safe(imageId)));
    return file.existsSync() ? file.readAsBytes() : null;
  }

  /// Writes next to it and renames: a crash leaves the old file intact.
  static Future<void> _write(File file, List<int> bytes) async {
    final fresh = File('${file.path}.new');
    await fresh.writeAsBytes(bytes, flush: true);
    await fresh.rename(file.path);
  }

  /// One change after the other, so two of them never write the same file.
  Future<T> _inOrder<T>(Future<T> Function() work) {
    final result = _last.then((_) => work());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  static List<LabelDocument> _sorted(List<LabelDocument> labels) {
    final never = DateTime.fromMillisecondsSinceEpoch(0);
    return labels
      ..sort((a, b) => (b.updatedAt ?? never).compareTo(a.updatedAt ?? never));
  }
}
