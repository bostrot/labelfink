import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/design/keys.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/cables/cable_design.dart';
import 'package:labelfink/features/cables/cable_drawing.dart';
import 'package:labelfink/features/cables/cable_screen.dart';
import 'package:labelfink/features/editor/editor_screen.dart';
import 'package:labelfink/features/home/home_screen.dart';
import 'package:labelfink/features/print/print_screen.dart';
import 'package:labelfink/features/saved/saved_screen.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import '../print/open_print.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final field = find.byKey(const ValueKey('cable-text'));
  final print = find.byKey(const ValueKey('cable-print'));

  /// Whether the last part of the picture is the first one, turned or not.
  void expectHalves(MonoBitmap dots, int panel, {required bool turned}) {
    var ink = 0;
    for (var y = 0; y < 96; y++) {
      for (var x = 0; x < panel; x++) {
        final other = turned
            ? dots.isInk(dots.width - 1 - x, 95 - y)
            : dots.isInk(dots.width - panel + x, y);
        expect(other, dots.isInk(x, y), reason: '$x $y');
        if (dots.isInk(x, y)) ink++;
      }
      for (var x = panel; x < dots.width - panel; x++) {
        expect(dots.isInk(x, y), isFalse, reason: 'middle $x $y');
      }
    }
    expect(ink, greaterThan(200));
  }

  testWidgets('choose, type, print', (tester) async {
    final app = await harness.pump(tester, at: Routes.home);
    await tester.tap(find.text('Cable label'));
    await app.settle(tester);
    await tester.enterText(field, 'Router\nPort 1');
    await app.settle(tester, 3);
    await tester.tap(print);
    await app.settle(tester);
    await tester.tap(find.text('Print 1 label'));
    await app.settle(tester, 50);
    final dots = app.printer.prints.single.bitmap;
    expect(dots.width, 320);
    // 6 mm: 76 dots for each half.
    expectHalves(dots, 76, turned: false);
    expect(app.store.labels.value.single.title, 'Router Port 1');
    await app.close(tester);
  });

  testWidgets('an arrow leads back to the start', (tester) async {
    final app = await harness.pump(tester, at: Routes.home);
    for (final open in [find.text('Cable label'), find.text('Show all').last]) {
      await tap(tester, app, open, 12);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await app.settle(tester);
      expect(find.byType(QuickLabel), findsOneWidget);
    }
    await app.close(tester);
  });

  testWidgets('the back can be turned', (tester) async {
    final app = await harness.pump(tester, at: Routes.cable);
    await tap(tester, app, find.text('Phone charger'));
    await tester.scrollUntilVisible(
      find.text('Turn the back'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, app, find.text('Turn the back'));
    expect(
      tester.widget<CableDrawing>(find.byType(CableDrawing)).turnBack,
      isTrue,
    );
    await tester.tap(print);
    await app.settle(tester);
    await tester.tap(find.text('Print 1 label'));
    await app.settle(tester, 50);
    expectHalves(app.printer.prints.single.bitmap, 101, turned: true);
    await app.close(tester);
  });

  testWidgets('a thick cable is refused as a flag, wrapping helps', (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.cable);
    await tap(tester, app, find.text('Power cord'));
    for (var i = 0; i < 3; i++) {
      await tap(tester, app, find.byTooltip('Thicker'));
    }
    await tester.drag(find.byType(ListView), const Offset(0, 2000));
    await app.settle(tester);
    expect(find.textContaining('Too little room'), findsOneWidget);
    await tester.tap(print, warnIfMissed: false);
    await app.settle(tester);
    expect(find.byType(PrintScreen), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Wrap round'));
    await app.settle(tester);
    expect(find.textContaining('Too little room'), findsNothing);
    await app.close(tester);
  });

  testWidgets('the keyboard stays open when the warning comes and goes', (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.cable);
    await tester.showKeyboard(field);
    await app.settle(tester, 3);
    final before = tester.state<EditableTextState>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(before.widget.focusNode.hasFocus, isTrue);
    for (final (text, warns) in [
      ('Living room television and the old video recorder below it', true),
      ('TV', false),
    ]) {
      // As typed on the open keyboard, without touching the field again.
      tester.testTextInput.enterText(text);
      await app.settle(tester, 20);
      expect(
        find.textContaining('very small'),
        warns ? findsOneWidget : findsNothing,
      );
      final now = tester.state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(now, same(before));
      expect(now.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    }
    await app.close(tester);
  });

  testWidgets('a very thick cable: what is typed is what is printed', (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.cable);
    Future<void> show(Finder what, double step) async {
      await tester.scrollUntilVisible(
        what,
        step,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(what);
      await tester.pump();
    }

    // Past 11 mm nothing is left of a flag; the picture stays chosen.
    for (var i = 0; i < 8; i++) {
      await tap(tester, app, find.byTooltip('Thicker'), 1);
    }
    expect(find.text('14'), findsOneWidget);
    await show(find.byType(LabelView), -150);
    await tester.enterText(field, 'Boiler');
    await app.settle(tester, 3);
    expect(
      tester.widget<LabelView>(find.byType(LabelView)).label.title,
      'Boiler',
    );
    expect(tester.widget<KeyButton>(print).onPressed, isNull);
    await show(find.text('Flag'), 150);
    await tap(tester, app, find.text('Wrap round').last);
    await tap(tester, app, print, 12);
    await tester.tap(find.text('Print 1 label'));
    await app.settle(tester, 50);
    final wanted = await tester.runAsync(
      () => harness.renderer().render(
        const CableDesign(
          text: 'Boiler',
          motif: 'cables-network',
          fold: CableFold(style: CableStyle.wrap, thicknessMm: 14),
        ).draw('b'),
      ),
    );
    expect(app.printer.prints.single.bitmap.dots, wanted!.dots);
    expect(app.store.labels.value.single.title, 'Boiler');
    await app.close(tester);
  });

  testWidgets('a saved flag without room can be opened', (tester) async {
    // As the editor leaves it after a change to a shorter roll.
    final label = const CableDesign(
      text: 'Pump',
      motif: 'cables-plug',
      fold: CableFold(thicknessMm: 9),
      media: LabelMedia(widthMm: 14, lengthMm: 50),
    ).draw('a').copyWith(media: const LabelMedia(widthMm: 14, lengthMm: 30));
    for (final (path, screen) in [
      (Routes.home, HomeScreen),
      (Routes.saved, SavedScreen),
    ]) {
      final app = await harness.pump(tester, at: path, labels: [label]);
      expect(find.byType(screen), findsOneWidget);
      final entry = find.byWidgetPredicate(
        (widget) => widget is LabelView && widget.label.id == 'a',
      );
      await tap(tester, app, entry.first, 12);
      expect(tester.takeException(), isNull);
      expect(find.byType(screen), findsNothing);
      await app.close(tester);
    }
  });

  testWidgets('a very short roll does not stop the first screen', (
    tester,
  ) async {
    final app = await harness.pump(
      tester,
      at: Routes.home,
      transport: FakeTransport()
        ..tag = [1, 0x12, 3, 0, 3, 1, 0x12, 0x12, 0x15, 22, 15, 14],
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Cable label'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('says when the letters get too small', (tester) async {
    final app = await harness.pump(tester, at: Routes.cable);
    expect(find.textContaining('very small'), findsNothing);
    await tester.enterText(
      field,
      'Living room television and the old video recorder below it',
    );
    await app.until(tester, find.textContaining('very small'));
    await tester.enterText(field, 'TV');
    await app.settle(tester);
    expect(find.textContaining('very small'), findsNothing);
    await app.close(tester);
  });

  testWidgets('a label for each end, and a row of numbers', (tester) async {
    final label = const CableDesign(
      text: 'Port 1',
      fold: CableFold(otherEnd: 'Desk 1'),
    ).draw('a');
    final app = await harness.openPrint(
      tester,
      label: label,
      transport: FakeTransport(printTime: const Duration(milliseconds: 500)),
    );
    expect(find.text('Print 2 labels'), findsOneWidget);
    await tap(tester, app, find.byTooltip('More copies'));
    await tap(tester, app, find.byType(Switch).first);
    await tester.tap(find.text('Print 4 labels'));
    await app.settle(tester, 120);
    expect(app.printer.prints, hasLength(4));
    final renderer = harness.renderer();
    for (final (index, text) in [
      'Port 1',
      'Desk 1',
      'Port 2',
      'Desk 2',
    ].indexed) {
      final wanted = await tester.runAsync(
        () => renderer.render(CableDesign(text: text).draw('b')),
      );
      expect(app.printer.prints[index].bitmap.dots, wanted!.dots, reason: text);
    }
    await app.close(tester);
  });

  testWidgets('each end counts from its own number, seen before printing', (
    tester,
  ) async {
    List<String> pictures() => [
      for (final view in tester.widgetList<LabelView>(find.byType(LabelView)))
        view.label.title,
    ];
    final label = const CableDesign(
      text: 'Port 1',
      fold: CableFold(otherEnd: 'Panel 13'),
    ).draw('a');
    final app = await harness.openPrint(tester, label: label);
    expect(pictures(), ['Port 1', 'Panel 13']);
    await tap(tester, app, find.byTooltip('More copies'));
    expect(pictures(), ['Port 1', 'Panel 13']);
    await tap(tester, app, find.byType(Switch).first);
    // The first and the last cable of the job.
    expect(pictures(), ['Port 1', 'Panel 13', 'Port 2', 'Panel 14']);
    expect(
      find.text('From “Port 1 · Panel 13” to “Port 2 · Panel 14”'),
      findsOneWidget,
    );
    await tap(tester, app, find.byTooltip('More copies'));
    expect(pictures(), ['Port 1', 'Panel 13', 'Port 3', 'Panel 15']);
    await tap(tester, app, find.byTooltip('Fewer copies'));
    await tap(tester, app, find.text('Print 4 labels'));
    await app.settle(tester, 220);
    final wanted = await tester.runAsync(
      () async => [
        for (final text in ['Port 1', 'Panel 13', 'Port 2', 'Panel 14'])
          (await harness.renderer().render(CableDesign(text: text).draw('b')))
              .dots,
      ],
    );
    expect([for (final p in app.printer.prints) p.bitmap.dots], wanted);
    // The label itself stays as it was.
    expect(app.store.labels.value.single.cable!.otherEnd, 'Panel 13');
    await app.close(tester);
  });

  testWidgets('in Arabic a new picture comes on the right', (tester) async {
    const long = LabelMedia(widthMm: 14, lengthMm: 75);
    final label = const CableDesign(
      text: 'راوتر',
      media: long,
      mirrored: true,
    ).draw('a');
    final app = await harness.pump(
      tester,
      at: Routes.home,
      language: 'ar',
      labels: [label],
    );
    final onLabel = find.byWidgetPredicate(
      (widget) => widget is LabelView && widget.label.id == 'a',
    );
    await tap(tester, app, onLabel.first, 12);
    expect(find.byType(CableScreen), findsOneWidget);
    final plug = harness.motifs.nameOf('cables-plug', 'ar');
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == plug,
      ),
    );
    await app.settle(tester, 3);
    final elements = tester
        .widget<LabelView>(find.byType(LabelView))
        .label
        .elements;
    expect(elements, hasLength(2));
    expect(elements.first.box.x, greaterThan(elements.last.box.x));
    await app.close(tester);
  });

  testWidgets('comes back to this screen, or to the editor when changed', (
    tester,
  ) async {
    final label = const CableDesign(text: 'Dock').draw('a');
    final app = await harness.pump(tester, at: Routes.home, labels: [label]);
    await tester.tap(find.text('Dock').first);
    await app.settle(tester);
    expect(find.byType(CableScreen), findsOneWidget);
    await tester.enterText(field, 'Dock 2');
    await app.settle(tester, 3);
    await tester.tap(find.byTooltip('Design'));
    await app.settle(tester);
    expect(find.byType(EditorScreen), findsOneWidget);
    expect(find.byType(CableScreen), findsNothing);
    expect(app.store.labels.value.single.title, 'Dock 2');
    expect(app.store.labels.value.single.cable, isNotNull);
    await app.close(tester);
  });

  for (final language in ['en', 'de', 'zh', 'hi', 'es', 'ar', 'fr', 'pt']) {
    testWidgets('everything fits in very large letters: $language', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await harness.pump(
        tester,
        at: Routes.cable,
        language: language,
        theme: ThemeMode.dark,
        size: const Size(360, 640),
      );
      final l10n = lookupAppL10n(Locale(language));
      for (final name in [l10n.cablesBothEnds, l10n.cablesWrap]) {
        await tester.scrollUntilVisible(
          find.text(name),
          name == l10n.cablesWrap ? -150 : 150,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(tester, app, find.text(name));
        expect(tester.takeException(), isNull, reason: name);
      }
      await app.close(tester);
    });
  }
}
