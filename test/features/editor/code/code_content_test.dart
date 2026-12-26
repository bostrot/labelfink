import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/features/editor/tools/code/code_check.dart';
import 'package:labelfink/features/editor/tools/code/code_content.dart';
import 'package:labelfink/features/templates/starter_templates.dart';
import 'package:labelfink/l10n/l10n.dart';

void main() {
  test('a link gets its https, but only when it has nothing', () {
    expect(const LinkContent(' example.org ').encode(), 'https://example.org');
    expect(const LinkContent('http://a.org').encode(), 'http://a.org');
    expect(const LinkContent('mailto:a@b.org').encode(), 'mailto:a@b.org');
    expect(const LinkContent('localhost:80').encode(), 'https://localhost:80');
    expect(const LinkContent(' ').encode(), '');
  });

  test('Wi-Fi in the form phones know', () {
    expect(
      const WifiContent(name: 'Home', password: 'pass word').encode(),
      'WIFI:T:WPA;S:Home;P:pass word;;',
    );
    expect(
      const WifiContent(name: 'Café', hidden: true).encode(),
      'WIFI:T:nopass;S:Café;H:true;;',
    );
    expect(const WifiContent(password: 'secret').encode(), '');
  });

  test('awkward names and passwords survive', () {
    for (final odd in [
      r'a;b:c,d"e\f',
      r'\',
      ';;',
      'S:x;T:y',
      'ü 海 🧂',
      ' x ',
    ]) {
      final data = WifiContent(name: odd, password: odd, hidden: true).encode();
      final back = CodeContent.read(data) as WifiContent;
      expect((back.name, back.password, back.hidden), (odd, odd, true));
    }
  });

  test('the codes of the templates open in their own forms', () {
    final l10n = lookupAppL10n(const Locale('en'));
    final contents = <CodeContent>[];
    for (final template in labelTemplates(l10n)) {
      final label = template.draw(LabelMedia.standard);
      for (final code in label.elements.whereType<CodeElement>()) {
        expect(checkCode(code, label), isNull, reason: template.id);
        if (code.kind == CodeKind.qr) contents.add(CodeContent.read(code.data));
      }
    }
    expect(contents.whereType<WifiContent>(), isNotEmpty);
    expect(contents.whereType<LinkContent>(), isNotEmpty);
    expect(contents.whereType<TextContent>(), isEmpty);
  });

  test('a contact comes back from its card', () {
    final data = const ContactContent(
      name: 'Ada; Bea, Co',
      phone: '+٤٩ 30 1',
      email: 'a@example.org',
    ).encode();
    final back = CodeContent.read(data) as ContactContent;
    expect(back.name, 'Ada; Bea, Co');
    expect(back.phone, '+49 30 1');
    expect(back.email, 'a@example.org');
    expect(data, contains('\nFN:Ada\\; Bea\\, Co\n'));
    expect(const ContactContent(name: ' ').encode(), '');
  });

  test('foreign forms stay as they are', () {
    for (final data in [
      'WIFI:T:WEP;S:old;P:12345;;',
      'BEGIN:VCARD\nVERSION:4.0\nFN:X\nEND:VCARD',
      'https://example.org/a b ',
      'Salt',
    ]) {
      expect(CodeContent.read(data).encode(), data);
    }
    expect(CodeContent.read('WIFI:T:WEP;S:old;P:12345;;'), isA<TextContent>());
  });
}
