import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/label_canvas.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import '../../support/keyboard.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  const text = TextElement(
    id: 't',
    box: ElementBox(100, 8, 200, 80),
    text: 'Shelf 2',
  );
  const label = LabelDocument(
    id: 'a',
    elements: [
      FrameElement(id: 'f', box: ElementBox(4, 2, 312, 92)),
      CodeElement(
        id: 'c',
        box: ElementBox(8, 8, 80, 80),
        kind: CodeKind.qr,
        data: 'Shelf',
      ),
      text,
    ],
  );

  /// The editor with [label], the last element selected.
  Future<(TestApp, SlidingKeyboard)> open(
    WidgetTester tester, {
    LabelDocument label = label,
    Size size = const Size(412, 892),
    double keyboard = 300,
    double letters = 1,
  }) async {
    final app = await harness.pump(tester, labels: [label]);
    await tester.ensureVisible(find.byKey(ValueKey(label.id)));
    await tester.pump();
    await tester.tap(find.byKey(ValueKey(label.id)));
    await app.settle(tester);
    // The home screen is not part of this test.
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    await app.settle(tester, 4);
    return (app, SlidingKeyboard(tester, height: keyboard));
  }

  EditorController editor(WidgetTester tester) =>
      tester.widget<LabelCanvas>(find.byType(LabelCanvas)).controller;
  TextElement element(WidgetTester tester) =>
      editor(tester).selected! as TextElement;
  TextEditingController field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!;
  Finder on(String id) => find.byKey(ValueKey('element-$id'));
  Offset besides(WidgetTester tester) =>
      tester.getRect(find.byType(LabelView)).topCenter - const Offset(0, 14);

  testWidgets('tapping the field opens the keyboard and it stays', (
    tester,
  ) async {
    final (app, keyboard) = await open(tester);
    final state = tester.state(find.byType(EditableText));
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    expect(tester.state(find.byType(EditableText)), same(state));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    await app.close(tester);
  });

  testWidgets('tapping the selected text types at its end', (tester) async {
    final (app, keyboard) = await open(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(on('t'));
      await keyboard.settle();
      expect(keyboard.isOpen, isTrue, reason: 'tap $i');
      expect(editor(tester).selectedId, 't');
      expect(field(tester).selection, const TextSelection.collapsed(offset: 7));
    }
    await app.close(tester);
  });

  testWidgets('opens again after the back key put it away', (tester) async {
    final (app, keyboard) = await open(tester);
    await tester.tap(on('t'));
    await keyboard.settle();
    // The cursor stays in the field then.
    tester.testTextInput.hide();
    await keyboard.settle();
    expect(keyboard.isClosed, isTrue);
    await tester.tap(on('t'));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    await app.close(tester);
  });

  testWidgets('the first tap only selects', (tester) async {
    final (app, keyboard) = await open(tester);
    editor(tester).select('c');
    await tester.pump();
    await tester.tap(on('t'));
    await keyboard.settle();
    expect(editor(tester).selectedId, 't');
    expect(keyboard.isClosed, isTrue);
    await tester.tap(on('t'));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    await app.close(tester);
  });

  testWidgets('also while the keys to arrange are open', (tester) async {
    final (app, keyboard) = await open(tester);
    await tester.tap(find.text('Arrange'));
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(on('t'));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    expect(find.byType(TextField), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('an empty place and another thing close it', (tester) async {
    final (app, keyboard) = await open(tester);
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    await tester.tapAt(besides(tester));
    await keyboard.settle();
    expect(keyboard.isClosed, isTrue);
    expect(editor(tester).selected, isNull);
    editor(tester).select('t');
    await tester.pump();
    await tester.tap(on('t'));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    await tester.tap(on('c'));
    await keyboard.settle();
    expect(keyboard.isClosed, isTrue);
    expect(editor(tester).selectedId, 'c');
    await app.close(tester);
  });

  testWidgets('a drag only moves', (tester) async {
    final (app, keyboard) = await open(tester);
    await tester.drag(on('t'), const Offset(-30, 0));
    await keyboard.settle();
    expect(keyboard.isClosed, isTrue);
    final x = element(tester).box.x;
    expect(x, lessThan(100));
    await tester.tap(on('t'));
    await keyboard.settle();
    await tester.drag(on('t'), const Offset(30, 0));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    expect(element(tester).box.x, greaterThan(x));
    await app.close(tester);
  });

  testWidgets('bold, alignment and undo keep it open', (tester) async {
    final (app, keyboard) = await open(tester);
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    for (final name in ['Bold', 'Center text']) {
      await tester.ensureVisible(find.byTooltip(name));
      await tester.pump();
      await tester.tap(find.byTooltip(name));
      await keyboard.settle();
      expect(keyboard.isOpen, isTrue, reason: name);
    }
    expect(element(tester).style.align, InkAlign.center);
    tester.testTextInput.enterText('Shelf 3');
    await tester.pump(const Duration(seconds: 1));
    expect(element(tester).text, 'Shelf 3');
    await tester.tap(find.byTooltip('Undo'));
    await keyboard.settle();
    expect(element(tester).text, 'Shelf 2');
    expect(keyboard.isOpen, isTrue);
    await app.close(tester);
  });

  testWidgets('another font does not lose the field', (tester) async {
    final (app, keyboard) = await open(tester);
    final state = tester.state(find.byType(EditableText));
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    editor(tester).update(
      element(tester)
          .copyWith(style: element(tester).style.copyWith(fontId: 'oswald')),
    );
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    expect(tester.state(find.byType(EditableText)), same(state));
    await app.close(tester);
  });

  for (final (name, first, whole) in [
    ('Chinese', 'yan', '盐'),
    ('Hindi', 'नम', 'नमक'),
    ('Arabic', 'مل', 'ملح'),
  ]) {
    testWidgets('a word is put together while the keyboard opens: $name', (
      tester,
    ) async {
      final (app, keyboard) = await open(tester);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      final composing = TextEditingValue(
        text: first,
        selection: TextSelection.collapsed(offset: first.length),
        composing: TextRange(start: 0, end: first.length),
      );
      tester.testTextInput.updateEditingValue(composing);
      await keyboard.settle();
      expect(field(tester).value, composing);
      expect(element(tester).text, first);
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: whole,
          selection: TextSelection.collapsed(offset: whole.length),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(element(tester).text, whole);
      expect(keyboard.isOpen, isTrue);
      // The font for these letters is read now.
      await app.settle(tester);
      await app.close(tester);
    });
  }

  for (final (name, size, height, letters) in [
    ('a small phone', const Size(360, 640), 280.0, 1.0),
    ('large letters', const Size(360, 640), 280.0, 2.0),
    ('on its side', const Size(892, 412), 261.0, 1.0),
    ('on its side, large letters', const Size(892, 412), 261.0, 2.0),
    ('a small phone on its side', const Size(640, 360), 200.0, 1.0),
  ]) {
    testWidgets('label and field stay in sight: $name', (tester) async {
      final (app, keyboard) = await open(
        tester,
        size: size,
        keyboard: height,
        letters: letters,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(on('t'));
      await keyboard.settle();
      await app.settle(tester, 4);
      expect(tester.takeException(), isNull);
      expect(keyboard.isOpen, isTrue);
      final bar = tester.getRect(find.byType(AppBar)).bottom;
      final free = Rect.fromLTRB(0, bar, size.width, size.height - height);
      for (final what in [find.byType(LabelView), find.byType(EditableText)]) {
        final rect = tester.getRect(what);
        expect(rect.height, greaterThan(14), reason: '$what');
        expect(free.expandToInclude(rect), free, reason: '$what $rect');
      }
      final canvas = tester.getRect(find.byType(LabelCanvas));
      await tester.tapAt(canvas.centerLeft + const Offset(4, 0));
      await keyboard.settle();
      expect(tester.takeException(), isNull);
      expect(keyboard.isClosed, isTrue);
      expect(editor(tester).selected, isNull);
      await app.close(tester);
    });
  }

  testWidgets('turning the phone keeps the keyboard', (tester) async {
    final (app, keyboard) = await open(tester);
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    final state = tester.state(find.byType(EditableText));
    tester.view.physicalSize =
        const Size(892, 412) * tester.view.devicePixelRatio;
    await keyboard.settle();
    expect(tester.state(find.byType(EditableText)), same(state));
    expect(keyboard.isOpen, isTrue);
    await app.close(tester);
  });

  testWidgets('what is typed stays in sight when zoomed in', (tester) async {
    final (app, keyboard) = await open(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Zoom in'));
      await app.settle(tester, 2);
    }
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    final seen = tester.getRect(find.byType(LabelCanvas));
    expect(seen.contains(tester.getCenter(on('t'))), isTrue);
    await app.close(tester);
  });

  testWidgets('what a code says', (tester) async {
    final (app, keyboard) = await open(tester);
    editor(tester).select('c');
    await tester.pump();
    final state = tester.state(find.byType(EditableText));
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    expect(tester.state(find.byType(EditableText)), same(state));
    // The cursor is still somewhere after undo.
    tester.testTextInput.enterText('Shelf 4');
    await tester.pump();
    editor(tester).undo();
    await tester.pump();
    expect(field(tester).text, 'Shelf');
    expect(field(tester).selection, const TextSelection.collapsed(offset: 5));
    await app.close(tester);
  });

  testWidgets('words of a date are one step, what follows is another', (
    tester,
  ) async {
    final (app, keyboard) = await open(
      tester,
      label: const LabelDocument(
        id: 'date',
        elements: [DateElement(id: 'd', box: ElementBox(60, 28, 200, 40))],
      ),
    );
    await tester.tap(find.byIcon(Icons.short_text_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    tester.testTextInput.enterText('Packed');
    await tester.pump();
    await tester.tap(find.text('Done'));
    await keyboard.settle();
    expect(keyboard.isClosed, isTrue);
    for (final name in ['Bold', 'Inverted']) {
      await tester.ensureVisible(find.byTooltip(name));
      await tester.pump();
      await tester.tap(find.byTooltip(name));
      await tester.pump();
    }
    editor(tester).undo();
    final date = editor(tester).selected! as DateElement;
    expect(date.style.invert, isFalse);
    expect(date.prefix, 'Packed');
    expect(date.style.bold, isTrue);
    await app.close(tester);
  });
}
