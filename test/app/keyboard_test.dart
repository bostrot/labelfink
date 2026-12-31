import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:material_ui/material_ui.dart';

import '../support/harness.dart';
import '../support/keyboard.dart';

/// Every place to type outside of the editor.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  const label = LabelDocument(
    id: 'a',
    elements: [
      TextElement(id: 't', box: ElementBox(8, 8, 200, 80), text: 'Shelf 2'),
    ],
  );

  for (final (side, size, height) in [
    ('upright', const Size(412, 892), 300.0),
    ('on its side', const Size(892, 412), 230.0),
  ]) {
    for (final path in [
      Routes.home,
      Routes.saved,
      Routes.motifs,
      Routes.templates,
      Routes.cable,
    ]) {
      testWidgets('$path $side', (tester) async {
        final app = await harness.pump(
          tester,
          at: path,
          labels: [label],
          size: size,
        );
        final keyboard = SlidingKeyboard(tester, height: height);
        final field = find.byType(TextField).hitTestable();
        if (field.evaluate().isEmpty) {
          await tester.ensureVisible(find.byType(TextField));
          await tester.pump();
        }
        final state = tester.state(find.byType(EditableText));
        await tester.tap(find.byType(TextField));
        await keyboard.settle();
        expect(tester.takeException(), isNull);
        expect(keyboard.isOpen, isTrue);
        tester.testTextInput.enterText('s');
        await keyboard.settle();
        expect(keyboard.isOpen, isTrue);
        expect(tester.state(find.byType(EditableText)), same(state));
        final typed = tester.getRect(find.byType(EditableText));
        expect(typed.bottom, lessThanOrEqualTo(size.height - height));
        await app.close(tester);
      });
    }
  }

  testWidgets('the name of a saved label', (tester) async {
    final app = await harness.pump(tester, at: Routes.saved, labels: [label]);
    final keyboard = SlidingKeyboard(tester);
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    await tester.tap(find.byType(TextField).last);
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    await app.close(tester);
  });

  testWidgets('the text for the other end of a cable', (tester) async {
    final app = await harness.pump(tester, at: Routes.cable);
    final keyboard = SlidingKeyboard(tester);
    final both = find.text('One for each end');
    await tester.scrollUntilVisible(
      both,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(both);
    await tester.pump();
    await tester.tap(both);
    await app.settle(tester, 4);
    final other = find.byKey(const ValueKey('cable-other'));
    await tester.ensureVisible(other);
    await tester.pump();
    await tester.tap(other);
    await keyboard.settle();
    for (final text in ['Desk', 'Living room television and video recorder']) {
      tester.testTextInput.enterText(text);
      await app.settle(tester);
      await keyboard.settle();
      expect(keyboard.isOpen, isTrue, reason: text);
      expect(
        tester.getRect(other).bottom,
        lessThanOrEqualTo(892 - keyboard.height),
      );
    }
    expect(tester.takeException(), isNull);
    await app.close(tester);
  });

  testWidgets('the first number when printing', (tester) async {
    final app = await harness.pump(tester, labels: [label]);
    final keyboard = SlidingKeyboard(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('a')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('a')));
    await app.settle(tester);
    await tester.tap(find.text('Print'));
    await app.settle(tester);
    final number = find.byType(Switch);
    await tester.ensureVisible(number);
    await tester.pump();
    await tester.tap(number);
    await app.settle(tester, 4);
    final first = find.byKey(const ValueKey('first-number'));
    await tester.ensureVisible(first);
    await tester.pump();
    await tester.tap(first);
    await keyboard.settle();
    expect(keyboard.isOpen, isTrue);
    await app.close(tester);
  });
}
