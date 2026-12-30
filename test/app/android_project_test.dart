import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the Android app may do, and that everybody is told.
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();
  final service = File(
    'android/app/src/main/kotlin/com/bostrot/labelfink/PrintJobService.kt',
  ).readAsStringSync();

  final asked = RegExp(r'<uses-permission\s+android:name="([\w.]+)"')
      .allMatches(manifest)
      .map((match) => match[1]!.split('.').last)
      .toSet();

  test('asks only for Bluetooth and what a long job needs', () {
    expect(asked, {
      'BLUETOOTH',
      'BLUETOOTH_ADMIN',
      'BLUETOOTH_CONNECT',
      'BLUETOOTH_SCAN',
      'FOREGROUND_SERVICE',
      'FOREGROUND_SERVICE_CONNECTED_DEVICE',
      'POST_NOTIFICATIONS',
      'WAKE_LOCK',
    });
  });

  test('PRIVACY.md gives a reason for each', () {
    final privacy = File('PRIVACY.md').readAsStringSync();
    final check = File('tool/permissions.dart').readAsStringSync();
    for (final name in asked) {
      expect(privacy, contains('`$name`'));
      expect(check, contains("'android.permission.$name'"));
    }
  });

  test('one service, only for a connected device, only for this app', () {
    final services = RegExp(
      '<service(.*?)/>',
      dotAll: true,
    ).allMatches(manifest).toList();
    expect(services, hasLength(1));
    final own = services.single[1]!;
    expect(own, contains('android:name=".PrintJobService"'));
    expect(own, contains('android:exported="false"'));
    expect(own, contains('android:foregroundServiceType="connectedDevice"'));
  });

  test('the app has one window only', () {
    final window = RegExp(
      r'<activity\s+android:name="\.MainActivity"(.*?)>',
      dotAll: true,
    ).firstMatch(manifest)![1];
    expect(window, contains('android:launchMode="singleTask"'));
  });

  test('a file it may not read does not end the app', () {
    final open = File(
      'android/app/src/main/kotlin/com/bostrot/labelfink/OpenFileActivity.kt',
    ).readAsStringSync();
    expect(
      open,
      matches(
        RegExp(
          r'try \{\s+startActivity\(.*?\} catch \(_: RuntimeException\) \{'
          r'.*?startActivity\(toMain\(UNREADABLE\)\)',
          dotAll: true,
        ),
      ),
    );
  });

  test('a question that was closed counts as not asked', () {
    expect(service, contains('answered(answers.isNotEmpty())'));
  });

  test('nothing starts it but a job in an open app', () {
    expect(manifest, isNot(contains('<receiver')));
    expect(manifest, isNot(contains('BOOT_COMPLETED')));
    expect(service, contains('START_NOT_STICKY'));
    expect(service, isNot(matches(RegExp(r'return (Service\.)?START_STICKY'))));
    expect(service, isNot(contains('.startForegroundService(')));
  });

  test('the notification is quiet', () {
    expect(service, contains('NotificationManager.IMPORTANCE_LOW'));
    expect(
      service,
      isNot(matches(RegExp('IMPORTANCE_(DEFAULT|HIGH)|setSound|setVibrat'))),
    );
  });
}
