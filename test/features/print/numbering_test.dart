import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/features/cables/cable_design.dart';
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

  group('of a pair for a cable', () {
    LabelDocument pair(String here, String there) => CableDesign(
      text: here,
      fold: CableFold(otherEnd: there),
    ).draw('a');
    List<String> job(LabelDocument label, {int? start, int copies = 2}) {
      final numbers = JobNumbering.of(label)!;
      return [
        for (var i = 0; i < copies; i++)
          for (final (page, _) in numbers.copy(start ?? numbers.first, i))
            page.title,
      ];
    }

    test('each end counts from its own number', () {
      final label = pair('Port 1', 'Panel 13');
      expect(job(label), ['Port 1', 'Panel 13', 'Port 2', 'Panel 14']);
      expect(job(label, start: 5, copies: 1), ['Port 5', 'Panel 17']);
      expect(JobNumbering.of(label)!.name(1, 1), 'Port 2 · Panel 14');
      expect(job(pair('Port 1', 'Desk 1')), [
        'Port 1',
        'Desk 1',
        'Port 2',
        'Desk 2',
      ]);
      expect(job(pair('Port 1', '')), ['Port 1', 'Port 1', 'Port 2', 'Port 2']);
      expect(job(pair('Port 1', 'Rack 09')), [
        'Port 1',
        'Rack 09',
        'Port 2',
        'Rack 10',
      ]);
    });

    test('an end without a number stays as it is', () {
      expect(job(pair('Port 1', 'Desk')), ['Port 1', 'Desk', 'Port 2', 'Desk']);
      final other = pair('Router', 'Port 7');
      expect(JobNumbering.of(other)!.first, 7);
      expect(job(other), ['Router', 'Port 7', 'Router', 'Port 8']);
      expect(JobNumbering.of(pair('Router', 'Desk')), isNull);
    });

    test('an early start does not go below 0, and none comes twice', () {
      expect(job(pair('Port 10', 'Panel 3'), start: 1, copies: 3), [
        'Port 01',
        'Panel 0',
        'Port 02',
        'Panel 1',
        'Port 03',
        'Panel 2',
      ]);
    });

    test('a single label still gets a number behind its words', () {
      expect(job(LabelDocument.text('a', 'Box')), ['Box 1', 'Box 2']);
    });
  });
}
