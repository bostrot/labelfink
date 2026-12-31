import 'dart:typed_data';
import 'dart:ui' as ui;

import 'in_sight.dart';
import '../catalog/font_catalog.dart';
import '../catalog/motif_catalog.dart';
import '../model/label_document.dart';
import '../model/label_element.dart';
import 'label_pages.dart';
import 'mono_bitmap.dart';
import 'painters/code_painter.dart';
import 'painters/frame_painter.dart';
import 'painters/image_painter.dart';
import 'painters/motif_painter.dart';
import 'painters/text_painter.dart';

/// Turns a label into black dots. Every preview, thumbnail and print goes
/// through this one interface.
abstract interface class LabelRenderer {
  /// The result is [LabelMedia.dotsX] by [LabelMedia.dotsY] dots.
  Future<MonoBitmap> render(LabelDocument label, {DateTime? today});

  /// How a text or a date sits in its box; null for everything else. On a
  /// cable label words never break.
  Future<TextFit?> fit(LabelElement element, {bool onCable = false});

  /// Gets [texts] ready for [fit]: a long list takes much less time then.
  Future<void> prepare(Iterable<TextElement> texts, {bool onCable = false});

  /// How high the capitals are, for font size 1.
  Future<double> capital(InkTextStyle style);
}

/// How words sit in their box.
class TextFit {
  const TextFit(
    this.size, {
    required this.whole,
    this.broken = false,
    this.lines = 0,
    this.up = 0,
    this.down = 0,
    this.space = 0,
  });

  /// The font size in dots they get.
  final double size;

  /// Nothing sticks out of the box.
  final bool whole;

  /// A word goes on in the next line.
  final bool broken;
  final int lines;

  /// How far the ink reaches above and below the base line of the first line,
  /// in dots.
  final int up;
  final int down;

  /// The height there is for it.
  final double space;
}

/// What the painters may use.
class RenderContext {
  const RenderContext({
    required this.fonts,
    required this.motifs,
    required this.readImage,
    required this.today,
    required this.locale,
    this.wholeWords = false,
  });

  final FontCatalog fonts;
  final MotifCatalog motifs;
  final Future<Uint8List?> Function(String imageId) readImage;
  final DateTime today;
  final String locale;

  /// Never breaks inside a word: it gets smaller, and is cut off when that is
  /// not enough. For the narrow parts of a cable label.
  final bool wholeWords;
}

const ui.Color inkColor = ui.Color(0xff000000);
const ui.Color paperColor = ui.Color(0xffffffff);

/// Draws one type of element. The canvas is already moved and turned, so the
/// element fills (0, 0) to its box size; one unit is one printer dot. Draw
/// only [inkColor] and [paperColor].
abstract interface class ElementPainter<T extends LabelElement> {
  Future<void> paint(ui.Canvas canvas, T element, RenderContext context);
}

class InkLabelRenderer implements LabelRenderer {
  const InkLabelRenderer({
    required this.fonts,
    required this.motifs,
    required this.readImage,
    this.locale = 'en',
  });

  final FontCatalog fonts;
  final MotifCatalog motifs;
  final Future<Uint8List?> Function(String imageId) readImage;
  final String locale;

  /// A dot is black when at least this much of it is covered.
  static const double inkThreshold = 0.45;

  RenderContext _context(DateTime? today, {required bool wholeWords}) =>
      RenderContext(
        fonts: fonts,
        motifs: motifs,
        readImage: readImage,
        today: today ?? DateTime.now(),
        locale: locale,
        wholeWords: wholeWords,
      );

  @override
  Future<TextFit?> fit(LabelElement element, {bool onCable = false}) async {
    final context = _context(null, wholeWords: onCable);
    return switch (element) {
      TextElement() => InkTextPainter.fit(element, context),
      DateElement() => InkDatePainter.fit(element, context),
      _ => null,
    };
  }

  @override
  Future<void> prepare(Iterable<TextElement> texts, {bool onCable = false}) =>
      measureWords(texts, _context(null, wholeWords: onCable));

  @override
  Future<double> capital(InkTextStyle style) =>
      capitalOf(style, _context(null, wholeWords: false));

  @override
  Future<MonoBitmap> render(LabelDocument label, {DateTime? today}) async {
    if (needsOthers(label)) {
      final page = (await settle(this, label)).first;
      return render(page.label, today: today);
    }
    final width = label.media.dotsX;
    final height = label.media.dotsY;
    final context = _context(today, wholeWords: label.cable != null);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..drawColor(paperColor, ui.BlendMode.src);
    for (final element in label.elements) {
      final box = element.box;
      canvas.save();
      canvas.translate(box.centerX, box.centerY);
      canvas.rotate(box.turns * 3.141592653589793 / 180);
      canvas.translate(-box.width / 2, -box.height / 2);
      await switch (element) {
        TextElement() => const InkTextPainter().paint(canvas, element, context),
        DateElement() => const InkDatePainter().paint(canvas, element, context),
        MotifElement() => const MotifPainter().paint(canvas, element, context),
        ImageElement() => const ImagePainter().paint(canvas, element, context),
        CodeElement() => const CodePainter().paint(canvas, element, context),
        FrameElement() => const FramePainter().paint(canvas, element, context),
      };
      canvas.restore();
    }
    final picture = recorder.endRecording();
    await inSight();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final data = await image.toByteData();
    image.dispose();
    final bitmap = MonoBitmap(width, height);
    final limit = (1 - inkThreshold) * 255;
    for (var i = 0; i < width * height; i++) {
      if (data!.getUint8(i * 4) < limit) bitmap.dots[i] = 1;
    }
    return label.cable?.arrange(bitmap, label.media) ?? bitmap;
  }
}
