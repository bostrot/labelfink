import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/features/print/numbering.dart';

void main() {
  List<String> three(String text) {
    final numbering = Numbering.of(LabelDocument.text('a', text))!;
    return [for (var i = 0; i < 3; i++) numbering.text(numbering.first + i)];
  }

  test('counts the number at the end', () {
    expect(three('Box 1'), ['Box 1', 'Box 2', 'Box 3']);
    expect(three('Box 9'), ['Box 9', 'Box 10', 'Box 11']);
    expect(three('A-007'), ['A-007', 'A-008', 'A-009']);
    expect(three('Shelf\n12 '), ['Shelf\n12', 'Shelf\n13', 'Shelf\n14']);
    expect(three('7'), ['7', '8', '9']);
  });

  test('puts one behind a text without', () {
    expect(three('Box'), ['Box 1', 'Box 2', 'Box 3']);
    expect(three('500 g'), ['500 g 1', '500 g 2', '500 g 3']);
    expect(three('صندوق'), ['صندوق 1', 'صندوق 2', 'صندوق 3']);
  });

  test('leaves dates, prices and phone numbers alone', () {
    for (final text in [
      '24.12.2026',
      '2026-12-24',
      '1,50',
      '030 123456',
      '12345678',
    ]) {
      expect(three(text).first, '$text 1');
    }
  });

  test('changes only the text with the number', () {
    const box = ElementBox(0, 0, 100, 40);
    const label = LabelDocument(
      id: 'a',
      elements: [
        MotifElement(id: 'm', box: box, motifId: 'tools-screw'),
        TextElement(id: 't', box: box, text: 'Workshop'),
        TextElement(id: 'n', box: box, text: 'No. 4'),
      ],
    );
    final next = Numbering.of(label)!.apply(label, 5);
    expect((next.elements[1] as TextElement).text, 'Workshop');
    expect((next.elements[2] as TextElement).text, 'No. 5');
    expect(next.elements.first, same(label.elements.first));
  });

  test('without text there is nothing to number', () {
    expect(Numbering.of(const LabelDocument(id: 'a')), isNull);
    expect(Numbering.of(LabelDocument.text('a', '  ')), isNull);
  });
}
