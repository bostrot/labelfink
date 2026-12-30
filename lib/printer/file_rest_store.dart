import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/model/label_media.dart';
import '../core/render/mono_bitmap.dart';
import '../core/storage/label_check.dart';
import 'printer_service.dart';

/// Two files per job in `jobs/`: what it prints, written once, and how far it
/// is, written anew before every label.
///
/// Writes while the caller waits. Both are small, and the note has to be on
/// the disk before the label is on its way.
class FileRestStore implements RestStore {
  FileRestStore(Directory root)
    : _folder = Directory(p.join(root.path, 'jobs'));

  final Directory _folder;

  /// The names of the files, by [PrintJob.origin].
  final Map<PrintJob, String> _names = Map.identity();

  @override
  late final List<PrintOutcome> rests = _read();

  List<PrintOutcome> _read() {
    final names = <String>{};
    final found = <(int, PrintOutcome)>[];
    try {
      if (!_folder.existsSync()) return const [];
      for (final file in _folder.listSync().whereType<File>()) {
        // Half written, or none of ours: no kind that [_readOne] looks for.
        if (!const {'.json', '.at'}.contains(p.extension(file.path))) {
          _remove(file);
        } else {
          names.add(p.basenameWithoutExtension(file.path));
        }
      }
    } on FileSystemException catch (error) {
      debugPrint('Rests are not there: $error');
    }
    for (final name in names) {
      try {
        found.add(_readOne(name));
      } on Object catch (error) {
        // Not the error itself: it quotes the file, and so the label.
        debugPrint('A rest cannot be read: ${error.runtimeType}');
        _delete(name);
      }
    }
    found.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, rest) in found) rest];
  }

  (int, PrintOutcome) _readOne(String name) {
    Map<String, Object?> read(String kind) =>
        (jsonDecode(_file(name, kind).readAsStringSync()) as Map).cast();
    final what = read('json');
    final at = read('at');
    final width = what['width']! as int;
    final height = what['height']! as int;
    final pages = [
      for (final dots in what['pages']! as List)
        _unpack(base64Decode(dots as String), width, height),
    ];
    final media = LabelMedia.fromJson((what['media']! as Map).cast());
    final label = readLabel(what['label']);
    final copies = what['copies']! as int;
    final density = at['density']! as int;
    final anyRoll = at['anyRoll']! as bool;
    final names = what['names'] as List?;
    final origin = what['series'] == true
        ? PrintJob.series(
            pages,
            media: media,
            density: density,
            anyRoll: anyRoll,
            label: label,
            names: names?.cast(),
          )
        : PrintJob(
            bitmap: pages.single,
            media: media,
            copies: copies,
            density: density,
            anyRoll: anyRoll,
            label: label,
          );
    final start = at['start'] as int?;
    final done = at['done']! as int;
    final maybe = at['maybe']! as int;
    if (done < 0 || maybe < 0 || done + maybe > origin.copies) {
      throw FormatException('$done and $maybe of ${origin.copies}');
    }
    // An unknown reason, as from a newer version, must not make it sure.
    final failure = at['failure'] == null && maybe == 0
        ? null
        : PrintFailure.values.asNameMap()[at['failure']] ?? PrintFailure.closed;
    final outcome = PrintOutcome(
      start == null ? origin : origin.from(start),
      done,
      failure == null
          ? null
          : PrintException(
              failure,
              PrinterStatus.values.asNameMap()[at['status']] ??
                  PrinterStatus.unknown,
              done,
              origin.copies,
              maybe,
            ),
    );
    if (!outcome.hasRest) throw const FormatException('nothing left');
    _names[origin] = name;
    return (at['time']! as int, outcome);
  }

  @override
  void keep(PrintOutcome rest) {
    final job = rest.job;
    // Without its label nobody could find the way back to it.
    if (job.label == null) return;
    try {
      final name = _names[job.origin] ?? _begin(job);
      final now = DateTime.now().microsecondsSinceEpoch;
      _write(_file(name, 'at'), {
        'done': rest.done,
        'maybe': rest.maybe,
        'failure': rest.problem?.failure.name,
        'status': rest.problem?.status.name,
        'start': job.isRest ? job.start : null,
        'density': job.density,
        'anyRoll': job.anyRoll,
        'time': now,
      });
    } on Object catch (error) {
      debugPrint('The rest is not kept: ${error.runtimeType}');
      // The note from before would offer labels that are out by now. The next
      // one begins anew.
      drop(job);
    }
  }

  String _begin(PrintJob job) {
    _folder.createSync(recursive: true);
    final name = '${DateTime.now().microsecondsSinceEpoch}';
    _write(_file(name, 'json'), {
      'label': job.label!.toJson(),
      'media': job.media.toJson(),
      'copies': job.copies,
      'series': job.pages != null,
      'names': job.names,
      'width': job.bitmap.width,
      'height': job.bitmap.height,
      'pages': [
        for (final page in job.pages ?? [job.bitmap])
          base64Encode(page.packForHead()),
      ],
    });
    return _names[job.origin] = name;
  }

  @override
  void drop(PrintJob job) {
    final name = _names.remove(job.origin);
    if (name != null) _delete(name);
  }

  void _delete(String name) {
    // The pages first: without them the other one means nothing.
    _remove(_file(name, 'json'));
    _remove(_file(name, 'at'));
  }

  static void _remove(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      try {
        // An empty one offers nothing either.
        file.writeAsBytesSync(const []);
      } on FileSystemException catch (error) {
        debugPrint('A rest stays: $error');
      }
    }
  }

  File _file(String name, String kind) =>
      File(p.join(_folder.path, '$name.$kind'));

  /// Writes next to it and renames: closed half way, the old one is intact.
  static void _write(File file, Map<String, Object?> content) {
    final next = File('${file.path}.new');
    try {
      next
        ..writeAsStringSync(jsonEncode(content), flush: true)
        ..renameSync(file.path);
    } on Object {
      // Half a file only takes room.
      _remove(next);
      rethrow;
    }
  }

  /// [MonoBitmap.packForHead] fills whole bytes, so the height comes back
  /// rounded up.
  static MonoBitmap _unpack(Uint8List data, int width, int height) {
    final rowBytes = (height + 7) ~/ 8;
    if (data.length != rowBytes * width) {
      throw const FormatException('not the dots of this label');
    }
    final padded = MonoBitmap.fromHead(data, rowBytes, width);
    final bitmap = MonoBitmap(width, height);
    final extra = padded.height - height;
    bitmap.dots.setRange(0, bitmap.dots.length, padded.dots, extra * width);
    return bitmap;
  }
}
