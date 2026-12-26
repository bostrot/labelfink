import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// The way out of the app and back in: the phone's own share sheet and file
/// windows. None of them needs a permission.
abstract interface class LabelFiles {
  /// Swapped in tests.
  static LabelFiles instance = const SystemLabelFiles();

  Future<void> share(String name, String mimeType, Stream<List<int>> content);

  /// To a place on this phone. False when the user backs out.
  Future<bool> save(String name, String mimeType, Stream<List<int>> content);

  /// Null when nothing was chosen.
  Future<Stream<List<int>>?> pick();

  /// A file another app opened with this one; null when there is none left.
  Future<Stream<List<int>>?> takeOpened();

  /// [arrived] runs whenever [takeOpened] has something new.
  void listen(void Function() arrived);
}

class SystemLabelFiles implements LabelFiles {
  const SystemLabelFiles();

  /// See LabelFiles.kt and LabelFiles.swift.
  static const _channel = MethodChannel('labelfink/files');

  @override
  Future<void> share(String name, String mimeType, Stream<List<int>> content) =>
      // The share sheet works with a copy of its own.
      _written(
        name,
        content,
        (file) => SharePlus.instance.share(
          ShareParams(files: [XFile(file.path, mimeType: mimeType)]),
        ),
      );

  @override
  Future<bool> save(String name, String mimeType, Stream<List<int>> content) =>
      _written(
        name,
        content,
        (file) async =>
            await _channel.invokeMethod<bool>('save', {
              'path': file.path,
              'name': name,
              'type': mimeType,
            }) ??
            false,
      );

  /// [content] as a file for as long as [use] takes.
  static Future<T> _written<T>(
    String name,
    Stream<List<int>> content,
    Future<T> Function(File file) use,
  ) async {
    final cache = await getTemporaryDirectory();
    final folder = await cache.createTemp('share');
    try {
      final file = File(p.join(folder.path, name));
      await content.pipe(file.openWrite());
      return await use(file);
    } finally {
      await folder.delete(recursive: true);
    }
  }

  @override
  Future<Stream<List<int>>?> takeOpened() async {
    final path = await _channel.invokeMethod<String>('take');
    return path == null ? null : _readOnce(File(path));
  }

  static Stream<List<int>> _readOnce(File file) async* {
    try {
      yield* file.openRead();
    } finally {
      await file.delete();
    }
  }

  @override
  void listen(void Function() arrived) =>
      _channel.setMethodCallHandler((call) async => arrived());

  @override
  Future<Stream<List<int>>?> pick() async {
    // Any file: Android does not know this ending and would grey it out.
    final file = await openFile();
    return file?.openRead().map((chunk) => chunk);
  }
}

/// A file name any phone takes, still readable in every script.
String fileNameFor(String title) {
  final words = title
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final short = String.fromCharCodes(words.runes.take(40));
  return short.isEmpty ? 'label' : short;
}

/// Without an ending, for example `labelfink-2026-01-31`.
String backupName(DateTime day) =>
    'labelfink-${day.toIso8601String().substring(0, 10)}';
