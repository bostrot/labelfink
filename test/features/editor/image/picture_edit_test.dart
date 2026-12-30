import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/render/dither.dart';
import 'package:labelfink/core/render/painters/image_painter.dart';
import 'package:labelfink/features/editor/tools/image/picture_edit.dart';

GreyPicture _picture(int width, int height, num Function(int x, int y) grey) =>
    GreyPicture(
      width,
      height,
      Uint8List.fromList([
        for (var y = 0; y < height; y++)
          for (var x = 0; x < width; x++) grey(x, y).round().clamp(0, 255),
      ]),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('picture', () {
    test('turning right four times changes nothing', () {
      final picture = _picture(3, 2, (x, y) => x * 10 + y);
      final once = picture.turnedRight();
      expect((once.width, once.height), (2, 3));
      // The bottom left corner comes to the top left.
      expect(once.pixels, [1, 0, 11, 10, 21, 20]);
      expect(
        once.turnedRight().turnedRight().turnedRight().pixels,
        picture.pixels,
      );
    });

    test('cropping keeps only the part inside and a useful size', () {
      final picture = _picture(1600, 1200, (x, y) => x < 800 ? 0 : 255);
      final all = picture.cropped(Offset.zero & picture.size);
      expect((all.width, all.height), (640, 480));
      final right = picture.cropped(const Rect.fromLTWH(800, 100, 300, 200));
      expect((right.width, right.height), (300, 200));
      expect(right.pixels.toSet(), {255});
    });

    test('a pale photo gets black and white back', () {
      final pale = _picture(100, 10, (x, y) => 70 + x);
      final full = pale.stretched();
      expect(full.pixels[2], lessThan(10));
      expect(full.pixels[98], greaterThan(230));
      // Even grey stays grey instead of becoming noise.
      final even = _picture(10, 10, (x, y) => 128).stretched();
      expect(even.pixels.first, closeTo(128, 5));
    });

    test('unevenly lit paper turns white, the drawing stays', () {
      bool isLine(int x, int y) => (x - y).abs() < 3 || (y - 60).abs() < 2;
      final photo = _picture(200, 120, (x, y) {
        final light = 230 - x * 0.45 - y * 0.3;
        return isLine(x, y) ? light * 0.25 : light;
      });
      final clean = photo.withoutBackground()!;
      for (var y = 0; y < 120; y++) {
        for (var x = 0; x < 200; x++) {
          final value = clean.pixels[y * 200 + x];
          expect(
            value,
            isLine(x, y) ? lessThan(90) : greaterThan(250),
            reason: '$x, $y',
          );
        }
      }
      expect(clean.looksDrawn, isTrue);
    });

    test('grey pencil on grey paper is still a drawing', () {
      final photo = _picture(200, 120, (x, y) {
        final light = 220 - x * 0.3;
        return x % 40 < 3 ? light * 0.35 : light;
      });
      expect(photo.withoutBackground()!.stretched().looksDrawn, isTrue);
    });

    test('a thing in front of a light wall keeps its greys', () {
      final photo = _picture(120, 120, (x, y) {
        final away = math.sqrt(math.pow(x - 60, 2) + math.pow(y - 60, 2));
        return away < 40 ? 40 + away * 2 : 215;
      });
      final clean = photo.withoutBackground()!;
      expect(clean.pixels[5 * 120 + 5], 255);
      expect(clean.pixels[60 * 120 + 60], closeTo(47, 8));
      expect(clean.pixels[60 * 120 + 90], closeTo(118, 12));
      expect(clean.looksDrawn, isFalse);
    });

    test('a dark picture has no light background', () {
      expect(_picture(80, 80, (x, y) => 40).withoutBackground(), isNull);
      // Very small ones do not break anything.
      expect(_picture(1, 1, (x, y) => 200).withoutBackground(), isNotNull);
    });

    test('tells drawings from photos', () {
      final drawing = _picture(100, 100, (x, y) => x % 10 < 2 ? 10 : 250);
      final photo = _picture(100, 100, (x, y) => x * 2.5);
      expect(drawing.looksDrawn, isTrue);
      expect(photo.looksDrawn, isFalse);
    });

    test('what is stored opens again and is the same', () async {
      final picture = _picture(30, 20, (x, y) => x * 8);
      final again = await readPicture(await picture.toPng());
      expect((again.width, again.height), (30, 20));
      expect(again.pixels, picture.pixels);
    });
  });

  group('frame', () {
    const size = Size(400, 300);
    const all = Rect.fromLTWH(0, 0, 400, 300);

    test('shapes are as large as they can be', () {
      expect(
        frameWithRatio(all, size, 1),
        const Rect.fromLTWH(50, 0, 300, 300),
      );
      expect(
        frameWithRatio(const Rect.fromLTWH(0, 0, 50, 50), size, 4),
        const Rect.fromLTWH(0, 0, 400, 100),
      );
    });

    test('a corner stops at the rim and never turns over', () {
      final small = framePulled(
        all,
        const Offset(-1, -1),
        const Offset(100, 50),
        size,
      );
      expect(small, const Rect.fromLTRB(100, 50, 400, 300));
      expect(
        framePulled(
          small,
          const Offset(-1, -1),
          const Offset(-999, -999),
          size,
        ),
        all,
      );
      final least = framePulled(
        all,
        const Offset(1, 1),
        const Offset(-999, -999),
        size,
      );
      expect(least, const Rect.fromLTWH(0, 0, 16, 16));
    });

    test('a fixed shape stays, whatever is pulled', () {
      final square = frameWithRatio(all, size, 1);
      for (final dx in [-1.0, 0.0, 1.0]) {
        for (final dy in [-1.0, 0.0, 1.0]) {
          if (dx == 0 && dy == 0) continue;
          for (final by in [-500.0, -40.0, 40.0, 500.0]) {
            final frame = framePulled(
              square,
              Offset(dx, dy),
              Offset(by, by),
              size,
              ratio: 1,
            );
            expect(frame.width, closeTo(frame.height, 1e-6));
            expect(all.inflate(1e-6).contains(frame.topLeft), isTrue);
            expect(frame.right, lessThanOrEqualTo(400 + 1e-6));
            expect(frame.bottom, lessThanOrEqualTo(300 + 1e-6));
          }
        }
      }
    });

    test('turns with the picture', () {
      const frame = Rect.fromLTRB(10, 20, 110, 220);
      final turned = frameTurnedRight(frame, size);
      expect(turned, const Rect.fromLTRB(80, 10, 280, 110));
    });
  });
}
