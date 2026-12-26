import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';

void main() {
  test('the standard label is 320 by 96 dots', () {
    expect(LabelMedia.standard.dotsX, 320);
    expect(LabelMedia.standard.dotsY, 96);
  });

  test('every element survives saving', () {
    const box = ElementBox(1, 2, 30, 40, turns: 90);
    final label = LabelDocument(
      id: 'x',
      name: 'Name',
      pinned: true,
      media: LabelMedia.presets.last,
      elements: [
        const TextElement(
          id: 'a',
          box: box,
          text: 'Hi',
          style: InkTextStyle(fontId: 'oswald', bold: true, invert: true),
        ),
        const MotifElement(id: 'b', box: box, motifId: 'food-apple'),
        const ImageElement(
          id: 'c',
          box: box,
          imageId: 'i',
          dither: DitherMode.atkinson,
          brightness: 0.2,
          invert: true,
        ),
        const CodeElement(
          id: 'd',
          box: box,
          kind: CodeKind.ean13,
          data: '4006381333931',
          showText: true,
        ),
        const FrameElement(
          id: 'e',
          box: box,
          shape: FrameShape.ellipse,
          filled: true,
        ),
        DateElement(
          id: 'f',
          box: box,
          offsetDays: 3,
          offsetMonths: 2,
          prefix: 'by',
          fixed: DateTime(2027, 2, 3),
        ),
      ],
    );
    final json = jsonEncode(label.toJson());
    final back = LabelDocument.fromJson(
      (jsonDecode(json) as Map).cast<String, Object?>(),
    );
    expect(back.elements, hasLength(6));
    expect(jsonEncode(back.toJson()), json);
  });

  test('an element from a newer version is left out', () {
    final json = LabelDocument.text('x', 'Hi').toJson();
    (json['elements']! as List).add({'type': 'hologram', 'id': 'h'});
    expect(LabelDocument.fromJson(json).elements, hasLength(1));
  });

  test('days are counted by the calendar', () {
    const date = DateElement(
      id: 'd',
      box: ElementBox(0, 0, 1, 1),
      offsetDays: 1,
    );
    expect(date.resolve(DateTime(2026, 12, 31, 23)), DateTime(2027));
    expect(date.resolve(DateTime(2027, 3, 27)), DateTime(2027, 3, 28));
  });

  test('months end on the same day or the last one', () {
    DateTime after(DateTime day, int months) => DateElement(
      id: 'd',
      box: const ElementBox(0, 0, 1, 1),
      offsetMonths: months,
    ).resolve(day);
    expect(after(DateTime(2026, 12, 25), 3), DateTime(2027, 3, 25));
    expect(after(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28));
    expect(after(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
    expect(after(DateTime(2026, 8, 31), 6), DateTime(2027, 2, 28));
    expect(after(DateTime(2027, 2, 28), 12), DateTime(2028, 2, 28));
  });

  test('the title is the name or the first text', () {
    expect(LabelDocument.text('x', 'a\nb').title, 'a b');
    expect(LabelDocument.text('x', 'a').copyWith(name: 'n').title, 'n');
  });
}
