import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../core/render/in_sight.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_media.dart';
import '../../core/render/label_renderer.dart';

/// The whole label as a PNG: the printed dots, enlarged so they stay sharp in
/// a chat, on white with the strips the print head does not reach.
Future<Uint8List> labelPicture(
  LabelRenderer renderer,
  LabelDocument label, {
  int scale = 4,
}) async {
  final bitmap = await renderer.render(label);
  final dots = await bitmap.toImage(ink: inkColor);
  final edge = ((label.media.widthMm - LabelMedia.headMm) / 2).clamp(0, 50);
  final strip = (edge * LabelMedia.dotsPerMm).round();
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(paperColor, ui.BlendMode.src)
    ..scale(scale.toDouble())
    ..drawImage(
      dots,
      ui.Offset(0, strip.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.none,
    );
  final picture = recorder.endRecording();
  await inSight();
  final image = await picture.toImage(
    bitmap.width * scale,
    (bitmap.height + 2 * strip) * scale,
  );
  picture.dispose();
  dots.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}
