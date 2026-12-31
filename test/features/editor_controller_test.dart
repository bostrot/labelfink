import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/geometry.dart';

void main() {
  late EditorController editor;
  setUp(() => editor = EditorController(const LabelDocument(id: 'x')));

  FrameElement frame(String id) =>
      FrameElement(id: id, box: const ElementBox(10, 10, 100, 40));

  test('add, change, undo and redo', () {
    editor.add(frame('a'));
    editor.update(frame('a').copyWith(stroke: 9));
    expect((editor.selected! as FrameElement).stroke, 9);
    editor.undo();
    expect((editor.selected! as FrameElement).stroke, 3);
    editor.undo();
    expect(editor.label.elements, isEmpty);
    expect(editor.canUndo, isFalse);
    editor
      ..redo()
      ..redo();
    expect((editor.selected! as FrameElement).stroke, 9);
  });

  test('a whole drag is one step', () {
    editor
      ..add(frame('a'))
      ..beginGesture();
    for (var x = 1.0; x < 20; x++) {
      editor.update(editor.selected!.withBox(ElementBox(x, 0, 10, 10)));
    }
    editor
      ..endGesture()
      ..undo();
    expect(editor.selected!.box, frame('a').box);
  });

  test('align', () {
    editor.add(frame('a'));
    double x() => editor.selected!.box.x;
    double y() => editor.selected!.box.y;
    editor.align('a', AlignTo.left);
    expect(x(), 8);
    editor.align('a', AlignTo.centerX);
    expect(x(), 110);
    editor.align('a', AlignTo.right);
    expect(x(), 212);
    editor.align('a', AlignTo.bottom);
    expect(y(), 56);
    editor.align('a', AlignTo.fill);
    expect(editor.selected!.box, const ElementBox(8, 4, 304, 88));
  });

  test('duplicate, stack and remove', () {
    editor
      ..add(frame('a'))
      ..duplicate('a');
    final copy = editor.selectedId!;
    expect(copy, isNot('a'));
    editor.restack(copy, front: false);
    expect(editor.label.elements.first.id, copy);
    editor.remove(copy);
    expect(editor.label.elements.single.id, 'a');
    expect(editor.selected, isNull);
  });

  test('other paper keeps the middle', () {
    editor
      ..add(frame('a'))
      ..align('a', AlignTo.centerX)
      ..setMedia(const LabelMedia(widthMm: 14, lengthMm: 50));
    final box = editor.selected!.box;
    expect(box.centerX, editor.label.media.dotsX / 2);
  });

  TextElement text(String id, ElementBox box, {bool autoFit = true}) =>
      TextElement(
        id: id,
        box: box,
        text: id,
        style: InkTextStyle(autoFit: autoFit),
      );
  ElementBox box(String id) =>
      editor.label.elements.firstWhere((e) => e.id == id).box;

  group('undo', () {
    test('covers every change and selects what it changes', () {
      final states = [editor.label];
      void did(void Function() change) {
        change();
        expect(editor.label, isNot(same(states.last)));
        states.add(editor.label);
      }

      did(() => editor.add(frame('a')));
      did(() => editor.add(text('b', const ElementBox(20, 20, 80, 30))));
      did(() => editor.align('b', AlignTo.right));
      did(() => editor.nudge('b', -1, 0));
      did(() => editor.grow('b', -4, 0));
      did(() => editor.turn('b', 15));
      did(() => editor.restack('b', front: false));
      did(() => editor.duplicate('a'));
      did(() => editor.remove('a'));
      did(() => editor.rename('Box'));
      did(() => editor.setMedia(const LabelMedia(widthMm: 14, lengthMm: 30)));
      for (final state in states.reversed.skip(1)) {
        editor.undo();
        expect(editor.label, same(state));
      }
      expect(editor.canUndo, isFalse);
      for (final state in states.skip(1)) {
        editor.redo();
        expect(editor.label, same(state));
      }
      expect(editor.canRedo, isFalse);
    });

    test('nothing changed is no step', () {
      editor
        ..add(frame('a'))
        ..align('a', AlignTo.left);
      final before = editor.label;
      editor
        ..align('a', AlignTo.left)
        ..beginDrag()
        ..update(editor.selected!.withBox(box('a').copyWith(x: 50)))
        ..update(editor.selected!.withBox(box('a').copyWith(x: 8)))
        ..endDrag()
        ..undo();
      expect(editor.label, isNot(same(before)));
      expect(box('a').x, 10);
    });

    test('nudges in a row are one step', () {
      editor.add(frame('a'));
      for (var i = 0; i < 5; i++) {
        editor.nudge('a', 1, 0);
      }
      expect(box('a').x, 15);
      editor.undo();
      expect(box('a').x, 10);
    });

    test('works while typing', () {
      editor
        ..add(text('t', const ElementBox(10, 10, 80, 30)))
        ..beginGesture()
        ..update((editor.selected! as TextElement).copyWith(text: 'Sa'))
        ..update((editor.selected! as TextElement).copyWith(text: 'Salt'));
      expect(editor.canUndo, isTrue);
      editor.undo();
      expect((editor.selected! as TextElement).text, 't');
      editor.redo();
      expect((editor.selected! as TextElement).text, 'Salt');
    });

    test('a drag while typing is its own step', () {
      editor
        ..add(text('t', const ElementBox(10, 10, 80, 30)))
        ..beginGesture()
        ..update((editor.selected! as TextElement).copyWith(text: 'Salt'))
        ..beginDrag()
        // The keyboard closes in the middle of the drag.
        ..endGesture()
        ..update(editor.selected!.withBox(const ElementBox(30, 10, 80, 30)))
        ..update(editor.selected!.withBox(const ElementBox(40, 10, 80, 30)))
        ..endDrag()
        ..undo();
      expect(box('t').x, 10);
      expect((editor.selected! as TextElement).text, 'Salt');
      editor.undo();
      expect((editor.selected! as TextElement).text, 't');
    });

    test('a text field that vanishes does not keep the step open', () {
      editor
        ..add(frame('a'))
        ..add(text('t', const ElementBox(10, 10, 80, 30)))
        ..beginGesture()
        ..update((editor.selected! as TextElement).copyWith(text: 'Salt'))
        ..select('a')
        ..update(frame('a').copyWith(stroke: 8))
        ..update(frame('a').copyWith(stroke: 9))
        ..undo();
      expect((editor.label.elements.first as FrameElement).stroke, 8);
    });
  });

  const box0 = ElementBox(100, 20, 50, 30);

  group('stays on the label', () {
    test('nudging stops at the edge', () {
      editor.add(frame('a'));
      for (var i = 0; i < 20; i++) {
        editor.nudge('a', 0, -1);
      }
      expect(box('a').y, 0);
    });

    test('turning goes in steps and fits', () {
      editor.add(text('t', const ElementBox(8, 4, 304, 88)));
      for (var degrees = 15; degrees <= 360; degrees += 15) {
        editor.turn('t', 15);
        expect(box('t').turns, degrees % 360);
        expect(editor.fit(editor.selected!), isNot(Fit.outside));
      }
      // All the way round gives the old size back.
      expect(box('t'), const ElementBox(8, 4, 304, 88));
      editor
        ..turn('t', -90)
        ..turn('t', 15);
      expect(box('t').turns, 285);
    });

    test('growing stops and keeps the ratio of motifs', () {
      editor.add(
        const MotifElement(
          id: 'm',
          box: ElementBox(10, 10, 40, 20),
          motifId: 'x',
        ),
      );
      for (var i = 0; i < 200; i++) {
        editor.grow('m', 2, 2);
      }
      expect(editor.fit(editor.selected!), isNot(Fit.outside));
      expect(box('m').width / box('m').height, closeTo(2, 0.05));
      expect(box('m').height, greaterThan(90));
    });

    test('stretching stops at the edge, also when turned', () {
      for (final turns in [0.0, 30.0, 90.0, 200.0]) {
        final element = text('t', ElementBox(120, 30, 60, 30, turns: turns));
        final next = editor.stretched(element, 900, 900);
        expect(fitOf(next, editor.label.media), isNot(Fit.outside));
        expect(next.width, greaterThan(60));
      }
      final free = editor.stretched(text('t', box0), 500, 500);
      expect(free, const ElementBox(100, 20, 220, 76));
    });

    test('is found and brought back', () {
      editor.add(text('t', const ElementBox(280, 60, 400, 80)));
      expect(editor.firstOutside!.id, 't');
      editor.bringInside('t');
      expect(editor.firstOutside, isNull);
      expect(editor.fit(editor.selected!), Fit.inside);
    });
  });

  group('other paper', () {
    const small = LabelMedia(widthMm: 14, lengthMm: 30);
    const cable = LabelMedia(
      widthMm: 14,
      lengthMm: 75,
      kind: MediaKind.cable,
      tailMm: 47,
    );

    test('what fills the label goes on filling it', () {
      editor
        ..add(frame('a').withBox(const ElementBox(8, 4, 304, 88)))
        ..setMedia(small);
      expect(box('a'), ElementBox(8, 4, small.dotsX - 16, 88));
    });

    test('the rest gets smaller together, and comes back', () {
      editor
        ..add(text('a', const ElementBox(12, 10, 76, 76)))
        ..add(text('b', const ElementBox(100, 8, 208, 80), autoFit: false));
      final before = editor.label;
      editor.setMedia(small);
      for (final element in editor.label.elements) {
        expect(editor.fit(element), Fit.inside);
      }
      expect(box('a').width / box('b').width, closeTo(76 / 208, 0.02));
      expect((editor.selected! as TextElement).style.size, lessThan(40));
      editor.setMedia(LabelMedia.standard);
      expect(editor.label, same(before));
    });

    test('a cable label is printed up to its tail', () {
      editor
        ..add(text('a', const ElementBox(8, 4, 304, 88)))
        ..add(frame('b'))
        ..setMedia(cable);
      for (final element in editor.label.elements) {
        expect(editor.fit(element), Fit.inside);
      }
      // 75 mm; the tail comes on top.
      expect(editor.centeredBox(700, 40).width, 599);
    });
  });
}
