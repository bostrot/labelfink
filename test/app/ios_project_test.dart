import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Packages and templates can add things to an iPhone app that nobody asked
/// for. This says what may be there.
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  const reasons = {
    'NSBluetoothAlwaysUsageDescription',
    'NSCameraUsageDescription',
    // "Save Image" in the share sheet; without it iOS ends the app.
    'NSPhotoLibraryAddUsageDescription',
    // Never asked, but the App Store wants it because of image_picker.
    'NSPhotoLibraryUsageDescription',
  };
  const languages = ['en', 'de', 'zh-Hans', 'hi', 'es', 'ar', 'fr', 'pt'];

  test('asks only for Bluetooth, camera and photos', () {
    final asked = RegExp(r'<key>(NS\w+UsageDescription)</key>')
        .allMatches(plist)
        .map((match) => match[1])
        .toSet();
    expect(asked, reasons);
    expect(plist, isNot(contains('UIBackgroundModes')));
    expect(plist, isNot(contains('NSAppTransportSecurity')));
  });

  test('says why in every language', () {
    final texts =
        (jsonDecode(File('ios/Runner/InfoPlist.xcstrings').readAsStringSync())
                as Map)['strings']
            as Map;
    expect(texts.keys.toSet(), reasons);
    for (final MapEntry(:key, :value) in texts.entries) {
      final translations = (value as Map)['localizations'] as Map;
      expect(translations.keys.toSet(), languages.toSet(), reason: '$key');
      final english = ((translations['en'] as Map)['stringUnit'] as Map);
      expect(plist, contains('<string>${english['value']}</string>'));
    }
    for (final language in languages) {
      expect(plist, contains('<string>$language</string>'));
    }
  });

  test('tracks nobody and collects nothing', () {
    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s'), '');
    expect(manifest, contains('<key>NSPrivacyTracking</key><false/>'));
    expect(
      manifest,
      contains('<key>NSPrivacyCollectedDataTypes</key><array/>'),
    );
  });
}
