import 'dart:ui' as ui;

import '../../model/label_element.dart';
import '../label_renderer.dart';

class MotifPainter implements ElementPainter<MotifElement> {
  const MotifPainter();

  @override
  Future<void> paint(
    ui.Canvas canvas,
    MotifElement element,
    RenderContext context,
  ) async => context.motifs[element.motifId]?.paint(
    canvas,
    ui.Size(element.box.width, element.box.height),
    inkColor,
  );
}
