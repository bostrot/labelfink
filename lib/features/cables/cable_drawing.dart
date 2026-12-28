import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../design/colors.dart';
import '../../l10n/l10n.dart';

/// What the drawing shows.
enum CableWay { flag, tail, wrap }

/// How to stick the label on, in two steps: how it goes on the cable, and
/// what it looks like then.
class CableDrawing extends StatelessWidget {
  const CableDrawing({required this.way, this.turnBack = false, super.key});

  final CableWay way;
  final bool turnBack;

  static String words(AppL10n l10n, CableWay way) => switch (way) {
    CableWay.flag => l10n.cablesFlagHow,
    CableWay.tail => l10n.cablesTailHow,
    CableWay.wrap => l10n.cablesWrapHow,
  };

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: words(context.l10n, way),
    child: AspectRatio(
      aspectRatio: 300 / 110,
      child: CustomPaint(
        painter: _CablePainter(
          way,
          turnBack,
          context.colors,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    ),
  );
}

/// Drawn on a field of 300 by 110.
class _CablePainter extends CustomPainter {
  const _CablePainter(
    this.way,
    this.turnBack,
    this.colors, {
    required this.rtl,
  });

  final CableWay way;
  final bool turnBack;
  final FinkColors colors;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 300, size.height / 110);
    // The first step is where reading begins.
    final (first, second) = rtl ? (170.0, 0.0) : (0.0, 170.0);
    canvas
      ..save()
      ..translate(first, 0);
    _open(canvas);
    canvas
      ..restore()
      ..save()
      ..translate(second, 0);
    _done(canvas);
    canvas.restore();
    _arrow(canvas);
  }

  void _arrow(Canvas canvas) {
    final way = rtl ? -1.0 : 1.0;
    final paint = Paint()
      ..color = colors.inkSoft
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(150 - 9 * way, 55)
        ..lineTo(150 + 9 * way, 55)
        ..moveTo(150 + 3 * way, 49)
        ..lineTo(150 + 9 * way, 55)
        ..lineTo(150 + 3 * way, 61),
      paint,
    );
  }

  void _cable(Canvas canvas, double x) => canvas.drawRect(
    Rect.fromLTWH(x - 5, 2, 10, 106),
    Paint()..color = colors.inkSoft,
  );

  void _paper(Canvas canvas, Rect rect, {double round = 4}) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(round));
    canvas
      ..drawRRect(shape, Paint()..color = colors.paper)
      ..drawRRect(
        shape,
        Paint()
          ..color = colors.inkSoft
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
  }

  /// A big A stands for the words: it shows which way is up.
  void _letter(Canvas canvas, Offset at, {double turns = 0, double size = 9}) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(turns * 2 * math.pi)
      ..drawPath(
        Path()
          ..moveTo(-size * 0.7, size)
          ..lineTo(0, -size)
          ..lineTo(size * 0.7, size)
          ..moveTo(-size * 0.42, size * 0.35)
          ..lineTo(size * 0.42, size * 0.35),
        Paint()
          ..color = FinkColors.print
          ..style = PaintingStyle.stroke
          ..strokeWidth = size / 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  void _fold(Canvas canvas, double x, double top, double bottom) {
    final paint = Paint()
      ..color = FinkColors.light.teal
      ..strokeWidth = 1.5;
    for (var y = top + 3; y < bottom - 3; y += 6) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 3), paint);
    }
  }

  /// Step one: the label flat, with the cable where it belongs.
  void _open(Canvas canvas) {
    final back = turnBack ? 0.5 : 0.0;
    switch (way) {
      case CableWay.flag:
        _cable(canvas, 65);
        _paper(canvas, const Rect.fromLTRB(4, 38, 126, 72));
        _fold(canvas, 65, 38, 72);
        _letter(canvas, const Offset(29, 55));
        _letter(canvas, const Offset(101, 55), turns: back);
      case CableWay.tail:
        _cable(canvas, 104);
        _paper(canvas, const Rect.fromLTRB(78, 47, 128, 63), round: 2);
        _paper(canvas, const Rect.fromLTRB(2, 38, 80, 72));
        _fold(canvas, 41, 38, 72);
        _letter(canvas, const Offset(21, 55));
        _letter(canvas, const Offset(61, 55), turns: back);
      case CableWay.wrap:
        _cable(canvas, 24);
        _paper(canvas, const Rect.fromLTRB(16, 38, 126, 72));
        for (var i = 0; i < 4; i++) {
          _letter(canvas, Offset(33.0 + i * 25, 55), turns: 0.75);
        }
    }
  }

  /// Step two: on the cable, from the front and from the back.
  void _done(Canvas canvas) {
    switch (way) {
      case CableWay.flag || CableWay.tail:
        // Seen from the front the flag is on one side, from the back on the
        // other: that is where the second half can be read.
        _cable(canvas, 52);
        _cable(canvas, 78);
        for (final (left, x, turns) in [
          (2.0, 24.0, 0.0),
          (71.0, 106.0, turnBack ? 0.5 : 0.0),
        ]) {
          _paper(canvas, Rect.fromLTRB(left, 38, left + 57, 72));
          _letter(canvas, Offset(x, 55), turns: turns);
        }
      case CableWay.wrap:
        canvas.drawRect(
          const Rect.fromLTWH(47, 2, 36, 106),
          Paint()..color = colors.inkSoft,
        );
        _paper(canvas, const Rect.fromLTRB(44, 30, 86, 80));
        _letter(canvas, const Offset(65, 55), turns: 0.75, size: 13);
    }
  }

  @override
  bool shouldRepaint(_CablePainter old) =>
      old.way != way ||
      old.turnBack != turnBack ||
      old.colors != colors ||
      old.rtl != rtl;
}
