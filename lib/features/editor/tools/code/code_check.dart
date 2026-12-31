import 'dart:math' as math;
import 'dart:ui';

import '../../../../core/model/label_document.dart';
import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/code_painter.dart';
import '../../../../core/render/painters/frame_painter.dart';
import '../../geometry.dart';

/// Why a scanner may not read a code, worst first.
enum CodeProblem { empty, invalid, tooLong, tooSmall, askew, crowded }

/// Modules of one dot (an eighth of a millimetre) run into each other.
const int _leastDots = 2;

/// Bars lower than 3 mm are hard to hit.
const double _leastBar = 24;

CodeProblem? checkCode(CodeElement code, LabelDocument label) {
  if (code.data.isEmpty) return CodeProblem.empty;
  if (!CodePainter.isValid(code.kind, code.data)) return CodeProblem.invalid;
  final layout = CodePainter.layoutOf(code);
  if (layout == null) return CodeProblem.tooLong;
  if (!_isLargeEnough(code)) return CodeProblem.tooSmall;
  if (!isUpright(code.box)) return CodeProblem.askew;
  final zone = _onLabel(code.box, CodePainter.quietZone(code, layout));
  // Things below the code are covered by its white ground.
  final above = label.elements
      .skipWhile((element) => element.id != code.id)
      .skip(1);
  return above.any((element) => _touches(element, zone))
      ? CodeProblem.crowded
      : null;
}

bool _isLargeEnough(CodeElement code) {
  final layout = CodePainter.layoutOf(code);
  return layout != null &&
      layout.dots >= _leastDots &&
      (!CodePainter.isFlat(code.kind) || layout.code.height >= _leastBar);
}

/// The largest box on this label, if the code can be read in it.
ElementBox? readableBox(CodeElement code, LabelDocument label) {
  final area = printableArea(label.media, label.cable);
  final safe = safeArea(label.media, label.cable);
  final lying = code.box.turns % 180 == 0;
  final long = lying ? safe.width : area.height;
  final short = lying ? area.height : safe.width;
  final side = math.min(long, short);
  final flat = CodePainter.isFlat(code.kind);
  final box = resized(
    isUpright(code.box) ? code.box : code.box.copyWith(turns: 0),
    flat ? long : side,
    flat ? math.max(code.box.height, math.min(short, 72)) : side,
  );
  final next = movedInto(
    onWholeDots(box),
    Rect.fromLTRB(safe.left, area.top, safe.right, area.bottom),
  );
  return next != code.box && _isLargeEnough(code.withBox(next)) ? next : null;
}

Rect _onLabel(ElementBox box, Rect inside) {
  final centre =
      Offset(box.centerX, box.centerY) +
      turned(inside.center - Offset(box.width / 2, box.height / 2), box.turns);
  return boundsOf(
    ElementBox(
      centre.dx - inside.width / 2,
      centre.dy - inside.height / 2,
      inside.width,
      inside.height,
      turns: box.turns,
    ),
  );
}

bool _touches(LabelElement element, Rect zone) {
  final bounds = boundsOf(element.box);
  if (!bounds.overlaps(zone)) return false;
  if (element is! FrameElement ||
      element.filled && FramePainter.canFill(element.shape) ||
      FramePainter.isDivider(element.shape)) {
    return true;
  }
  if (element.shape == FrameShape.ellipse) {
    final x = bounds.width / 2 - element.stroke;
    final y = bounds.height / 2 - element.stroke;
    return [zone.topLeft, zone.topRight, zone.bottomLeft, zone.bottomRight].any(
      (corner) {
        final from = corner - bounds.center;
        return math.pow(from.dx / x, 2) + math.pow(from.dy / y, 2) > 1;
      },
    );
  }
  final inside = bounds.deflate(
    element.stroke * (element.shape == FrameShape.doubleFrame ? 2.5 : 1),
  );
  return zone.left < inside.left ||
      zone.top < inside.top ||
      zone.right > inside.right ||
      zone.bottom > inside.bottom;
}
