import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/render/painters/frame_painter.dart';

import '../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<MonoBitmap> draw(
    FrameShape shape, {
    ElementBox box = const ElementBox(8, 2, 304, 92),
    double stroke = 2,
    bool filled = false,
  }) => harness.renderer().render(
    LabelDocument(
      id: 'x',
      elements: [
        FrameElement(
          id: 'f',
          box: box,
          shape: shape,
          stroke: stroke,
          filled: filled,
        ),
      ],
    ),
  );

  ElementBox boxFor(FrameShape shape) => FramePainter.isDivider(shape)
      ? const ElementBox(8, 40, 304, 16)
      : const ElementBox(8, 2, 304, 92);

  test('there are 10 to 15 frames and dividers', () {
    expect(FrameShape.values.length, inInclusiveRange(10, 15));
  });

  for (final shape in FrameShape.values) {
    test('${shape.name} stays inside its box and reaches its ends', () async {
      for (final stroke in [2.0, 4.0]) {
        final box = boxFor(shape);
        final b = await draw(shape, box: box, stroke: stroke);
        var (left, right) = (b.width, 0);
        for (var y = 0; y < b.height; y++) {
          for (var x = 0; x < b.width; x++) {
            if (!b.isInk(x, y)) continue;
            expect(x, inInclusiveRange(box.x, box.x + box.width - 1));
            expect(y, inInclusiveRange(box.y, box.y + box.height - 1));
            if (x < left) left = x;
            if (x > right) right = x;
          }
        }
        expect(left, lessThanOrEqualTo(box.x + 2));
        expect(right, greaterThanOrEqualTo(box.x + box.width - 3));
      }
    });

    test('${shape.name} is the same upside down', () async {
      // Unequal ends or line widths look like a fault on the label.
      final b = await draw(shape, box: boxFor(shape), stroke: 4);
      final waves = {FrameShape.wave, FrameShape.zigzag};
      if (waves.contains(shape)) return;
      var different = 0;
      for (var y = 0; y < b.height; y++) {
        for (var x = 0; x < b.width; x++) {
          if (b.isInk(x, y) != b.isInk(x, b.height - 1 - y)) different++;
        }
      }
      expect(different / b.inkCount, lessThan(0.05));
    });

    test('${shape.name} survives a tiny box and a thick line', () async {
      for (final box in const [
        ElementBox(8, 8, 12, 8),
        ElementBox(8, 8, 200, 8),
        ElementBox(8, 8, 12, 80),
      ]) {
        final b = await draw(shape, box: box, stroke: 8);
        expect(b.inkCount, greaterThan(0));
      }
    });
  }

  test('only closed shapes are filled', () async {
    for (final shape in FrameShape.values) {
      final box = boxFor(shape);
      final empty = await draw(shape, box: box);
      final filled = await draw(shape, box: box, filled: true);
      expect(
        filled.inkCount > empty.inkCount * 2,
        FramePainter.canFill(shape),
        reason: shape.name,
      );
    }
  });

  test('straight lines are whole dots thick', () async {
    for (final shape in [FrameShape.line, FrameShape.dashedLine]) {
      for (final stroke in [1.0, 2.0, 3.0]) {
        final b = await draw(
          shape,
          box: const ElementBox(8, 40, 304, 16),
          stroke: stroke,
        );
        var thick = 0;
        for (var y = 0; y < b.height; y++) {
          if (b.isInk(8, y)) thick++;
        }
        expect(thick, stroke);
      }
    }
  });

  test('names of shapes stay as they were saved', () {
    // A changed name turns the frames of saved labels into rounded ones.
    expect(FrameShape.values.map((shape) => shape.name), [
      'rectangle',
      'rounded',
      'ellipse',
      'line',
      'doubleFrame',
      'dashedFrame',
      'ticket',
      'stamp',
      'corners',
      'tag',
      'dashedLine',
      'dottedLine',
      'doubleLine',
      'wave',
      'zigzag',
    ]);
  });
}
