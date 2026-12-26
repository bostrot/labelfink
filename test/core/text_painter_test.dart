import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/render/painters/text_painter.dart';

import '../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async {
    harness = await Harness.load();
    await initializeDateFormatting();
  });

  Future<MonoBitmap> draw(
    String text, {
    InkTextStyle style = const InkTextStyle(size: InkTextPainter.largestSize),
    ElementBox box = const ElementBox(8, 4, 304, 88),
    String locale = 'en',
  }) => harness
      .renderer(locale: locale)
      .render(
        LabelDocument(
          id: 'x',
          elements: [TextElement(id: 't', box: box, text: text, style: style)],
        ),
      );

  /// Left, top, width and height of the ink.
  (int, int, int, int) ink(MonoBitmap bitmap) {
    final (cropped, left, top) = bitmap.cropToInk();
    return (left, top, cropped.width, cropped.height);
  }

  /// Letters of this height in millimetres.
  InkTextStyle fixed(double mm, {String font = 'rubik', bool bold = false}) =>
      InkTextStyle(
        fontId: font,
        size: (mm * 8 / 0.7).roundToDouble(),
        autoFit: false,
        bold: bold,
      );

  /// Widths of the strokes in one row.
  List<int> strokes(MonoBitmap bitmap, int row) {
    final widths = <int>[];
    var width = 0;
    for (var x = 0; x <= bitmap.width; x++) {
      if (x < bitmap.width && bitmap.isInk(x, row)) {
        width++;
      } else if (width > 0) {
        widths.add(width);
        width = 0;
      }
    }
    return widths;
  }

  group('golden dots', () {
    for (final (script, text) in [
      ('latin', 'Hamburg gÄ 147'),
      ('arabic', 'ملح البحر ١٢'),
      ('hindi', 'हिन्दी नमस्ते'),
      ('chinese', '厨房调味料'),
      ('mixed', 'USB كابل 2 m'),
    ]) {
      for (final mm in [2.5, 3.0, 4.0, 6.0]) {
        test('$script $mm mm', () async {
          final (dots, _, _) = (await draw(text, style: fixed(mm))).cropToInk();
          _expectDots(dots, '${script}_$mm');
        });
      }
    }
  });

  group('stems are equally wide', () {
    for (final font in ['rubik', 'oswald']) {
      for (final bold in [false, true]) {
        for (final mm in [2.5, 2.75, 3.0, 3.25, 3.5, 4.0]) {
          test('$font $mm mm${bold ? ' bold' : ''}', () async {
            final bitmap = await draw(
              'illiHnhmill',
              style: fixed(mm, font: font, bold: bold),
            );
            final (_, top, _, height) = ink(bitmap);
            // Near the foot, where no letter has a curve or a bar.
            final widths = strokes(bitmap, top + height * 7 ~/ 10);
            expect(widths, hasLength(16));
            // Capitals may be one dot stronger.
            final small = [...widths]
              ..removeAt(4)
              ..removeAt(4);
            expect(small.toSet(), hasLength(1), reason: '$widths');
          });
        }
      }
    }
  });

  group('fills its box', () {
    const box = ElementBox(8, 4, 304, 88);
    for (final (name, text, font) in [
      ('tall and deep', 'Ågypt', 'rubik'),
      ('handwriting', 'fjÅy', 'pacifico'),
      ('Arabic', 'لحم', 'rubik'),
      ('Hindi', 'कुर्सी', 'rubik'),
      ('Chinese', '你好', 'rubik'),
    ]) {
      test(name, () async {
        final (left, top, width, height) = ink(
          await draw(
            text,
            style: InkTextStyle(size: InkTextPainter.largestSize, fontId: font),
          ),
        );
        expect(left, greaterThanOrEqualTo(8));
        expect(left + width, lessThanOrEqualTo(312));
        expect(top, greaterThanOrEqualTo(4));
        expect(top + height, lessThanOrEqualTo(92));
        expect(height > box.height * 0.88 || width > box.width * 0.94, isTrue);
        // In the middle of the box.
        expect((top - 4) - (92 - top - height), inInclusiveRange(-1, 1));
        expect((left - 8) - (312 - left - width), inInclusiveRange(-1, 1));
      });
    }

    test('letters that are cut would touch the edge of a small box', () async {
      for (var height = 12.0; height < 60; height += 7) {
        final small = ElementBox(20, 10, 200, height);
        final (left, top, width, tall) = ink(await draw('Ågjy', box: small));
        expect(top, greaterThanOrEqualTo(10));
        expect(top + tall, lessThanOrEqualTo(10 + height));
        expect(left, greaterThanOrEqualTo(20));
        expect(left + width, lessThanOrEqualTo(220));
      }
    });

    test('short letters are not set larger than tall ones', () async {
      final (_, _, _, small) = ink(await draw('aaa'));
      final (_, _, _, tall) = ink(await draw('Hal'));
      expect(small, lessThan(tall * 0.85));
    });
  });

  group('lines', () {
    int linesOf(MonoBitmap bitmap) {
      var lines = 0;
      var inside = false;
      for (var y = 0; y < bitmap.height; y++) {
        final any = strokes(bitmap, y).isNotEmpty;
        if (any && !inside) lines++;
        inside = any;
      }
      return lines;
    }

    test('a long word shrinks before it breaks', () async {
      expect(linesOf(await draw('Donaudampfschifffahrt')), 1);
      expect(linesOf(await draw('Nudeln Weizenvollkornmehl')), 2);
    });

    test('no word is left alone for a little more size', () async {
      expect(linesOf(await draw('USB-C كابل 2 m')), 1);
    });

    test('lines never touch, however close they are set', () async {
      for (final text in ['gypq\nÅÄÖÜ', 'कुर्सी\nहिन्दी', 'مرحبا\nالأبيض']) {
        final bitmap = await draw(
          text,
          style: const InkTextStyle(
            size: InkTextPainter.largestSize,
            lineHeight: 0.5,
          ),
        );
        final (_, top, _, height) = ink(bitmap);
        final gaps = [
          for (var y = top; y < top + height; y++)
            if (strokes(bitmap, y).isEmpty) y,
        ];
        expect(gaps, isNotEmpty, reason: text);
      }
    });

    test('line spacing moves lines apart', () async {
      InkTextStyle style(double height) =>
          fixed(3).copyWith(lineHeight: height);
      final (_, _, _, near) = ink(await draw('HH\nHH', style: style(1)));
      final (_, _, _, far) = ink(await draw('HH\nHH', style: style(1.5)));
      expect(far - near, 17);
    });
  });

  test('letter spacing widens Latin and leaves Arabic whole', () async {
    final style = fixed(3);
    final wide = style.copyWith(letterSpacing: 4);
    final (_, _, plain, _) = ink(await draw('Salt', style: style));
    final (_, _, spaced, _) = ink(await draw('Salt', style: wide));
    expect(spaced - plain, inInclusiveRange(11, 13));
    for (final text in ['مرحبا', 'नमस्ते']) {
      expect(
        (await draw(text, style: wide)).dots,
        (await draw(text, style: style)).dots,
      );
      expect(canSpaceLetters(text), isFalse);
    }
    expect(canSpaceLetters('مرحبا USB'), isTrue);
  });

  test('white on black is the same text, the other way round', () async {
    const box = ElementBox(8, 4, 304, 88);
    final style = fixed(5);
    final plain = await draw('Salt', style: style);
    final white = await draw('Salt', style: style.copyWith(invert: true));
    for (var y = 20; y < 76; y++) {
      for (var x = 40; x < 280; x++) {
        expect(white.isInk(x, y), !plain.isInk(x, y));
      }
    }
    expect(white.isInk(8 + box.width ~/ 2, 5), isTrue);
  });

  test('start and end follow the reading direction', () async {
    Future<int> left(String text, InkAlign align) async =>
        ink(await draw(text, style: fixed(3).copyWith(align: align))).$1;
    expect(await left('Salt', InkAlign.start), 8);
    expect(await left('Salt', InkAlign.end), greaterThan(200));
    expect(await left('ملح', InkAlign.start), greaterThan(200));
    expect(await left('ملح', InkAlign.end), 8);
    // Quotation marks do not decide.
    expect(await left('«ملح»', InkAlign.start), greaterThan(200));
  });

  test('moving or turning a text never changes its dots', () async {
    Future<MonoBitmap> at(ElementBox box) async =>
        (await draw('Salt 12', box: box)).cropToInk().$1;
    final still = await at(const ElementBox(100, 20, 90, 31));
    expect((await at(const ElementBox(103.4, 22.7, 90, 31))).dots, still.dots);
    final upside = await at(const ElementBox(100, 20, 90, 31, turns: 180));
    expect(upside.dots, still.dots.reversed.toList());
    final right = await at(const ElementBox(100, 30, 90, 31, turns: 90));
    expect((right.width, right.height), (still.height, still.width));
    for (var y = 0; y < still.height; y++) {
      for (var x = 0; x < still.width; x++) {
        expect(right.isInk(still.height - 1 - y, x), still.isInk(x, y));
      }
    }
  });

  test('a slanted text is drawn too', () async {
    final slanted = await draw(
      'Salt',
      box: const ElementBox(60, 30, 200, 36, turns: 12),
    );
    expect(slanted.inkCount, greaterThan(300));
  });

  test('nothing to print is nothing, not an error', () async {
    for (final text in ['', '  ', '\n', '\u200f']) {
      expect((await draw(text)).inkCount, 0);
    }
    expect((await draw('A', box: const ElementBox(0, 0, 0, 0))).inkCount, 0);
  });

  group('dates', () {
    final today = DateTime(2026, 12, 25);
    const date = DateElement(id: 'd', box: ElementBox(8, 4, 304, 40));

    test('words come first and the date stays in one piece', () {
      final text = InkDatePainter.format(
        date.copyWith(prefix: 'Best before', pattern: 'yMMMd', offsetDays: 7),
        today,
        'en',
      );
      expect(text, 'Best before Jan\u00a01,\u00a02027');
    });

    test('a fixed day stays', () {
      final fixed = date.copyWith(fixed: () => DateTime(2027, 3, 2));
      expect(InkDatePainter.format(fixed, today, 'de'), '2.3.2027');
    });

    test('Arabic dates are as large as others and at the right', () async {
      Future<(int, int, int, int)> size(String locale) async => ink(
        await harness
            .renderer(locale: locale)
            .render(
              LabelDocument(
                id: 'x',
                elements: [
                  date.copyWith(
                    style: const InkTextStyle(size: 28, align: InkAlign.start),
                  ),
                ],
              ),
              today: today,
            ),
      );
      final english = await size('en');
      final arabic = await size('ar');
      expect(arabic.$4, english.$4);
      expect(arabic.$3, closeTo(english.$3, 3));
      expect(english.$1, 8);
      expect(arabic.$1 + arabic.$3, 312);
    });
  });
}

/// Compares with a drawing of the dots in `goldens/`; new ones come from
/// `flutter test --update-goldens`. macOS draws letters with an engine of its
/// own and differs by a dot here and there, so it has its own drawings; those
/// in `linux/` come from the engine that Android uses too.
void _expectDots(MonoBitmap dots, String name) {
  final system = Platform.isMacOS ? 'macos' : 'linux';
  final file = File('test/core/goldens/$system/$name.txt');
  final rows = [
    for (var y = 0; y < dots.height; y++)
      [for (var x = 0; x < dots.width; x++) dots.isInk(x, y) ? '#' : '.']
          .join(),
  ];
  if (autoUpdateGoldenFiles) {
    file
      ..createSync(recursive: true)
      ..writeAsStringSync('${rows.join('\n')}\n');
    return;
  }
  final golden = file.readAsLinesSync();
  expect(
    (rows.first.length, rows.length),
    (golden.first.length, golden.length),
    reason: 'size of $name',
  );
  var different = 0;
  for (var y = 0; y < rows.length; y++) {
    for (var x = 0; x < rows[y].length; x++) {
      if (rows[y][x] != golden[y][x]) different++;
    }
  }
  expect(different, lessThanOrEqualTo(dots.inkCount * 0.03), reason: name);
}
