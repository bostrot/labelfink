import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/render/painters/code_painter.dart';

import '../support/harness.dart';
import 'code_reader.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  const square = ElementBox(112, 0, 96, 96);
  const wide = ElementBox(0, 12, 320, 72);

  Future<MonoBitmap> draw(
    CodeKind kind,
    String data, {
    ElementBox? box,
    bool showText = false,
    List<LabelElement> below = const [],
  }) => harness.renderer().render(
    LabelDocument(
      id: 'x',
      elements: [
        ...below,
        CodeElement(
          id: 'c',
          box: box ?? (CodePainter.isFlat(kind) ? wide : square),
          kind: kind,
          data: data,
          showText: showText,
        ),
      ],
    ),
  );

  test('QR codes read back, from one letter to a full contact', () async {
    for (final data in [
      'A',
      '12345',
      'https://example.org',
      'WIFI:S:Home \\; garden;T:WPA;P:correct horse;;',
      'Käse, जीरा, ملح, 海盐 🧂',
      'BEGIN:VCARD\nVERSION:3.0\nN:Ada\nFN:Ada\nTEL:+49 30 000000\n'
          'EMAIL:ada@example.org\nEND:VCARD',
      for (var length = 10; length <= 210; length += 10)
        List.generate(length, (i) => String.fromCharCode(33 + i % 90)).join(),
    ]) {
      expect(readQr(await draw(CodeKind.qr, data)), data);
    }
  });

  test('Code 128 reads back, also when it changes its table', () async {
    for (final data in [
      'A1',
      'Salt 500 g',
      '0123456789',
      '12345',
      'AB123456CD',
      '1234ab5678',
      'x1y22z333',
      '~!"#%&',
      '1',
      'a\tB',
    ]) {
      expect(readCode128(await draw(CodeKind.code128, data)), data);
    }
  });

  test('EAN-13 reads back and gets its check digit', () async {
    for (final (typed, whole) in [
      ('4006381333931', '4006381333931'),
      ('400638133393', '4006381333931'),
      ('978014300723', '9780143007234'),
      ('012345678901', '0123456789012'),
      ('200000000000', '2000000000008'),
    ]) {
      expect(readEan13(await draw(CodeKind.ean13, typed)), whole);
      expect('${CodePainter.eanCheckDigit(typed)}', whole[12]);
    }
    expect(CodePainter.isValid(CodeKind.ean13, '4006381333932'), isFalse);
    expect(CodePainter.isValid(CodeKind.ean13, '40063813339'), isFalse);
  });

  test('codes read back on a filled frame and with text below', () async {
    const ground = FrameElement(
      id: 'g',
      box: ElementBox(0, 0, 320, 96),
      shape: FrameShape.rectangle,
      filled: true,
    );
    final qr = await draw(CodeKind.qr, 'https://example.org', below: [ground]);
    // Only the part around the code: the reader wants white paper.
    final cut = MonoBitmap(96, 96);
    final layout = CodePainter.layoutOf(
      const CodeElement(id: 'c', box: square, data: 'https://example.org'),
    )!;
    for (var y = layout.code.top.toInt(); y < layout.code.bottom; y++) {
      for (var x = layout.code.left.toInt(); x < layout.code.right; x++) {
        cut.set(x, y, ink: qr.isInk(x + 112, y));
      }
    }
    expect(readQr(cut), 'https://example.org');
    final rim = 2 * layout.dots;
    for (var x = layout.code.left - rim; x < layout.code.left; x++) {
      expect(qr.isInk(x.toInt() + 112, 48), isFalse);
    }

    final plain = await draw(CodeKind.code128, 'Salt 500 g');
    final named = await draw(CodeKind.code128, 'Salt 500 g', showText: true);
    expect(readCode128(named), 'Salt 500 g');
    expect(
      readEan13(await draw(CodeKind.ean13, '400638133393', showText: true)),
      '4006381333931',
    );
    expect(named.inkCount, lessThan(plain.inkCount));
    int inRow(int y) =>
        [for (var x = 0; x < 320; x++) named.isInk(x, y)]
            .where((i) => i)
            .length;
    expect([for (var y = 66; y < 82; y++) inRow(y)].any((n) => n > 5), isTrue);
  });

  test('a quarter turn keeps whole dots', () async {
    for (final box in const [
      ElementBox(112, 0, 96, 96, turns: 90),
      ElementBox(110.5, 3.5, 91, 90, turns: 270),
    ]) {
      final b = await draw(CodeKind.qr, 'Salt', box: box);
      final straight = await draw(
        CodeKind.qr,
        'Salt',
        box: ElementBox(box.x.floorToDouble(), 0, box.width, box.height),
      );
      expect(b.inkCount, straight.inkCount);
    }
  });

  test('white is kept free beside the bars', () async {
    for (final (kind, data) in [
      (CodeKind.code128, 'Salt 500'),
      (CodeKind.ean13, '400638133393'),
    ]) {
      for (var width = 100.0; width <= 320; width += 20) {
        final code = CodeElement(
          id: 'c',
          box: ElementBox(0, 0, width, 60),
          kind: kind,
          data: data,
        );
        final layout = CodePainter.layoutOf(code);
        if (layout == null) continue;
        final quiet = CodePainter.quietModules(kind) * layout.dots;
        expect(layout.code.left, greaterThanOrEqualTo(quiet));
        expect(width - layout.code.right, greaterThanOrEqualTo(quiet));
      }
    }
  });

  test('repair data grows only while the code does not', () {
    final low = CodePainter.symbolFor(CodeKind.qr, 'https://example.org')!;
    expect(low.columns, 25);
    expect(CodePainter.symbolFor(CodeKind.qr, '1')!.columns, 21);
  });

  test('what no code can hold is refused, not cut', () async {
    expect(CodePainter.isValid(CodeKind.code128, 'Käse'), isFalse);
    expect(CodePainter.isValid(CodeKind.qr, 'x' * 3000), isFalse);
    expect(CodePainter.isValid(CodeKind.qr, ''), isFalse);
    expect((await draw(CodeKind.code128, 'Käse')).inkCount, 0);
  });
}
