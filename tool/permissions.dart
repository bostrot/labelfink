import 'dart:io';

/// Fails when a release would ask for more than PRIVACY.md lists. Packages can
/// add permissions without anybody noticing.
///
///     (cd android && ./gradlew :app:processReleaseMainManifest)
///     dart run tool/permissions.dart
const _allowed = {
  'android.permission.BLUETOOTH',
  'android.permission.BLUETOOTH_ADMIN',
  'android.permission.BLUETOOTH_CONNECT',
  'android.permission.BLUETOOTH_SCAN',
  // A print job that goes on out of sight; see PrintJobService.kt.
  'android.permission.FOREGROUND_SERVICE',
  'android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE',
  'android.permission.POST_NOTIFICATIONS',
  'android.permission.WAKE_LOCK',
  // Made up by androidx for the app itself; Android never shows it.
  'com.bostrot.labelfink.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
};

void main(List<String> arguments) {
  final file = File(
    arguments.isNotEmpty
        ? arguments.first
        : 'build/app/intermediates/merged_manifest/release/'
              'processReleaseMainManifest/AndroidManifest.xml',
  );
  final found = RegExp(r'<uses-permission[^>]*?android:name="([^"]+)"')
      .allMatches(file.readAsStringSync())
      .map((match) => match[1]!)
      .toSet();
  stdout.writeln(found.join('\n'));
  final extra = found.difference(_allowed);
  if (found.isEmpty || extra.isNotEmpty) {
    stderr.writeln('Not allowed: ${extra.join(', ')}');
    exitCode = 1;
  }
}
