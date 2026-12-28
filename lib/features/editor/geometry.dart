import 'dart:math' as math;
import 'dart:ui';

import '../../core/model/cable_fold.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';

// Everything here is in printer dots, in reading direction.

/// How far an element is from being printed whole.
enum Fit {
  inside,

  /// So close to an end that it may be cut off.
  nearEnd,

  /// Partly or fully off the label.
  outside,
}

/// Where dots come out. Of a label for a cable only the first part: the rest
/// follows by itself.
Rect printableArea(LabelMedia media, [CableFold? cable]) => Rect.fromLTWH(
  0,
  0,
  math.max(24, cable?.panelDots(media) ?? media.dotsX).toDouble(),
  media.dotsY.toDouble(),
);

/// Where new content goes: [printableArea] with a little white at the ends.
Rect safeArea(LabelMedia media, [CableFold? cable]) {
  final area = printableArea(media, cable);
  final inset = media.safeInset.toDouble();
  return Rect.fromLTRB(inset, area.top, area.right - inset, area.bottom);
}

bool isUpright(ElementBox box) => box.turns % 90 == 0;

/// The upright rectangle around a turned box.
Rect boundsOf(ElementBox box) {
  final (width, height) = switch (box.turns % 180) {
    0 => (box.width, box.height),
    90 => (box.height, box.width),
    _ => () {
      final angle = box.turns * math.pi / 180;
      final cos = math.cos(angle).abs();
      final sin = math.sin(angle).abs();
      return (
        box.width * cos + box.height * sin,
        box.width * sin + box.height * cos,
      );
    }(),
  };
  return Rect.fromCenter(
    center: Offset(box.centerX, box.centerY),
    width: width,
    height: height,
  );
}

/// A point on the label as seen from the middle of the box, before its turn.
Offset toLocal(ElementBox box, Offset point) =>
    turned(point - Offset(box.centerX, box.centerY), -box.turns);

Offset turned(Offset offset, double degrees) {
  final angle = degrees * math.pi / 180;
  final cos = math.cos(angle);
  final sin = math.sin(angle);
  return Offset(
    offset.dx * cos - offset.dy * sin,
    offset.dx * sin + offset.dy * cos,
  );
}

bool covers(ElementBox box, Offset point, {double slop = 0}) {
  final local = toLocal(box, point);
  return local.dx.abs() <= box.width / 2 + slop &&
      local.dy.abs() <= box.height / 2 + slop;
}

ElementBox shifted(ElementBox box, Offset by) =>
    box.copyWith(x: box.x + by.dx, y: box.y + by.dy);

/// The same middle, another size.
ElementBox resized(ElementBox box, double width, double height) => ElementBox(
  box.centerX - width / 2,
  box.centerY - height / 2,
  width,
  height,
  turns: box.turns,
);

/// Edges on whole dots, so they print sharp.
ElementBox onWholeDots(ElementBox box) {
  final whole = resized(
    box,
    math.max(1, box.width.roundToDouble()),
    math.max(1, box.height.roundToDouble()),
  );
  final bounds = boundsOf(whole);
  return shifted(
    whole,
    Offset(
      bounds.left.roundToDouble() - bounds.left,
      bounds.top.roundToDouble() - bounds.top,
    ),
  );
}

/// The outermost dots at both ends. On a real P21 everything further in was
/// readable; see docs/protocol.md, "Picture".
const _unprovenDots = 3.0;

Fit fitOf(ElementBox box, LabelMedia media, [CableFold? cable]) {
  const slack = 0.51;
  final bounds = boundsOf(box);
  bool within(Rect area) =>
      bounds.left >= area.left - slack &&
      bounds.top >= area.top - slack &&
      bounds.right <= area.right + slack &&
      bounds.bottom <= area.bottom + slack;
  final whole = printableArea(media, cable);
  if (!within(whole)) return Fit.outside;
  final inset = media.kind == MediaKind.continuous ? 0.0 : _unprovenDots;
  return within(
        Rect.fromLTRB(
          whole.left + inset,
          whole.top,
          whole.right - inset,
          whole.bottom,
        ),
      )
      ? Fit.inside
      : Fit.nearEnd;
}

/// The smallest move that brings the box into [area]. What is larger than the
/// area stays free to move as long as it covers it.
ElementBox movedInto(ElementBox box, Rect area) {
  final bounds = boundsOf(box);
  double shift(double low, double high, double from, double to) {
    final a = from - low;
    final b = to - high;
    // a > b: the box is larger than the area.
    return 0.0.clamp(math.min(a, b), math.max(a, b));
  }

  return shifted(
    box,
    Offset(
      shift(bounds.left, bounds.right, area.left, area.right),
      shift(bounds.top, bounds.bottom, area.top, area.bottom),
    ),
  );
}

/// Moves the box into [area] and makes it smaller if it has to be.
ElementBox fittedInto(ElementBox box, Rect area) {
  final bounds = boundsOf(box);
  final scale = math.min(
    1.0,
    math.min(area.width / bounds.width, area.height / bounds.height),
  );
  return movedInto(resized(box, box.width * scale, box.height * scale), area);
}

/// A line to show while something sits exactly on it.
class Guide {
  const Guide.vertical(this.at) : isVertical = true;
  const Guide.horizontal(this.at) : isVertical = false;

  final double at;
  final bool isVertical;

  @override
  bool operator ==(Object other) =>
      other is Guide && at == other.at && isVertical == other.isVertical;

  @override
  int get hashCode => Object.hash(at, isVertical);
}

/// What a dragged thing can catch on: the label and the other elements.
class SnapLines {
  SnapLines(LabelMedia media, Iterable<ElementBox> others, [CableFold? cable]) {
    final area = printableArea(media, cable);
    final safe = safeArea(media, cable);
    _edgesX.addAll({area.left, safe.left, safe.right, area.right});
    _edgesY.addAll([area.top, area.bottom]);
    _middlesX.add(area.center.dx);
    _middlesY.add(area.center.dy);
    for (final box in others) {
      final bounds = boundsOf(box);
      _edgesX.addAll([bounds.left, bounds.right]);
      _edgesY.addAll([bounds.top, bounds.bottom]);
      _middlesX.add(bounds.center.dx);
      _middlesY.add(bounds.center.dy);
    }
  }

  final List<double> _edgesX = [];
  final List<double> _edgesY = [];
  final List<double> _middlesX = [];
  final List<double> _middlesY = [];

  /// The nearest way from one of [from] to one of [to], if within [reach].
  static double? _nearest(List<double> from, List<double> to, double reach) {
    double? best;
    for (final a in from) {
      for (final b in to) {
        final way = b - a;
        if (way.abs() <= reach && (best == null || way.abs() < best.abs())) {
          best = way;
        }
      }
    }
    return best;
  }

  static double? _pull(
    double low,
    double high,
    List<double> edges,
    List<double> middles,
    double reach,
  ) {
    final edge = _nearest([low, high], edges, reach);
    final middle = _nearest([(low + high) / 2], middles, reach);
    if (edge == null) return middle;
    if (middle == null) return edge;
    return middle.abs() <= edge.abs() ? middle : edge;
  }

  /// Moves the box onto lines closer than [reach].
  ElementBox move(ElementBox box, double reach) {
    final bounds = boundsOf(box);
    return shifted(
      box,
      Offset(
        _pull(bounds.left, bounds.right, _edgesX, _middlesX, reach) ?? 0,
        _pull(bounds.top, bounds.bottom, _edgesY, _middlesY, reach) ?? 0,
      ),
    );
  }

  double edgeX(double x, double reach) =>
      x + (_nearest([x], _edgesX, reach) ?? 0);

  double edgeY(double y, double reach) =>
      y + (_nearest([y], _edgesY, reach) ?? 0);

  /// The lines the box sits on now; half a dot off still counts, because
  /// middles can lie between two dots.
  Set<Guide> touching(ElementBox box) {
    const slack = 0.51;
    final bounds = boundsOf(box);
    bool near(double a, double b) => (a - b).abs() <= slack;
    return {
      for (final x in _edgesX)
        if (near(x, bounds.left) || near(x, bounds.right)) Guide.vertical(x),
      for (final x in _middlesX)
        if (near(x, bounds.center.dx)) Guide.vertical(x),
      for (final y in _edgesY)
        if (near(y, bounds.top) || near(y, bounds.bottom)) Guide.horizontal(y),
      for (final y in _middlesY)
        if (near(y, bounds.center.dy)) Guide.horizontal(y),
    };
  }
}

/// Everything under a finger, best guess first. The inside of an empty frame
/// counts less than what is in it, and a near miss less than a hit.
List<LabelElement> elementsAt(
  List<LabelElement> elements,
  Offset point, {
  double slop = 0,
}) {
  final hits = <LabelElement>[];
  final hollow = <LabelElement>[];
  final near = <LabelElement>[];
  for (final element in elements.reversed) {
    if (covers(element.box, point)) {
      final empty =
          element is FrameElement &&
          !element.filled &&
          !_onStroke(element, point, slop);
      (empty ? hollow : hits).add(element);
    } else if (covers(element.box, point, slop: slop)) {
      near.add(element);
    }
  }
  return [...hits, ...hollow, ...near];
}

bool _onStroke(FrameElement frame, Offset point, double slop) {
  final reach = frame.stroke + slop / 2;
  final local = toLocal(frame.box, point);
  switch (frame.shape) {
    case FrameShape.line || FrameShape.dashedLine || FrameShape.dottedLine:
      return local.dy.abs() <= reach;
    case FrameShape.doubleLine || FrameShape.wave || FrameShape.zigzag:
      return true;
    default:
  }
  return local.dx.abs() >= frame.box.width / 2 - reach ||
      local.dy.abs() >= frame.box.height / 2 - reach;
}
