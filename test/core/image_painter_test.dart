import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/render/painters/image_painter.dart';
import 'package:labelfink/core/storage/label_store.dart';

import '../support/harness.dart';

/// 16 by 8 pixels, left half black, with the note "turn me right".
final _turnedJpeg = base64Decode(
  [
    '/9j/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/wAARCAAIABADASIAAhEB',
    'AxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQA',
    'AAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0',
    'NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZ',
    'mqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3',
    '+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQA',
    'AQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygp',
    'KjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaX',
    'mJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3',
    '+Pn6/9sAQwAEBAQEBAQGBAQGCQYGBgkMCQkJCQwPDAwMDAwPEg8PDw8PDxISEhISEhISFRUV',
    'FRUVGRkZGRkcHBwcHBwcHBwc/9sAQwEEBQUHBwcMBwcMHRQQFB0dHR0dHR0dHR0dHR0dHR0d',
    'HR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0dHR0d/90ABAAB/9oADAMBAAIRAxEAPwD8',
    '/wCv3+r8Aa/f6gD/2Q==',
  ].join(),
);

Future<Uint8List> _png(
  int width,
  int height,
  void Function(ui.Canvas canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final record = recorder.endRecording();
  final image = await record.toImage(width, height);
  record.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return Uint8List.sublistView(data!);
}

/// The head of a PNG that claims to be this large.
Uint8List _hugePng(int width, int height) {
  int crc(List<int> bytes) {
    var value = 0xffffffff;
    for (final byte in bytes) {
      value ^= byte;
      for (var i = 0; i < 8; i++) {
        value = value.isOdd ? (value >> 1) ^ 0xedb88320 : value >> 1;
      }
    }
    return value ^ 0xffffffff;
  }

  List<int> number(int value) =>
      (ByteData(4)..setUint32(0, value)).buffer.asUint8List();
  List<int> chunk(String name, List<int> data) {
    final body = [...ascii.encode(name), ...data];
    return [...number(data.length), ...body, ...number(crc(body))];
  }

  return Uint8List.fromList([
    ...[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
    ...chunk('IHDR', [...number(width), ...number(height), 8, 2, 0, 0, 0]),
    ...chunk('IDAT', [0x78, 0x9c, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01]),
    ...chunk('IEND', const []),
  ]);
}

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final black = ui.Paint()..color = const ui.Color(0xff000000);

  Future<MonoBitmap> render(
    Uint8List? bytes,
    ElementBox box, {
    DitherMode dither = DitherMode.threshold,
    bool invert = false,
  }) async {
    final store = MemoryLabelStore();
    final id = bytes == null ? 'gone' : await store.putImage(bytes);
    return harness
        .renderer(store: store)
        .render(
          LabelDocument(
            id: 'a',
            elements: [
              ImageElement(
                id: 'i',
                box: box,
                imageId: id,
                dither: dither,
                invert: invert,
              ),
            ],
          ),
        );
  }

  group('reading', () {
    test('a large picture gets smaller in memory', () async {
      final bytes = await _png(4000, 3000, (canvas) {
        canvas
          ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
          ..drawRect(const ui.Rect.fromLTWH(0, 0, 2000, 3000), black);
      });
      final picture = await readPicture(bytes);
      expect((picture.width, picture.height), (1600, 1200));
      expect(picture.pixels[600 * 1600 + 100], 0);
      expect(picture.pixels[600 * 1600 + 1500], 255);
    });

    test('a picture that would fill the memory is refused', () {
      expect(
        readPicture(_hugePng(30000, 30000)),
        throwsA(isA<PictureTooLarge>()),
      );
    });

    test('what is no picture is refused', () async {
      final good = await _png(300, 200, (canvas) {
        canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 90, 90), black);
      });
      for (final bytes in [
        Uint8List(0),
        ascii.encode('<html>not a picture</html>'),
        Uint8List.sublistView(good, 0, 40),
      ]) {
        await expectLater(
          readPicture(bytes),
          throwsA(isA<PictureBroken>()),
          reason: '${bytes.length} bytes',
        );
      }
    });

    test('a photo held upright is upright', () async {
      final picture = await readPicture(_turnedJpeg);
      expect((picture.width, picture.height), (8, 16));
      expect(picture.pixels[2 * 8 + 4], lessThan(20));
      expect(picture.pixels[13 * 8 + 4], greaterThan(235));
    });

    test('see-through parts are paper', () async {
      final picture = await readPicture(
        await _png(20, 10, (canvas) {
          canvas
            ..drawRect(const ui.Rect.fromLTWH(0, 0, 10, 10), black)
            ..drawRect(
              const ui.Rect.fromLTWH(10, 0, 5, 10),
              ui.Paint()..color = const ui.Color(0x80000000),
            );
        }),
      );
      expect(picture.pixels[2], 0);
      expect(picture.pixels[12], closeTo(127, 2));
      expect(picture.pixels[17], 255);
    });
  });

  group('on the label', () {
    late final Uint8List half;
    setUpAll(() async {
      half = await _png(80, 40, (canvas) {
        canvas
          ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
          ..drawRect(const ui.Rect.fromLTWH(0, 0, 40, 40), black);
      });
    });

    test('black and white meet on the exact dot', () async {
      final dots = await render(half, const ElementBox(10, 20, 80, 40));
      expect(dots.inkCount, 40 * 40);
      expect(dots.isInk(10, 20), isTrue);
      expect(dots.isInk(49, 59), isTrue);
      expect(dots.isInk(50, 40), isFalse);
      expect(dots.isInk(9, 40), isFalse);
    });

    for (final (turns, (x, y), (emptyX, emptyY)) in [
      (90.0, (50, 10), (50, 70)),
      (180.0, (70, 40), (30, 40)),
      (270.0, (50, 70), (50, 10)),
    ]) {
      test('turned by $turns° no dot gets lost', () async {
        final dots = await render(
          half,
          ElementBox(10, 20, 80, 40, turns: turns),
        );
        expect(dots.inkCount, 40 * 40);
        expect(dots.isInk(x, y), isTrue);
        expect(dots.isInk(emptyX, emptyY), isFalse);
      });
    }

    test('a slanted grey is as dark as an upright one', () async {
      final grey = await _png(40, 40, (canvas) {
        canvas.drawColor(const ui.Color(0xff606060), ui.BlendMode.src);
      });
      Future<int> ink(double turns) async => (await render(
        grey,
        ElementBox(100, 18, 60, 60, turns: turns),
        dither: DitherMode.floydSteinberg,
      )).inkCount;
      final upright = await ink(0);
      expect(upright, greaterThan(600));
      expect(await ink(30), closeTo(upright, upright * 0.06));
    });

    test('inverted and slanted, nothing is printed around it', () async {
      final dots = await render(
        half,
        const ElementBox(100, 28, 80, 40, turns: 45),
        invert: true,
      );
      expect(dots.inkCount, closeTo(1600, 60));
      expect(dots.isInk(105, 5), isFalse);
    });

    test('a missing or damaged picture shows as a crossed box', () async {
      const box = ElementBox(10, 10, 60, 60);
      final gone = await render(null, box);
      final broken = await render(ascii.encode('no picture'), box);
      expect(gone.inkCount, inInclusiveRange(400, 900));
      expect(gone.isInk(40, 40), isTrue);
      expect(gone.isInk(40, 25), isFalse);
      expect(broken.dots, gone.dots);
    });

    test('an absurd size does no harm', () async {
      final dots = await render(half, const ElementBox(0, 0, 90000, 90000));
      expect(dots.inkCount, 0);
    });
  });
}
