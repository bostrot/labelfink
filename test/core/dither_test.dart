import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/dither.dart';

void main() {
  double coverage(double grey, DitherMode mode) {
    final values = Float32List(64 * 64)..fillRange(0, 64 * 64, grey);
    return ditherGrey(values, 64, 64, mode: mode).inkCount / (64 * 64);
  }

  for (final mode in DitherMode.values) {
    test('${mode.name}: white stays white, black stays black', () {
      expect(coverage(1, mode), 0);
      expect(coverage(0, mode), 1);
    });
  }

  for (final mode in DitherMode.values.skip(1)) {
    test('${mode.name}: greys get darker but never run together', () {
      final light = coverage(0.65, mode);
      final middle = coverage(0.4, mode);
      final dark = coverage(0.1, mode);
      expect(light, greaterThan(0));
      expect(middle, greaterThan(light));
      expect(dark, greaterThan(middle));
      expect(dark, lessThan(0.5));
    });
  }

  test('invert swaps black and white', () {
    final values = Float32List(16);
    final bitmap = ditherGrey(values, 4, 4, invert: true);
    expect(bitmap.inkCount, 0);
  });

  /// Columns from black to white, 24 steps of 16 dots.
  List<double> wedge(DitherMode mode) {
    const steps = 24;
    const wide = 16;
    const high = 64;
    final values = Float32List(steps * wide * high);
    for (var i = 0; i < values.length; i++) {
      values[i] = (i % (steps * wide)) ~/ wide / (steps - 1);
    }
    final dots = ditherGrey(values, steps * wide, high, mode: mode);
    return [
      for (var step = 0; step < steps; step++)
        [
              for (var y = 0; y < high; y++)
                for (var x = step * wide; x < (step + 1) * wide; x++)
                  if (dots.isInk(x, y)) 1,
            ].length /
            (wide * high),
    ];
  }

  for (final mode in DitherMode.values.skip(1)) {
    test('${mode.name}: a grey wedge gets lighter step by step', () {
      final ink = wedge(mode);
      expect(ink.first, 1);
      expect(ink.last, 0);
      for (var i = 1; i < ink.length; i++) {
        expect(ink[i], lessThan(ink[i - 1] + 0.04), reason: 'step $i');
      }
      expect(ink[4], greaterThan(ink[12] + 0.08));
      expect(ink[12], greaterThan(ink[20] + 0.08));
    });
  }

  test('without greys the wedge has one border', () {
    final ink = wedge(DitherMode.threshold);
    expect(ink.toSet(), {0, 1});
    expect(ink.indexOf(0), inInclusiveRange(10, 14));
    expect(ink.lastIndexOf(1), ink.indexOf(0) - 1);
  });

  test('a pale thin line stays, brightness takes it away', () {
    final values = Float32List(32 * 32)..fillRange(0, 32 * 32, 1);
    for (var x = 0; x < 32; x++) {
      values[10 * 32 + x] = 0.7;
    }
    int ink(double brightness) => ditherGrey(
      values,
      32,
      32,
      mode: DitherMode.threshold,
      brightness: brightness,
    ).inkCount;
    expect(ink(0), 32);
    expect(ink(0.5), 0);
    expect(ink(-1), 32);
  });

  test('brightness and contrast change a photo the right way', () {
    int ink(double grey, {double brightness = 0, double contrast = 0}) {
      final values = Float32List(64 * 64)..fillRange(0, 64 * 64, grey);
      return ditherGrey(
        values,
        64,
        64,
        brightness: brightness,
        contrast: contrast,
      ).inkCount;
    }

    expect(ink(0.5, brightness: 0.4), lessThan(ink(0.5)));
    expect(ink(0.5, brightness: -0.4), greaterThan(ink(0.5)));
    expect(ink(0.7, contrast: 0.5), lessThan(ink(0.7)));
    expect(ink(0.3, contrast: 0.5), greaterThan(ink(0.3)));
  });

  test('a smaller picture is the mean of what it covers', () {
    final picture = GreyPicture(
      4,
      2,
      Uint8List.fromList([0, 255, 0, 0, 255, 0, 0, 0]),
    );
    expect(picture.scaled(2, 1), [0.5, 0]);
    expect(picture.scaled(1, 1).single, closeTo(0.25, 1e-6));
    // Not a whole number of pixels for each new one.
    expect(picture.scaled(3, 1)[0], closeTo(0.5, 1e-6));
    // Larger: every pixel becomes a clean block.
    final large = picture.scaled(8, 4);
    expect([large[0], large[1], large[2], large[3]], [0, 0, 1, 1]);
    // Only a part of it.
    expect(
      picture.scaled(1, 1, cut: const Rect.fromLTWH(1, 0, 1, 1)).single,
      1,
    );
  });
}
