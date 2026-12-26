import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/features/first_print/test_pattern.dart';

void main() {
  final pattern = TestPattern.draw();

  /// One line per row of dots: what was looked at once and found good.
  test('dot for dot', () {
    final file = File('test/features/first_print/pattern.txt');
    final now = [
      for (var y = 0; y < pattern.height; y++)
        [
          for (var x = 0; x < pattern.width; x++)
            pattern.isInk(x, y) ? '#' : '.',
        ].join(),
    ];
    if (Platform.environment['UPDATE_PATTERN'] == '1') {
      file.writeAsStringSync('${now.join('\n')}\n');
    }
    expect(now, file.readAsLinesSync());
  });

  test('covers the whole label', () {
    expect((pattern.width, pattern.height), (320, 96));
    for (var x = 0; x < 320; x++) {
      expect(pattern.isInk(x, 0) && pattern.isInk(x, 95), isTrue);
    }
    for (var y = 0; y < 96; y++) {
      expect(pattern.isInk(0, y) && pattern.isInk(319, y), isTrue);
    }
  });

  test('a mark every millimetre at 203 dpi, on both edges', () {
    for (final y in [3, 92]) {
      final marks = [
        for (var x = 1; x < 319; x++)
          if (pattern.isInk(x, y)) x,
      ];
      expect(marks, [
        for (var mm = 1; mm < 40; mm++) (mm * 203 / 25.4).round(),
      ]);
    }
  });

  test('row 284 is marked', () {
    expect([
      for (var y = 26; y < 70; y++) pattern.isInk(284, y),
    ], everyElement(isTrue));
  });

  test('the first row sent is the left edge, nothing is mirrored', () {
    final packed = pattern.packForHead();
    // Row 0: the left side of the frame, all black.
    expect(packed.sublist(0, 12), everyElement(0));
    final back = MonoBitmap.fromHead(packed, 12, 320);
    expect(back.dots, pattern.dots);
  });
}
