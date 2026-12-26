import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/catalog/font_catalog.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';

import '../../support/harness.dart';
import 'counting_bundle.dart';

/// Letters each language needs beyond a to z.
const _letters = {
  'Latn':
      'ÄÖÜäöüßẞ ÁÉÍÓÚÑáéíóúñ¿¡ ÀÂÆÇÈÊËÎÏÔŒÙÛŸàâæçèêëîïôœùûÿ '
      'ÃÕãõ «»„“”‚‘’–—…€°×ºª 0123456789 !?&%@#+-*/=()[]',
  'Arab': 'ابتثجحخدذرزسشصضطظعغفقكلمنهويءآأؤإئةى ،؛؟ ٠١٢٣٤٥٦٧٨٩ ًٌٍَُِّْ',
  'Deva':
      'अआइईउऊऋएऐऑओऔ कखगघङचछजझञटठडढणतथदधनपफबभमयरलवशषसह '
      'ािीुूृॅेैॉोौ्ंःँ़ ।०१२३४५६७८९',
  'Hans': '海盐厨房冰箱调料电线工具儿童药品花园季节，。、！？：（）',
};

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  test('30 to 50 fonts, in every group, at most 6 MB', () {
    expect(harness.fonts.all.length, inInclusiveRange(30, 50));
    for (final group in FontGroup.values) {
      expect(harness.fonts.inGroup(group), hasLength(greaterThan(2)));
    }
    var size = 0;
    for (final font in harness.fonts.everything) {
      for (final file in font.files) {
        size += File('assets/fonts/files/$file').lengthSync();
      }
    }
    expect(size, lessThanOrEqualTo(6000000));
  });

  test('every font has the letters it promises', () {
    // Capital ẞ is young; most fonts do not have it yet.
    for (final font in harness.fonts.everything) {
      expect(font.scripts, isNotEmpty);
      for (final script in font.scripts) {
        final letters = (_letters[script] ?? '').replaceAll(
          RegExp('[ẞ„‚]'),
          '',
        );
        final missing = String.fromCharCodes(
          letters.runes.where((rune) => !font.has(rune)),
        );
        expect(missing, isEmpty, reason: '${font.id} $script');
      }
    }
  });

  test('several fonts for Arabic, Hindi and Chinese', () {
    int count(String script) => harness.fonts.everything
        .where((font) => font.scripts.contains(script))
        .length;
    expect(count('Arab'), greaterThanOrEqualTo(5));
    expect(count('Deva'), greaterThanOrEqualTo(4));
    expect(count('Hans'), greaterThanOrEqualTo(2));
  });

  test('knows what it can write', () {
    final fonts = harness.fonts;
    expect(fonts['rubik']!.canWrite('Käse\n250 g'), isTrue);
    expect(fonts['oswald']!.canWrite('Łódź, Čaj'), isTrue);
    expect(fonts['rubik']!.canWrite('ملح'), isFalse);
    expect(fonts['cairo']!.canWrite('ملح ٢٥٠ g'), isTrue);
    expect(fonts['kalam']!.canWrite('समुद्री नमक'), isTrue);
    expect(fonts['zcool-kuaile']!.canWrite('海盐 500 g'), isTrue);
    expect(fonts['zcool-kuaile']!.canWrite('Käse'), isFalse);
    expect(fonts['rubik']!.hasBold, isTrue);
    expect(fonts['pacifico']!.hasBold, isFalse);
  });

  test('a font without a list of letters asks the fallback', () {
    final font = LabelFont.fromJson(
      jsonDecode('{"id":"a","name":"A","group":"new","files":[]}')
          as Map<String, Object?>,
    );
    expect(font.group, FontGroup.clean);
    expect(font.has(0x41), isFalse);
  });

  group('loads', () {
    Future<Set<String>> filesFor(String id, String text) async {
      final bundle = CountingBundle();
      final catalog = await FontCatalog.load(bundle);
      expect(bundle.fontFiles, isEmpty, reason: 'nothing before it is used');
      await catalog.ensureLoaded(id, text: text);
      await catalog.ensureLoaded(id, text: text);
      expect(
        bundle.fontFiles.toSet().length,
        bundle.fontFiles.length,
        reason: 'each file once',
      );
      return bundle.fontFiles.toSet();
    }

    test('only the font in use', () async {
      expect(await filesFor('pacifico', 'Käse\n250 g'), {'pacifico.ttf'});
      expect(await filesFor('cairo', 'ملح ٢٥٠'), {
        'cairo-500.ttf',
        'cairo-800.ttf',
      });
    });

    test('and a fallback for letters it does not have', () async {
      expect(
        await filesFor('pacifico', 'ملح'),
        containsAll(['pacifico.ttf', 'noto-arabic-600.ttf']),
      );
      expect(
        await filesFor('kalam', 'Łódź'),
        containsAll(['kalam-400.ttf', 'noto-sans-600.ttf']),
      );
      expect(await filesFor('bangers', 'Ωμέγα Чай'), {
        'bangers.ttf',
        'noto-sans-600.ttf',
      });
      expect(await filesFor('zcool-kuaile', '海'), {
        'zcool-kuaile.ttf',
        'noto-sc-600.ttf',
      });
    });

    test('the standard font for an id nobody knows', () async {
      expect(await filesFor('gone', 'Salt'), contains('rubik-500.ttf'));
    });
  });

  testWidgets('missing letters come out in the fallback font', (tester) async {
    await tester.runAsync(() async {
      Future<Uint8List> dots(String font, String text) async {
        final label = LabelDocument.text(
          'a',
          text,
          style: InkTextStyle(fontId: font, size: 40, autoFit: false),
        );
        return (await harness.renderer().render(label)).dots;
      }

      for (final text in ['ملح', 'नमक', '海盐', 'Чай']) {
        final plain = await dots('bangers', text);
        expect(plain.where((dot) => dot == 1).length, greaterThan(150));
        expect(await dots('oswald', text), plain, reason: text);
      }
      expect(await dots('lalezar', 'ملح'), isNot(await dots('bangers', 'ملح')));
      expect(await dots('kalam', 'नमक'), isNot(await dots('bangers', 'नमक')));
      expect(
        await dots('zcool-kuaile', '海盐'),
        isNot(await dots('bangers', '海盐')),
      );
    });
  });
}
