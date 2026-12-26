import 'dart:io';

/// Reads facts about the phone with Android's own `getprop`, so no package
/// is needed for four lines. Empty anywhere else.
Future<String> phoneProperty(String name) async {
  if (!Platform.isAndroid) return '';
  try {
    final result = await Process.run('getprop', [name]);
    return (result.stdout as String).trim();
  } on Object {
    return '';
  }
}

/// 31 is Android 12. Null when it cannot be read.
Future<int?> androidLevel() async =>
    int.tryParse(await phoneProperty('ro.build.version.sdk'));
