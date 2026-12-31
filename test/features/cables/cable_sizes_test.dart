import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/model/label_series.dart';
import 'package:labelfink/core/render/label_pages.dart';
import 'package:labelfink/core/storage/label_check.dart';
import 'package:labelfink/design/keys.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/cables/cable_design.dart';
import 'package:labelfink/features/cables/cable_screen.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/print/print_action.dart';
import 'package:labelfink/features/print/print_screen.dart';
import 'package:labelfink/features/several/several_screen.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import '../print/open_print.dart';

/// Where the size of the words and several labels meet labels for cables.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final onLabel = find.byWidgetPredicate(
    (widget) => widget is LabelView && widget.label.id == 'a',
  );
  List<LabelDocument> pictures(WidgetTester tester) => [
    for (final view in tester.widgetList<LabelView>(find.byType(LabelView)))
      view.label,
  ];
  TextElement textOf(LabelDocument label) =>
      label.elements.whereType<TextElement>().first;
  KeyButton key(WidgetTester tester, String text) =>
      tester.widget(find.widgetWithText(KeyButton, text));

  /// A list of cables.
  LabelDocument listOf(CableDesign design, List<String> others) => design
      .draw('a')
      .copyWith(
        series: LabelSeries(on: 'text', others: others, sameSize: true),
      );

  group('in Arabic, after another size, a new picture comes on the right', () {
    for (final before in [false, true]) {
      testWidgets(before ? 'chosen before printing' : 'chosen here', (
        tester,
      ) async {
        final l10n = lookupAppL10n(const Locale('ar'));
        final label = const CableDesign(
          text: 'راوتر',
          media: LabelMedia(widthMm: 14, lengthMm: 75),
          mirrored: true,
          // The print screen can only bring back what was changed there.
          fold: CableFold(otherEnd: 'تلفزيون الغرفة'),
        ).draw('a');
        final app = await harness.pump(
          tester,
          at: Routes.home,
          language: 'ar',
          labels: [label],
        );
        await tap(tester, app, onLabel.first, 12);
        expect(find.byType(CableScreen), findsOneWidget);
        if (before) {
          await tap(tester, app, find.byKey(const ValueKey('cable-print')), 12);
          await tap(tester, app, find.text(l10n.textSame), 12);
          await tester.tap(find.byType(BackButton));
          await app.settle(tester);
          expect(app.store.labels.value.single.series.sameSize, isTrue);
        } else {
          await tester.scrollUntilVisible(
            find.text(l10n.textFixed),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tap(tester, app, find.text(l10n.textFixed), 12);
          await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
          await app.settle(tester);
          expect(textOf(pictures(tester).single).style.autoFit, isFalse);
        }
        final plug = harness.motifs.nameOf('cables-plug', 'ar');
        await tap(
          tester,
          app,
          find.byWidgetPredicate(
            (widget) => widget is Tooltip && widget.message == plug,
          ),
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
        await app.settle(tester);
        final now = pictures(tester).single;
        expect(now.elements, hasLength(2));
        final picture = now.elements.whereType<MotifElement>().single;
        expect(picture.box.x, greaterThan(textOf(now).box.x));
        // What was chosen stays.
        expect(now.series.sameSize, before);
        expect(textOf(now).style.autoFit, before);
        await app.close(tester);
      });
    }
  });

  group('numbers of a pair', () {
    for (final (name, size) in [
      ('the same size', null),
      ('a fixed one', 30.0),
    ]) {
      testWidgets('each end its own, in $name', (tester) async {
        final design = CableDesign(
          text: 'Port 9',
          size: size,
          fold: const CableFold(otherEnd: 'Panel 13'),
        );
        final label = design
            .draw('a')
            .copyWith(series: LabelSeries(sameSize: size == null));
        final app = await harness.openPrint(tester, label: label);
        await tap(tester, app, find.byType(Switch).first);
        await tap(tester, app, find.byTooltip('More copies'));
        await app.settle(tester);
        const words = ['Port 9', 'Panel 13', 'Port 10', 'Panel 14'];
        expect(
          find.text('From “Port 9 · Panel 13” to “Port 10 · Panel 14”'),
          findsOneWidget,
        );
        // The first and the last copy, as they come out.
        final shown = pictures(tester);
        expect([for (final page in shown) page.title], words);
        final sizes = {for (final page in shown) textOf(page).style.size};
        expect(sizes, hasLength(1));
        expect(shown.every((page) => !textOf(page).style.autoFit), isTrue);
        if (size != null) expect(sizes.single, size);

        await tap(tester, app, find.text('Print 4 labels'));
        await app.settle(tester, 220);
        final wanted = await tester.runAsync(
          () async => [
            for (final page in shown)
              (await harness.renderer().render(page)).dots,
          ],
        );
        expect([for (final p in app.printer.prints) p.bitmap.dots], wanted);
        final saved = app.store.labels.value.single;
        expect(labelContent(saved), labelContent(label));
        await app.close(tester);
      });
    }

    test('a list keeps its own words', () {
      final list = listOf(
        const CableDesign(
          text: 'Port 1',
          fold: CableFold(otherEnd: ''),
        ),
        ['Port 5'],
      );
      expect(numbersOf(list), isNull);
      expect(
        [for (final (page, _) in jobParts(list, firstNumber: 7)) page.title],
        ['Port 1', 'Port 1', 'Port 5', 'Port 5'],
      );
    });
  });

  group('a list without room on the cable', () {
    final list = listOf(
      const CableDesign(text: 'Pump', fold: CableFold(thicknessMm: 16)),
      ['Boiler', 'Heater'],
    );

    void expectRefused(TestApp app) {
      expect(find.textContaining('Too little room for text'), findsOneWidget);
      expect(find.textContaining('or use a longer one'), findsOneWidget);
      // No size helps, so nothing about it.
      expect(find.textContaining('do not fit'), findsNothing);
      expect(find.text('Make it fit'), findsNothing);
      expect(app.printer.prints, isEmpty);
    }

    testWidgets('is refused by its screen', (tester) async {
      final app = await harness.pump(tester, at: Routes.home, labels: [list]);
      await tap(tester, app, onLabel.first, 12);
      expect(find.byType(SeveralScreen), findsOneWidget);
      expectRefused(app);
      expect(key(tester, 'Print 3 labels').onPressed, isNull);
      await app.close(tester);
    });

    testWidgets('and before printing, also through the code', (tester) async {
      final app = await harness.openPrint(tester, label: list);
      expectRefused(app);
      expect(key(tester, 'Print 3 labels').onPressed, isNull);
      final ref = tester.element(find.byType(PrintScreen)) as WidgetRef;
      Object? how;
      unawaited(
        printLabel(ref, list).then(
          (done) => how = done,
          onError: (Object problem) => how = problem,
        ),
      );
      await app.settle(tester, 50);
      expect(
        how,
        isA<PrintException>().having(
          (problem) => problem.failure,
          'failure',
          PrintFailure.noRoom,
        ),
      );
      expectRefused(app);
      expect(app.store.labels.value, isEmpty);
      await app.close(tester);
    });
  });

  group('another roll', () {
    test('a fixed size stays, and it is still a cable label', () {
      for (final paper in LabelMedia.presets) {
        for (final motif in [null, 'cables-plug']) {
          final editor = EditorController(
            CableDesign(
              text: 'TV',
              motif: motif,
              size: 24,
              media: const LabelMedia(widthMm: 14, lengthMm: 50),
            ).draw('a').copyWith(series: const LabelSeries(sameSize: true)),
          )..setMedia(paper);
          final design = CableDesign.of(editor.label);
          expect(design?.media, paper, reason: '${paper.lengthMm} mm');
          expect(design?.size, 24);
          expect(editor.label.series.sameSize, isTrue);
          editor.dispose();
        }
      }
    });

    test('a list keeps all its cables and stays on the label', () async {
      final renderer = harness.renderer();
      for (final paper in LabelMedia.presets) {
        for (final size in [null, 24.0]) {
          final list = listOf(
            CableDesign(
              text: 'TV',
              motif: 'cables-plug',
              size: size,
              fold: const CableFold(thicknessMm: 3, otherEnd: 'Wall'),
              media: const LabelMedia(widthMm: 14, lengthMm: 50),
            ),
            ['Router', 'Lamp'],
          );
          final editor = EditorController(list)..setMedia(paper);
          final now = editor.label;
          final why = '${paper.lengthMm} mm, $size';
          expect(now.media, paper, reason: why);
          expect(now.series.others, ['Router', 'Lamp'], reason: why);
          expect(now.cable!.otherEnd, 'Wall', reason: why);
          expect(now.hasRoom, isTrue, reason: why);
          final panel = now.cable!.panelDots(paper);
          for (final element in now.elements) {
            final box = element.box;
            expect(box.x, greaterThanOrEqualTo(0), reason: why);
            expect(box.x + box.width, lessThanOrEqualTo(panel), reason: why);
            expect(box.y, greaterThanOrEqualTo(0), reason: why);
            expect(box.y + box.height, lessThanOrEqualTo(paper.dotsY));
          }
          final pages = await settle(renderer, now);
          expect(pages, hasLength(6), reason: why);
          editor
            ..undo()
            ..dispose();
          expect(labelContent(editor.label), labelContent(list), reason: why);
        }
      }
    });
  });

  test('a chosen size survives every thickness, kind and roll', () {
    for (final paper in LabelMedia.presets) {
      for (var mm = 1.0; mm <= CableFold.thickestMm; mm++) {
        for (final style in CableStyle.values) {
          final fold = CableFold(style: style, thicknessMm: mm);
          final label = const CableDesign(
            text: 'TV',
            motif: 'cables-plug',
          ).copyWith(media: paper, size: () => 24, fold: fold).draw('a');
          final again = CableDesign.of(readLabel(label.toJson()));
          final why = '${paper.lengthMm} mm, $style, $mm mm';
          expect(again?.size, 24, reason: why);
          expect(again?.media, paper, reason: why);
          expect(again?.fold, fold, reason: why);
        }
      }
    }
  });

  testWidgets('a very thick cable and back keeps size and series', (
    tester,
  ) async {
    final label = const CableDesign(
      text: 'Pump',
      motif: 'cables-plug',
      size: 24,
      fold: CableFold(thicknessMm: 8, otherEnd: 'Wall'),
    ).draw('a').copyWith(series: const LabelSeries(smaller: ['Wall']));
    final app = await harness.pump(tester, at: Routes.home, labels: [label]);
    await tap(tester, app, onLabel.first, 12);
    await tester.scrollUntilVisible(
      find.byTooltip('Thicker'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    for (final (tip, room) in [('Thicker', false), ('Thinner', true)]) {
      for (var i = 0; i < 4; i++) {
        await tap(tester, app, find.byTooltip(tip), 2);
      }
      expect(tester.takeException(), isNull);
      expect(
        key(tester, 'Print').onPressed,
        room ? isNotNull : isNull,
        reason: tip,
      );
    }
    await tester.tap(find.byType(BackButton));
    await app.settle(tester);
    expect(labelContent(app.store.labels.value.single), labelContent(label));
    await app.close(tester);
  });

  testWidgets('each cable of a list has the same words at its other end', (
    tester,
  ) async {
    final app = await harness.pump(
      tester,
      at: Routes.home,
      labels: [
        const CableDesign(
          text: 'TV',
          fold: CableFold(otherEnd: 'Cabinet'),
        ).draw('a'),
      ],
    );
    await tap(tester, app, onLabel.first, 12);
    await tap(tester, app, find.byTooltip('Several labels'), 12);
    await tester.enterText(
      find.byKey(const ValueKey('several-words')),
      'TV\nRouter\nPrinter',
    );
    await app.settle(tester, 20);
    await tap(tester, app, find.text('Print 6 labels'), 12);
    await tap(tester, app, find.text('Print 6 labels'));
    await app.settle(tester, 260);
    final saved = app.store.labels.value.single;
    const words = ['TV', 'Cabinet', 'Router', 'Cabinet', 'Printer', 'Cabinet'];
    expect([for (final page in saved.pages) page.title], words);
    expect(saved.series.sameSize, isTrue);
    final wanted = await tester.runAsync(() async {
      final renderer = harness.renderer();
      return [
        for (final page in await settle(renderer, saved))
          (await renderer.render(page.label)).dots,
      ];
    });
    expect([for (final p in app.printer.prints) p.bitmap.dots], wanted);
    await app.close(tester);
  });
}
