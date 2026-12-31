import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/core/catalog/font_catalog.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/label_renderer.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/design/theme.dart';
import 'package:labelfink/features/editor/editor_controller.dart';
import 'package:labelfink/features/editor/geometry.dart';
import 'package:labelfink/features/editor/label_canvas.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

class _Counting implements LabelRenderer {
  _Counting(this._real);

  final LabelRenderer _real;
  final List<int> elements = [];
  int running = 0;

  @override
  Future<TextFit?> fit(LabelElement element, {bool onCable = false}) =>
      _real.fit(element, onCable: onCable);

  @override
  Future<void> prepare(Iterable<TextElement> texts, {bool onCable = false}) =>
      _real.prepare(texts, onCable: onCable);

  @override
  Future<double> capital(InkTextStyle style) => _real.capital(style);

  @override
  Future<MonoBitmap> render(LabelDocument label, {DateTime? today}) async {
    elements.add(label.elements.length);
    running++;
    try {
      return await _real.render(label, today: today);
    } finally {
      running--;
    }
  }
}

void main() {
  late final Harness harness;
  late _Counting renderer;
  late EditorController editor;
  setUpAll(() async => harness = await Harness.load());

  Future<void> settle(WidgetTester tester, [int rounds = 6]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Until nothing has been drawn for a while, however slow the computer is.
  Future<void> drawn(WidgetTester tester) async {
    for (var quiet = 0, round = 0; quiet < 8 && round < 3000; round++) {
      final before = renderer.elements.length;
      await settle(tester, 1);
      final still = renderer.running == 0 && renderer.elements.length == before;
      quiet = still ? quiet + 1 : 0;
    }
  }

  Future<void> show(
    WidgetTester tester,
    List<LabelElement> elements, {
    String language = 'en',
  }) async {
    editor = EditorController(LabelDocument(id: 'x', elements: elements));
    addTearDown(() => editor.dispose());
    final fonts = FontCatalog(rootBundle, harness.fonts.everything);
    renderer = _Counting(
      InkLabelRenderer(
        fonts: fonts,
        motifs: harness.motifs,
        readImage: (_) async => null,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          motifCatalogProvider.overrideWithValue(harness.motifs),
          rendererProvider.overrideWithValue(renderer),
        ],
        child: MaterialApp(
          theme: finkTheme(Brightness.light),
          locale: Locale(language),
          localizationsDelegates: const [
            AppL10n.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: appLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                height: 400,
                child: LabelCanvas(controller: editor),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  double scale(WidgetTester tester) =>
      tester.getSize(find.byType(LabelView)).width / editor.label.media.dotsX;

  /// A point on the label, given in dots.
  Offset at(WidgetTester tester, double x, double y) {
    final paper = tester.getRect(find.byType(LabelView));
    final media = editor.label.media;
    final edge =
        (media.widthMm - LabelMedia.headMm) / 2 * paper.width / media.lengthMm;
    return paper.topLeft + Offset(x, y) * scale(tester) + Offset(0, edge);
  }

  /// Drags by dots; the first bit only wakes the gesture up.
  Future<void> drag(WidgetTester tester, Offset from, Offset dots) async {
    final finger = await tester.startGesture(from);
    await finger.moveBy(const Offset(11, 0));
    await tester.pump();
    final way = dots * scale(tester);
    for (var i = 0; i < 4; i++) {
      await finger.moveBy(way / 4);
      await tester.pump();
    }
    await finger.up();
    await settle(tester);
  }

  TextElement text(String id, ElementBox box) =>
      TextElement(id: id, box: box, text: id);
  ElementBox box([String? id]) => editor.label.elements
      .firstWhere((e) => e.id == (id ?? editor.selectedId))
      .box;

  testWidgets('one finger moves, on whole dots, as one step', (tester) async {
    await show(tester, [text('a', const ElementBox(20, 10, 60, 30))]);
    await drag(tester, at(tester, 50, 25), const Offset(150, 24));
    expect(box().x, closeTo(170, 1));
    expect(box().y, closeTo(34, 5));
    expect(box().x, box().x.roundToDouble());
    editor.undo();
    expect(box(), const ElementBox(20, 10, 60, 30));
    expect(editor.canUndo, isFalse);
  });

  testWidgets('snaps to the middle and stays on the label', (tester) async {
    await show(tester, [text('a', const ElementBox(20, 10, 60, 30))]);
    await drag(tester, at(tester, 50, 25), const Offset(107, 20));
    expect(box(), const ElementBox(130, 33, 60, 30));
    await drag(tester, at(tester, 160, 48), const Offset(400, 300));
    expect(box(), const ElementBox(260, 66, 60, 30));
  });

  testWidgets('the corner sizes, the other corner turns', (tester) async {
    await show(tester, [text('a', const ElementBox(100, 30, 60, 30))]);
    final s = scale(tester);
    await drag(
      tester,
      at(tester, 160, 60) + const Offset(8, 8),
      const Offset(40, 20),
    );
    expect(box().x, 100);
    expect(box().width, closeTo(100, 2));
    expect(box().height, closeTo(50, 5));
    editor.undo();

    final middle = at(tester, 130, 45);
    final knob = at(tester, 160, 30) + const Offset(8, -8);
    final finger = await tester.startGesture(knob);
    await finger.moveBy(const Offset(11, 0));
    await tester.pump();
    await finger.moveTo(middle + Offset(0, 60 * s));
    await tester.pump();
    await finger.up();
    await settle(tester);
    expect(box().turns % 15, 0);
    expect(box().turns, inInclusiveRange(90, 135));
    expect(editor.fit(editor.selected!), isNot(Fit.outside));
  });

  testWidgets('a tap goes through a stack', (tester) async {
    await show(tester, [
      const FrameElement(id: 'f', box: ElementBox(8, 4, 304, 88)),
      const MotifElement(
        id: 'low',
        box: ElementBox(100, 20, 80, 50),
        motifId: 'kitchen-pot',
      ),
      const MotifElement(
        id: 'high',
        box: ElementBox(110, 20, 80, 50),
        motifId: 'kitchen-pot',
      ),
    ]);
    editor.select(null);
    final seen = <String?>[];
    for (var i = 0; i < 4; i++) {
      await tester.tapAt(at(tester, 145, 45));
      await tester.pump();
      seen.add(editor.selectedId);
    }
    expect(seen, ['high', 'low', 'f', 'high']);
    await tester.tapAt(at(tester, 160, -60));
    await tester.pump();
    expect(editor.selected, isNull);
  });

  testWidgets('a tap on the selected text is for typing', (tester) async {
    await show(tester, [
      const FrameElement(id: 'f', box: ElementBox(8, 4, 304, 88)),
      text('a', const ElementBox(20, 20, 80, 50)),
      text('b', const ElementBox(120, 20, 80, 50)),
    ]);
    await tester.tapAt(at(tester, 60, 45));
    await tester.pump();
    expect(editor.selectedId, 'a');
    expect(editor.wantsToType, isFalse);
    await tester.tapAt(at(tester, 60, 45));
    await tester.pump();
    expect(editor.selectedId, 'a');
    expect(editor.wantsToType, isTrue);
    // Close to it, but on something else.
    await tester.tapAt(at(tester, 104, 45));
    await tester.pump();
    expect(editor.selectedId, 'f');
    expect(editor.wantsToType, isFalse);
  });

  testWidgets('two fingers zoom, one moves the view', (tester) async {
    await show(tester, [text('a', const ElementBox(20, 10, 60, 30))]);
    editor.select(null);
    final before = editor.label;
    final width = tester.getSize(find.byType(LabelView)).width;
    final middle = at(tester, 160, 48);
    final one = await tester.startGesture(middle - const Offset(30, 0));
    final two = await tester.startGesture(middle + const Offset(30, 0));
    await one.moveBy(const Offset(-20, 0));
    await two.moveBy(const Offset(20, 0));
    await tester.pump();
    await one.moveBy(const Offset(-40, 0));
    await two.moveBy(const Offset(40, 0));
    await tester.pump();
    await one.up();
    // The finger that stays must not grab anything.
    await two.moveBy(const Offset(-60, 0));
    await two.up();
    await settle(tester);
    expect(
      tester.getSize(find.byType(LabelView)).width,
      greaterThan(width * 1.5),
    );
    expect(editor.label, same(before));

    await tester.tap(find.byTooltip('Show the whole label'));
    await tester.pump();
    expect(tester.getSize(find.byType(LabelView)).width, width);
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    expect(
      tester.getSize(find.byType(LabelView)).width,
      closeTo(width * 1.5, 1),
    );
  });

  testWidgets('moves exactly when zoomed in', (tester) async {
    await show(tester, [text('a', const ElementBox(130, 33, 60, 30))]);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
    }
    await drag(tester, at(tester, 160, 48), const Offset(13, -9));
    expect(box(), const ElementBox(143, 24, 60, 30));
  });

  testWidgets('a drag draws only what is in hand', (tester) async {
    await show(tester, [
      for (var i = 0; i < 20; i++)
        text('t$i', ElementBox(10.0 + i % 5 * 60, 2.0 + i ~/ 5 * 23, 56, 21)),
    ]);
    await drawn(tester);
    editor.select('t7');
    await drawn(tester);
    final finger = await tester.startGesture(at(tester, 150, 35));
    await finger.moveBy(const Offset(11, 0));
    await drawn(tester);
    renderer.elements.clear();
    for (var i = 0; i < 20; i++) {
      await finger.moveBy(const Offset(2, 1));
      await settle(tester, 1);
    }
    // At most a few times near the rim, and never the whole label.
    expect(renderer.elements.where((count) => count > 2), isEmpty);
    expect(renderer.elements.length, lessThan(10));
    renderer.elements.clear();
    await finger.up();
    await drawn(tester);
    expect(renderer.elements, [20]);
  });

  testWidgets('looks the same in hand as printed', (tester) async {
    await show(tester, const [
      FrameElement(id: 'f', box: ElementBox(60, 10, 200, 70), filled: true),
      TextElement(
        id: 'w',
        box: ElementBox(80, 20, 120, 40),
        text: 'Salt',
        style: InkTextStyle(invert: true),
      ),
      MotifElement(
        id: 'm',
        box: ElementBox(170, 20, 60, 60),
        motifId: 'spices-chilli',
      ),
    ]);
    Future<Uint8List> look() async => (await tester.runAsync(() async {
      final paper = tester.renderObject<RenderRepaintBoundary>(
        find
            .ancestor(
              of: find.byType(LabelView),
              matching: find.byType(RepaintBoundary),
            )
            .first,
      );
      final image = await paper.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
    editor.select('w');
    await settle(tester);
    final finger = await tester.startGesture(at(tester, 100, 40));
    await finger.moveBy(const Offset(11, 0));
    await settle(tester);
    await finger.moveBy(const Offset(26, 13));
    await drawn(tester);
    final moving = await look();
    await finger.up();
    await drawn(tester);
    final still = await look();
    var different = 0;
    for (var i = 0; i < still.length; i++) {
      if ((still[i] - moving[i]).abs() > 24) different++;
    }
    expect(different / still.length, lessThan(0.004));
  });

  testWidgets('screen readers get names, places and actions', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester, [
      const FrameElement(id: 'f', box: ElementBox(8, 4, 304, 88)),
      text('Salt', const ElementBox(80, 24, 80, 40)),
    ]);
    final node = tester.getSemantics(
      find.byKey(const ValueKey('element-Salt')),
    );
    expect(node.label, 'Text, Salt');
    expect(node.value, startsWith('10.0 mm from the left, 3.0 mm from'));
    final data = node.getSemanticsData();
    expect(data.customSemanticsActionIds, hasLength(8));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    tester.semantics.tap(find.semantics.byLabel('Frame'));
    expect(editor.selectedId, 'f');
    handle.dispose();
  });

  testWidgets('left stays left in Arabic', (tester) async {
    await show(tester, [
      text('a', const ElementBox(20, 10, 60, 30)),
    ], language: 'ar');
    await drag(tester, at(tester, 50, 25), const Offset(60, 0));
    expect(box().x, closeTo(80, 1));
  });
}
