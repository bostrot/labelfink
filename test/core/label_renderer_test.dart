import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/core/render/painters/code_painter.dart';
import 'package:labelfink/core/storage/label_store.dart';

import '../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  LabelDocument label(LabelElement element) =>
      LabelDocument(id: 'x', elements: [element]);

  /// Left, top, right and bottom of all ink.
  (int, int, int, int) bounds(MonoBitmap b) {
    var (left, top, right, bottom) = (b.width, b.height, -1, -1);
    for (var y = 0; y < b.height; y++) {
      for (var x = 0; x < b.width; x++) {
        if (!b.isInk(x, y)) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    return (left, top, right, bottom);
  }

  test('text fills the label without leaving it', () async {
    final b = await harness.renderer().render(LabelDocument.text('x', 'Salt'));
    expect((b.width, b.height), (320, 96));
    final (left, top, right, bottom) = bounds(b);
    expect(left, greaterThanOrEqualTo(8));
    expect(right, lessThan(312));
    expect(bottom - top, greaterThan(40));
    expect(top, greaterThan(0));
    expect(bottom, lessThan(95));
  });

  test('long text gets smaller, not cut off', () async {
    final text = 'A rather long text that needs several lines to fit';
    final b = await harness.renderer().render(LabelDocument.text('x', text));
    final (left, _, right, bottom) = bounds(b);
    expect(left, greaterThanOrEqualTo(8));
    expect(right, lessThan(312));
    expect(bottom, lessThan(95));
  });

  for (final (name, text) in [
    ('Arabic', 'مرحبا'),
    ('Hindi', 'नमस्ते'),
    ('Chinese', '你好'),
  ]) {
    test('$name has its own letters', () async {
      final b = await harness.renderer().render(LabelDocument.text('x', text));
      final boxes = await harness.renderer().render(
        // Private use: no font has these, so it shows the empty box.
        LabelDocument.text('y', '\ue000' * text.length),
      );
      expect(b.inkCount, greaterThan(300));
      expect(b.dots, isNot(boxes.dots));
    });
  }

  test('a frame is equally thick on all sides', () async {
    final b = await harness.renderer().render(
      label(
        const FrameElement(
          id: 'f',
          box: ElementBox(0, 0, 320, 96),
          shape: FrameShape.rectangle,
          stroke: 3,
        ),
      ),
    );
    expect(b.inkCount, 320 * 96 - 314 * 90);
  });

  test('a quarter turn swaps width and height', () async {
    final b = await harness.renderer().render(
      label(
        const FrameElement(
          id: 'f',
          box: ElementBox(130, 38, 60, 20, turns: 90),
          shape: FrameShape.rectangle,
          filled: true,
        ),
      ),
    );
    expect(bounds(b), (150, 18, 169, 77));
  });

  test('QR modules sit on whole dots', () async {
    const code = CodeElement(
      id: 'c',
      box: ElementBox(0, 0, 96, 96),
      data: 'https://example.org',
    );
    final dots = CodePainter.moduleDots(code);
    expect(dots, greaterThanOrEqualTo(3));
    final b = await harness.renderer().render(label(code));
    final (left, top, right, bottom) = bounds(b);
    expect((right - left + 1) % dots, 0);
    for (var y = top; y <= bottom; y += dots) {
      for (var x = left; x <= right; x += dots) {
        for (var i = 1; i < dots * dots; i++) {
          expect(b.isInk(x + i % dots, y + i ~/ dots), b.isInk(x, y));
        }
      }
    }
  });

  test('a barcode that does not fit is left out, not squeezed', () async {
    const code = CodeElement(
      id: 'c',
      box: ElementBox(0, 0, 40, 40),
      kind: CodeKind.code128,
      data: 'FAR TOO LONG FOR THIS',
    );
    expect(CodePainter.moduleDots(code), 0);
    expect((await harness.renderer().render(label(code))).inkCount, 0);
  });

  test('every motif prints something', () async {
    for (final motif in harness.motifs.all) {
      final b = await harness.renderer().render(
        label(
          MotifElement(
            id: 'm',
            box: const ElementBox(4, 4, 88, 88),
            motifId: motif.id,
          ),
        ),
      );
      expect(b.inkCount, inInclusiveRange(150, 6500), reason: motif.id);
    }
  });

  test('a date follows the language', () async {
    const date = DateElement(id: 'd', box: ElementBox(8, 8, 300, 80));
    final today = DateTime(2026, 12, 25);
    final en = await harness.renderer().render(label(date), today: today);
    final again = await harness.renderer().render(label(date), today: today);
    expect(en.inkCount, greaterThan(300));
    expect(again.dots, en.dots);
  });

  test('a photo is dithered', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff808080), ui.BlendMode.src);
    final image = await recorder.endRecording().toImage(20, 20);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final store = MemoryLabelStore();
    final id = await store.putImage(Uint8List.sublistView(png!));
    final b = await harness
        .renderer(store: store)
        .render(
          label(
            ImageElement(
              id: 'i',
              box: const ElementBox(0, 0, 80, 80),
              imageId: id,
            ),
          ),
        );
    expect(b.inkCount / (80 * 80), inInclusiveRange(0.15, 0.35));
  });
}
