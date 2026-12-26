import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether another app opened a file with this one that nobody read yet. The
/// app widget sets it and leads to the saved labels, which read the file.
class FileArrived extends Notifier<bool> {
  @override
  bool build() => false;

  void arrived() => state = true;

  void taken() => state = false;
}

final fileArrivedProvider = NotifierProvider<FileArrived, bool>(
  FileArrived.new,
);
