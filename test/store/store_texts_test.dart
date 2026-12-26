import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The store entries under fastlane/: what the stores refuse, and what we do
/// not want to say. See docs/store.md.
void main() {
  const play = [
    'ar',
    'de-DE',
    'en-US',
    'es-ES',
    'fr-FR',
    'hi-IN',
    'pt-BR',
    'zh-CN',
  ];
  const apple = [
    'ar-SA',
    'de-DE',
    'en-US',
    'es-ES',
    'fr-FR',
    'hi',
    'pt-BR',
    'zh-Hans',
  ];

  // Longest text each store takes.
  const playFields = {
    'title': 30,
    'short_description': 80,
    'full_description': 4000,
    'changelogs/default': 500,
  };
  const appleFields = {
    'name': 30,
    'subtitle': 30,
    'keywords': 100,
    'promotional_text': 170,
    'description': 4000,
    'release_notes': 4000,
    'support_url': 255,
    'marketing_url': 255,
    'privacy_url': 255,
  };

  String read(String path) => File(path).readAsStringSync().trim();

  Set<String> folders(String path) => {
    for (final entry in Directory(path).listSync().whereType<Directory>())
      entry.uri.pathSegments.lastWhere((part) => part.isNotEmpty),
  };

  for (final (store, languages, fields) in [
    ('android', play, playFields),
    ('ios', apple, appleFields),
  ]) {
    final base = 'fastlane/metadata/$store';

    test('$store has all eight languages', () {
      expect(folders(base), languages.toSet());
    });

    for (final language in languages) {
      test('$store $language fits', () {
        fields.forEach((field, most) {
          final text = read('$base/$language/$field.txt');
          expect(text, isNotEmpty, reason: field);
          expect(text.length, lessThanOrEqualTo(most), reason: field);
        });
      });
    }
  }

  test('App Store keywords fit in bytes, which is how Apple counts', () {
    for (final language in apple) {
      final text = read('fastlane/metadata/ios/$language/keywords.txt');
      expect(
        utf8.encode(text).length,
        lessThanOrEqualTo(100),
        reason: language,
      );
    }
  });

  test('the printer is only named as "works with", never as the name', () {
    final vendor = RegExp('nelko|p21|p22', caseSensitive: false);
    for (final language in play) {
      final base = 'fastlane/metadata/android/$language';
      expect(read('$base/title.txt'), isNot(contains(vendor)));
      // Said twice: works with it, and has nothing to do with the maker.
      final text = read('$base/full_description.txt');
      expect('NELKO'.allMatches(text).length, greaterThanOrEqualTo(3));
    }
    for (final language in apple) {
      final base = 'fastlane/metadata/ios/$language';
      for (final field in ['name', 'subtitle', 'keywords']) {
        expect(read('$base/$field.txt'), isNot(contains(vendor)));
      }
    }
  });

  test('Apple hears nothing about other phones', () {
    for (final language in apple) {
      for (final field in ['description', 'promotional_text', 'keywords']) {
        expect(
          read('fastlane/metadata/ios/$language/$field.txt'),
          isNot(contains(RegExp('android|google', caseSensitive: false))),
        );
      }
    }
  });
}
