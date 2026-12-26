import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/frame_painter.dart';
import '../../../../design/colors.dart';

/// A key with a small picture of the frame, drawn like the real one.
class FrameKey extends StatelessWidget {
  const FrameKey({
    required this.shape,
    required this.name,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final FrameShape shape;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: name,
        child: Material(
          color: selected ? colors.ink : colors.sheet,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Corner.key),
            side: BorderSide(
              color: selected ? colors.ink : colors.line,
              width: 1.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(Gap.m),
              child: CustomPaint(
                size: const Size(48, 24),
                painter: _Picture(shape, selected ? colors.liner : colors.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Picture extends CustomPainter {
  const _Picture(this.shape, this.color);

  final FrameShape shape;
  final Color color;

  /// Dots per pixel of the picture.
  static const double _scale = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final flat = FramePainter.isDivider(shape);
    final height = flat ? 12.0 : size.height * _scale;
    canvas
      ..save()
      ..scale(1 / _scale)
      ..translate(0, (size.height * _scale - height) / 2);
    FramePainter.draw(
      canvas,
      FrameElement(
        id: '',
        box: ElementBox(0, 0, size.width * _scale, height),
        shape: shape,
        stroke: 3,
        radius: 10,
      ),
      color: color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Picture old) => old.shape != shape || old.color != color;
}
