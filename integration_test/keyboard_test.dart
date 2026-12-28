import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/label_canvas.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Typing with the keyboard of the phone itself:
/// `flutter test integration_test/keyboard_test.dart -d <device>`.
/// It has to be on screen, so no hardware keyboard may be connected.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const known = FoundPrinter(id: 'fake-p21', name: 'P21');
  const text = TextElement(
    id: 't',
    box: ElementBox(100, 8, 200, 80),
    text: 'Kitchen\nShelf 2',
    style: InkTextStyle(size: 88),
  );
  const motif = MotifElement(
    id: 'm',
    box: ElementBox(8, 10, 76, 76),
    motifId: 'kitchen-pot',
  );
  const label = LabelDocument(id: 'kitchen', elements: [motif, text]);

  double keyboard(WidgetTester tester) =>
      tester.view.viewInsets.bottom / tester.view.devicePixelRatio;

  /// How high the keyboard was, ten times a second.
  Future<List<int>> watch(WidgetTester tester, [int tenths = 30]) async {
    final heights = <int>[];
    for (var i = 0; i < tenths; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      heights.add(keyboard(tester).round());
    }
    // For whoever reads the log of a failure.
    debugPrint('keyboard $heights');
    return heights;
  }

  Future<void> expectOpen(WidgetTester tester, String when) async {
    final heights = await watch(tester);
    final up = heights.indexWhere((height) => height > 100);
    expect(up, isNonNegative, reason: '$when: never opened, $heights');
    expect(
      heights.skip(up),
      everyElement(greaterThan(100)),
      reason: '$when: closed again',
    );
  }

  Future<void> expectClosed(WidgetTester tester, String when) async {
    final heights = await watch(tester);
    expect(heights.last, 0, reason: '$when: $heights');
  }

  EditorController editor(WidgetTester tester) =>
      tester.widget<LabelCanvas>(find.byType(LabelCanvas)).controller;

  TextSelection cursor(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.selection;

  Finder on(String id) => find.byKey(ValueKey('element-$id'));

  /// Between the edge of the screen and the label.
  Offset besides(WidgetTester tester) =>
      tester.getRect(find.byType(LabelCanvas)).centerLeft + const Offset(4, 0);

  void expectBothInSight(WidgetTester tester) {
    final view = tester.view;
    final free = Offset.zero & view.physicalSize / view.devicePixelRatio;
    final above = Rect.fromLTRB(
      free.left,
      free.top,
      free.right,
      free.bottom - keyboard(tester) + 0.5,
    );
    for (final (name, rect) in [
      ('label', tester.getRect(find.byType(LabelView).last)),
      ('field', tester.getRect(find.byType(EditableText).last)),
    ]) {
      expect(rect.height, greaterThan(14), reason: name);
      expect(above.contains(rect.topLeft), isTrue, reason: '$name $rect');
      expect(above.contains(rect.bottomRight), isTrue, reason: '$name $rect');
    }
  }

  Future<Running> open(WidgetTester tester, {String? at, Object? extra}) async {
    final app = await Running.start(
      tester,
      settings: (s) => s.copyWith(
        introDone: true,
        printer: () => known,
        language: () => 'en',
      ),
    );
    await until(tester, quickText);
    if (at != null) {
      final context = tester.element(find.byType(Scaffold).first);
      GoRouter.of(context).push<void>(at, extra: extra).ignore();
      await wait(tester, 2500);
    }
    return app;
  }

  Future<Running> edit(WidgetTester tester, [LabelDocument on = label]) =>
      open(tester, at: Routes.editor, extra: on);

  testWidgets('the field', (tester) async {
    final app = await edit(tester);
    final field = find.byType(TextField);
    await tester.tap(field);
    await expectOpen(tester, 'first tap');
    expectBothInSight(tester);
    await tester.tap(field);
    await expectOpen(tester, 'second tap');
    // In the middle of the first word.
    final words = tester.getRect(find.byType(EditableText));
    await tester.tapAt(words.topLeft + const Offset(28, 10));
    await expectOpen(tester, 'tap in a word');
    expect(cursor(tester).isCollapsed, isTrue);
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(words.topLeft + const Offset(28, 10));
      await tester.pump(const Duration(milliseconds: 80));
    }
    await expectOpen(tester, 'a word selected');
    expect(cursor(tester).textInside(text.text), 'Kitchen');
    await app.stop(tester);
  });

  testWidgets('the selected text on the label', (tester) async {
    final app = await edit(tester);
    await tester.tap(on('t'));
    await expectOpen(tester, 'first tap');
    expectBothInSight(tester);
    expect(cursor(tester), TextSelection.collapsed(offset: text.text.length));
    await tester.tap(on('t'));
    await expectOpen(tester, 'second tap');
    // Android closes the keyboard but leaves the cursor in the field.
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    await expectClosed(tester, 'back');
    await tester.tap(on('t'));
    await expectOpen(tester, 'after back');
    await app.stop(tester);
  });

  testWidgets('a text that is not selected', (tester) async {
    final app = await edit(tester);
    await tester.tap(on('m'));
    await wait(tester);
    await tester.tap(on('t'));
    await expectClosed(tester, 'selected');
    expect(editor(tester).selectedId, 't');
    await tester.tap(on('t'));
    await expectOpen(tester, 'tapped again');
    await tester.tap(on('m'));
    await expectClosed(tester, 'something else');
    expect(editor(tester).selectedId, 'm');
    await app.stop(tester);
  });

  testWidgets('an empty place closes, a drag does not', (tester) async {
    final app = await edit(tester);
    await tester.drag(on('t'), const Offset(-30, 0));
    await expectClosed(tester, 'dragged');
    final before = editor(tester).selected!.box.x;
    expect(before, lessThan(100));
    await tester.tap(find.byType(TextField));
    await expectOpen(tester, 'field');
    await tester.drag(on('t'), const Offset(24, 0));
    await expectOpen(tester, 'dragged while typing');
    expect(editor(tester).selected!.box.x, greaterThan(before));
    await tester.tapAt(besides(tester));
    await expectClosed(tester, 'empty place');
    expect(editor(tester).selectedId, isNull);
    await app.stop(tester);
  });

  testWidgets('bold and alignment while typing', (tester) async {
    final app = await edit(tester);
    await tester.tap(find.byType(TextField));
    await expectOpen(tester, 'field');
    for (final name in ['Bold', 'Center text', 'Inverted']) {
      final key = find.byTooltip(name);
      await tester.ensureVisible(key);
      await tester.tap(key);
      await expectOpen(tester, name);
    }
    expect((editor(tester).selected! as TextElement).style.bold, isTrue);
    await app.stop(tester);
  });

  testWidgets('on its side, and turned while typing', (tester) async {
    addTearDown(
      () =>
          SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]),
    );
    final app = await edit(tester);
    await tester.tap(find.byType(TextField));
    await expectOpen(tester, 'upright');
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
    ]);
    await wait(tester, 4000);
    expect(tester.view.physicalSize.aspectRatio, greaterThan(1));
    // Android itself puts the keyboard of a Flutter app away when the phone is
    // turned. The cursor stays, and the next tap opens it again.
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue);
    if (keyboard(tester) == 0) await tester.tap(find.byType(EditableText));
    await expectOpen(tester, 'turned');
    expectBothInSight(tester);
    await tester.tapAt(besides(tester));
    await expectClosed(tester, 'empty place');
    await tester.tap(on('t'));
    await wait(tester);
    await tester.tap(on('t'));
    await expectOpen(tester, 'the text on its side');
    expectBothInSight(tester);
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await wait(tester, 4000);
    await app.stop(tester);
  });

  testWidgets('what a code says', (tester) async {
    final app = await edit(
      tester,
      const LabelDocument(
        id: 'code',
        elements: [
          CodeElement(
            id: 'c',
            box: ElementBox(8, 4, 88, 88),
            kind: CodeKind.qr,
            data: 'Shelf 2',
          ),
        ],
      ),
    );
    await tester.ensureVisible(find.byType(TextField));
    await tester.tap(find.byType(TextField));
    await expectOpen(tester, 'code');
    expectBothInSight(tester);
    await app.stop(tester);
  });

  testWidgets('words and days of a date', (tester) async {
    final app = await edit(
      tester,
      const LabelDocument(
        id: 'date',
        elements: [DateElement(id: 'd', box: ElementBox(60, 28, 200, 40))],
      ),
    );
    final other = find.text('Other time');
    await tester.ensureVisible(other);
    await wait(tester);
    await tester.tap(other);
    await expectOpen(tester, 'days');
    await tap(tester, find.text('Done'));
    await expectClosed(tester, 'done');
    await tap(tester, find.byIcon(Icons.short_text_rounded));
    await tester.tap(find.byType(TextField));
    await expectOpen(tester, 'words');
    await app.stop(tester);
  });

  testWidgets('home, searches and names', (tester) async {
    final app = await open(tester);
    await app.store.save(label);
    await tester.tap(quickText);
    await expectOpen(tester, 'home');
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(tester);
    for (final icon in [Icons.bookmark_rounded, Icons.interests_rounded]) {
      await tap(tester, place(icon));
      await tester.tap(find.byType(TextField).hitTestable());
      await expectOpen(tester, '$icon');
      FocusManager.instance.primaryFocus?.unfocus();
      await wait(tester);
    }
    await tap(tester, place(Icons.bookmark_rounded));
    // The one of the label; another one is for all of them.
    await tester.tap(find.byTooltip('More').hitTestable().first);
    await wait(tester);
    await tap(tester, find.text('Rename'));
    await expectOpen(tester, 'name');
    await tap(tester, find.text('Cancel'));
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .push<void>(Routes.templates)
        .ignore();
    await wait(tester, 2500);
    await tester.tap(find.byType(TextField).hitTestable());
    await expectOpen(tester, 'templates');
    await app.stop(tester);
  });

  if (!Platform.isAndroid && !Platform.isIOS) {
    fail('Only phones have a keyboard on screen.');
  }
}
