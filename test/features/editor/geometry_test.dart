import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/features/editor/geometry.dart';

void main() {
  const media = LabelMedia.standard;

  test('bounds of a turned box', () {
    const box = ElementBox(100, 30, 40, 20);
    expect(boundsOf(box), const Rect.fromLTWH(100, 30, 40, 20));
    expect(
      boundsOf(box.copyWith(turns: 90)),
      const Rect.fromLTWH(110, 20, 20, 40),
    );
    expect(boundsOf(box.copyWith(turns: 45)).width, closeTo(42.43, 0.01));
  });

  test('snaps to the middle, the edges and other elements', () {
    final lines = SnapLines(media, const [ElementBox(40, 20, 50, 30)]);
    ElementBox at(double x, double y) =>
        lines.move(ElementBox(x, y, 60, 20), 6);
    // Middle of the label.
    expect(at(127, 41), const ElementBox(130, 38, 60, 20));
    // Its edges, also the one that is safe to print to.
    expect(at(5, 73).x, 8);
    expect(at(255, 73), const ElementBox(252, 76, 60, 20));
    // Next to the other one, and flush with it.
    expect(at(93, 21), const ElementBox(90, 20, 60, 20));
    // Too far away from everything.
    expect(at(200, 60), const ElementBox(200, 60, 60, 20));
    expect(
      lines.touching(const ElementBox(90, 38, 61, 20)),
      containsAll(const [Guide.vertical(90), Guide.horizontal(48)]),
    );
  });

  test('knows what is off the label or close to its end', () {
    Fit fit(double x, double y) => fitOf(ElementBox(x, y, 40, 40), media);
    expect(fit(8, 0), Fit.inside);
    // Readable on a real label.
    expect(fit(3, 0), Fit.inside);
    expect(fit(277, 0), Fit.inside);
    expect(fit(2, 0), Fit.nearEnd);
    expect(fit(278, 0), Fit.nearEnd);
    expect(fit(-2, 0), Fit.outside);
    expect(fit(100, 60), Fit.outside);
  });

  test('moves back by the smallest way', () {
    final area = printableArea(media);
    expect(
      movedInto(const ElementBox(-5, 70, 40, 40), area),
      const ElementBox(0, 56, 40, 40),
    );
    // Larger than the label: may move, but not leave a gap.
    expect(movedInto(const ElementBox(-50, 0, 400, 96), area).x, -50);
    expect(movedInto(const ElementBox(20, 0, 400, 96), area).x, 0);
  });

  test('a tap goes to the content before the frame around it', () {
    const frame = FrameElement(id: 'f', box: ElementBox(4, 2, 312, 92));
    const text = TextElement(
      id: 't',
      box: ElementBox(100, 20, 80, 40),
      text: 'Salt',
    );
    List<String> at(double x, double y) => [
      for (final element in elementsAt([text, frame], Offset(x, y), slop: 10))
        element.id,
    ];
    expect(at(140, 40), ['t', 'f']);
    expect(at(6, 40), ['f']);
    expect(at(318, 95), ['f']);
    expect(elementsAt([text], const Offset(95, 40), slop: 10).single.id, 't');
    expect(elementsAt([text], const Offset(60, 40), slop: 10), isEmpty);
  });
}
