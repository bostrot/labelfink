import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../model/label_element.dart';
import '../label_renderer.dart';

/// Frames and dividers, all from whole dots where a line is straight.
class FramePainter implements ElementPainter<FrameElement> {
  const FramePainter();

  /// Shapes that run from left to right instead of around something.
  static bool isDivider(FrameShape shape) => switch (shape) {
    FrameShape.line ||
    FrameShape.dashedLine ||
    FrameShape.dottedLine ||
    FrameShape.doubleLine ||
    FrameShape.wave ||
    FrameShape.zigzag => true,
    _ => false,
  };

  /// Shapes with an inside that can be black.
  static bool canFill(FrameShape shape) => switch (shape) {
    FrameShape.rectangle ||
    FrameShape.rounded ||
    FrameShape.ellipse ||
    FrameShape.ticket ||
    FrameShape.stamp ||
    FrameShape.tag => true,
    _ => false,
  };

  @override
  Future<void> paint(
    ui.Canvas canvas,
    FrameElement element,
    RenderContext context,
  ) async => draw(canvas, element);

  /// Also draws the small pictures on the keys, there in [color].
  static void draw(
    ui.Canvas canvas,
    FrameElement element, {
    ui.Color color = inkColor,
  }) {
    final size = ui.Size(element.box.width, element.box.height);
    if (size.isEmpty) return;
    // Whole dots inside the box, so that the line is equally thick all round.
    final stroke = element.stroke.roundToDouble().clamp(1.0, 48.0);
    final filled = element.filled && canFill(element.shape);
    final fill = ui.Paint()..color = color;
    final line = ui.Paint()
      ..color = color
      ..strokeWidth = stroke
      ..style = filled ? ui.PaintingStyle.fill : ui.PaintingStyle.stroke;
    final all = ui.Offset.zero & size;
    final inner = _inset(all, filled ? 0 : stroke / 2);
    switch (element.shape) {
      case FrameShape.rectangle:
        canvas.drawRect(inner, line);
      case FrameShape.rounded:
        canvas.drawRRect(
          ui.RRect.fromRectAndRadius(inner, ui.Radius.circular(element.radius)),
          line,
        );
      case FrameShape.ellipse:
        canvas.drawOval(inner, line);
      case FrameShape.doubleFrame:
        _double(canvas, all, stroke, element.radius, line);
      case FrameShape.dashedFrame:
        _dashedFrame(canvas, all, stroke, fill);
      case FrameShape.ticket:
        canvas.drawPath(_ticket(inner), line);
      case FrameShape.stamp:
        canvas.drawPath(_stamp(inner, filled ? 2 : stroke), line);
      case FrameShape.corners:
        _corners(canvas, all, stroke, fill);
      case FrameShape.tag:
        canvas.drawPath(_tag(inner, stroke), line);
      case FrameShape.line:
        final top = ((size.height - stroke) / 2).roundToDouble();
        canvas.drawRect(ui.Rect.fromLTWH(0, top, size.width, stroke), fill);
      case FrameShape.dashedLine:
        final top = ((size.height - stroke) / 2).roundToDouble();
        for (final (start, length) in _dashes(size.width, stroke)) {
          canvas.drawRect(ui.Rect.fromLTWH(start, top, length, stroke), fill);
        }
      case FrameShape.dottedLine:
        _dots(canvas, size, stroke + _even(stroke), fill);
      case FrameShape.doubleLine:
        final gap = stroke + _even(stroke);
        final top = ((size.height - 2 * stroke - gap) / 2).roundToDouble();
        for (final y in [top, top + stroke + gap]) {
          canvas.drawRect(ui.Rect.fromLTWH(0, y, size.width, stroke), fill);
        }
      case FrameShape.wave:
        canvas
          ..save()
          ..clipRect(all)
          ..drawPath(_wave(size, stroke), line)
          ..restore();
      case FrameShape.zigzag:
        canvas
          ..save()
          ..clipRect(all)
          ..drawPath(
            _zigzag(size, stroke),
            line..strokeJoin = ui.StrokeJoin.miter,
          )
          ..restore();
    }
  }

  /// What makes [stroke] larger and even, so it sits in the exact middle.
  static double _even(double stroke) => stroke % 2 == 0 ? 2 : 1;

  static ui.Rect _inset(ui.Rect rect, double by) =>
      rect.deflate(math.min(by, math.max(0.0, rect.shortestSide / 2 - 0.5)));

  static void _double(
    ui.Canvas canvas,
    ui.Rect all,
    double stroke,
    double radius,
    ui.Paint line,
  ) {
    final thin = stroke <= 2 ? stroke : (stroke / 2).roundToDouble();
    final gap = math.max(3.0, stroke);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        _inset(all, stroke / 2),
        ui.Radius.circular(radius),
      ),
      line,
    );
    final depth = stroke + gap + thin / 2;
    if (all.shortestSide < 2 * (depth + thin)) return;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        all.deflate(depth),
        ui.Radius.circular(math.max(0.0, radius - depth + stroke / 2)),
      ),
      ui.Paint()
        ..color = line.color
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = thin,
    );
  }

  /// Starts and lengths of dashes that begin and end with a whole one.
  static Iterable<(double, double)> _dashes(
    double length,
    double stroke,
  ) sync* {
    final dash = math.max(6.0, stroke * 3);
    final gap = math.max(4.0, stroke * 1.5).roundToDouble();
    final count = math.max(1, ((length + gap) / (dash + gap)).round());
    if (count == 1) {
      yield (0, length);
      return;
    }
    // The gaps stay equal; the dashes share what is left over.
    final share = (length - gap * (count - 1)) / count;
    for (var i = 0; i < count; i++) {
      final start = (i * (share + gap)).roundToDouble();
      final end = (i * (share + gap) + share).roundToDouble();
      yield (start, end - start);
    }
  }

  static void _dashedFrame(
    ui.Canvas canvas,
    ui.Rect all,
    double stroke,
    ui.Paint fill,
  ) {
    for (final (start, length) in _dashes(all.width, stroke)) {
      canvas
        ..drawRect(ui.Rect.fromLTWH(start, 0, length, stroke), fill)
        ..drawRect(
          ui.Rect.fromLTWH(start, all.height - stroke, length, stroke),
          fill,
        );
    }
    for (final (start, length) in _dashes(all.height, stroke)) {
      canvas
        ..drawRect(ui.Rect.fromLTWH(0, start, stroke, length), fill)
        ..drawRect(
          ui.Rect.fromLTWH(all.width - stroke, start, stroke, length),
          fill,
        );
    }
  }

  static void _corners(
    ui.Canvas canvas,
    ui.Rect all,
    double stroke,
    ui.Paint fill,
  ) {
    final arm = math.min(
      math.max(stroke * 2, all.shortestSide * 0.28).roundToDouble(),
      (all.shortestSide / 2).ceilToDouble(),
    );
    for (final right in [false, true]) {
      for (final bottom in [false, true]) {
        final y = bottom ? all.height - stroke : 0.0;
        final x = right ? all.width - stroke : 0.0;
        canvas
          ..drawRect(
            ui.Rect.fromLTWH(right ? all.width - arm : 0, y, arm, stroke),
            fill,
          )
          ..drawRect(
            ui.Rect.fromLTWH(x, bottom ? all.height - arm : 0, stroke, arm),
            fill,
          );
      }
    }
  }

  static ui.Path _ticket(ui.Rect r) {
    final bite = math.min(16.0, r.shortestSide * 0.22);
    final curve = ui.Radius.circular(bite);
    return ui.Path()
      ..moveTo(r.left + bite, r.top)
      ..lineTo(r.right - bite, r.top)
      ..arcToPoint(
        ui.Offset(r.right, r.top + bite),
        radius: curve,
        clockwise: false,
      )
      ..lineTo(r.right, r.bottom - bite)
      ..arcToPoint(
        ui.Offset(r.right - bite, r.bottom),
        radius: curve,
        clockwise: false,
      )
      ..lineTo(r.left + bite, r.bottom)
      ..arcToPoint(
        ui.Offset(r.left, r.bottom - bite),
        radius: curve,
        clockwise: false,
      )
      ..lineTo(r.left, r.top + bite)
      ..arcToPoint(
        ui.Offset(r.left + bite, r.top),
        radius: curve,
        clockwise: false,
      )
      ..close();
  }

  /// Round bites at equal distances on all four sides.
  static ui.Path _stamp(ui.Rect r, double stroke) {
    final bite = stroke / 2 + 3;
    final path = ui.Path()..moveTo(r.left, r.top);
    void side(ui.Offset from, ui.Offset to) {
      final length = (to - from).distance;
      final way = (to - from) / length;
      final count = math.max(1, (length / (bite * 3.2)).floor());
      final step = length / count;
      for (var i = 0; i < count; i++) {
        final middle = from + way * (step * (i + 0.5));
        final start = middle - way * bite;
        final end = middle + way * bite;
        path
          ..lineTo(start.dx, start.dy)
          ..arcToPoint(end, radius: ui.Radius.circular(bite), clockwise: false);
      }
      path.lineTo(to.dx, to.dy);
    }

    if (r.shortestSide < bite * 3) return path..addRect(r);
    side(r.topLeft, r.topRight);
    side(r.topRight, r.bottomRight);
    side(r.bottomRight, r.bottomLeft);
    side(r.bottomLeft, r.topLeft);
    return path..close();
  }

  /// The hole is at the left, like the string of a price tag.
  static ui.Path _tag(ui.Rect r, double stroke) {
    final cut = math.min(r.height * 0.32, r.width * 0.32);
    const corner = ui.Radius.circular(6);
    final hole = math.min(6.0, r.height * 0.12);
    return ui.Path()
      ..fillType = ui.PathFillType.evenOdd
      ..moveTo(r.left + cut, r.top)
      ..lineTo(r.right - corner.x, r.top)
      ..arcToPoint(ui.Offset(r.right, r.top + corner.y), radius: corner)
      ..lineTo(r.right, r.bottom - corner.y)
      ..arcToPoint(ui.Offset(r.right - corner.x, r.bottom), radius: corner)
      ..lineTo(r.left + cut, r.bottom)
      ..lineTo(r.left, r.bottom - cut)
      ..lineTo(r.left, r.top + cut)
      ..close()
      ..addOval(
        ui.Rect.fromCircle(
          center: ui.Offset(
            r.left + math.max(cut * 0.75, hole + stroke + 2),
            r.center.dy,
          ),
          radius: hole,
        ),
      );
  }

  static void _dots(ui.Canvas canvas, ui.Size size, double dot, ui.Paint fill) {
    final top = ((size.height - dot) / 2).roundToDouble();
    final count = math.max(1, ((size.width + dot) / (dot * 2)).floor());
    final step = count == 1 ? 0.0 : (size.width - dot) / (count - 1);
    for (var i = 0; i < count; i++) {
      canvas.drawOval(
        ui.Rect.fromLTWH((i * step).roundToDouble(), top, dot, dot),
        fill,
      );
    }
  }

  /// Height above the middle and number of half waves for this box.
  static (double, int) _swing(ui.Size size, double stroke) {
    final height = math.max(1.0, (size.height - stroke) / 2);
    final half = math.max(height * 2.2, stroke * 2.5);
    return (height, math.max(2, (size.width / half).round()));
  }

  static ui.Path _wave(ui.Size size, double stroke) {
    final (height, count) = _swing(size, stroke);
    final path = ui.Path()..moveTo(0, size.height / 2);
    for (var x = 1.0; x <= size.width; x++) {
      path.lineTo(
        x,
        size.height / 2 - math.sin(x / size.width * count * math.pi) * height,
      );
    }
    return path;
  }

  static ui.Path _zigzag(ui.Size size, double stroke) {
    // Sharp points reach further than the line is thick.
    final (height, count) = _swing(
      ui.Size(size.width, math.max(2, size.height - stroke * 0.5)),
      stroke,
    );
    final path = ui.Path()..moveTo(0, size.height / 2 + height);
    for (var i = 1; i <= count; i++) {
      path.lineTo(
        size.width * i / count,
        size.height / 2 + (i.isOdd ? -height : height),
      );
    }
    return path;
  }
}
