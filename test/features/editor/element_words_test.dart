import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/features/editor/element_words.dart';
import 'package:labelfink/l10n/l10n.dart';

void main() {
  final l10n = lookupAppL10n(const Locale('en'));

  test('no Wi-Fi password is said aloud', () {
    for (final data in [
      'WIFI:T:WPA;S:Home;P:secret-word;;',
      'WIFI:T:WEP;S:Home;P:secret-word;;',
      'WIFI:P:secret-word;S:Home',
      ' wifi:P:secret-word',
    ]) {
      expect(codeWords(l10n, data), 'Wi-Fi', reason: data);
    }
  });

  test('other codes are said by kind or as they are', () {
    expect(
      codeWords(l10n, 'BEGIN:VCARD\nVERSION:3.0\nN:Kim\nFN:Kim\nEND:VCARD'),
      'Contact',
    );
    expect(codeWords(l10n, 'https://example.org'), 'https://example.org');
    expect(codeWords(l10n, '12345'), '12345');
  });
}
