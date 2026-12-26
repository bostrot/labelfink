import 'dart:math' as math;
import 'dart:typed_data';

import '../mono_bitmap.dart';

/// Turns letters drawn [scale] times too large into printer dots.
///
/// Just asking "is this dot half covered" makes the stems of one word two dots
/// here and three dots there, depending on where they fall. So the straight
/// strokes are looked up first and moved to whole dots, all of about the usual
/// width to the same number. What lies between moves along, so curves and
/// slanted lines stay smooth.
///
/// [cover] holds one byte per small dot, 255 for full ink; [wide] and its
/// height are multiples of [scale].
MonoBitmap dotsFromCover(Uint8List cover, int wide, int scale) {
  final tall = wide == 0 ? 0 : cover.length ~/ wide;
  final width = wide ~/ scale;
  final height = tall ~/ scale;
  final result = MonoBitmap(width, height);
  final sum = Float32List(width * height);

  // Lines of text, told apart by the empty rows between them.
  for (final (top, bottom) in _filled(tall, (y) {
    for (var i = y * wide; i < (y + 1) * wide; i++) {
      if (cover[i] != 0) return true;
    }
    return false;
  })) {
    final across = _Strokes.find(
      lines: (top, bottom),
      lineStep: wide,
      range: (0, wide),
      step: 1,
      cover: cover,
      scale: scale,
    );
    final edgesX = _edges(across.fit(across.strokes, const []), width, scale);

    // Down the page every line of text agrees on its heights, then each
    // letter gets what it needs.
    final down = _Strokes.find(
      lines: (0, wide),
      lineStep: 1,
      range: (top, bottom),
      step: wide,
      cover: cover,
      scale: scale,
    );
    final shared = down.decide(down.strokes);
    for (final (left, right) in _filled(wide, (x) {
      for (var y = top; y < bottom; y++) {
        if (cover[y * wide + x] != 0) return true;
      }
      return false;
    })) {
      final own = _Strokes.find(
        lines: (left, right),
        lineStep: 1,
        range: (top, bottom),
        step: wide,
        cover: cover,
        scale: scale,
        usual: down.usual,
      );
      final edgesY = _edges(own.fit(own.strokes, shared), height, scale);
      _resample(
        cover,
        wide,
        (left, top, right, bottom),
        edgesX,
        edgesY,
        sum,
        width,
      );
    }
  }
  for (var i = 0; i < sum.length; i++) {
    if (sum[i] >= _inkAt) result.dots[i] = 1;
  }
  return result;
}

/// A dot is black when this much of it is covered; the same as for everything
/// else on a label.
const _inkAt = 0.45;

/// The stretches of 0 to [length] where [hasInk] holds.
List<(int, int)> _filled(int length, bool Function(int) hasInk) {
  final parts = <(int, int)>[];
  var from = -1;
  for (var i = 0; i <= length; i++) {
    final ink = i < length && hasInk(i);
    if (ink && from < 0) from = i;
    if (!ink && from >= 0) {
      parts.add((from, i));
      from = -1;
    }
  }
  return parts;
}

/// A straight stroke: its edges in dots and how many small lines cross it.
class _Stroke {
  const _Stroke(this.low, this.high, this.count);

  final double low;
  final double high;
  final int count;

  double get width => high - low;
}

/// An edge at [from] goes to the whole dot [to].
typedef _Move = ({double from, int to});

typedef _Decision = ({_Stroke stroke, int low, int high});

class _Strokes {
  _Strokes(this.strokes, this.usual);

  /// The ones crossed most often first.
  final List<_Stroke> strokes;

  /// The stroke width found most often; 0 for none.
  final double usual;

  static const _classes = 8;

  static _Strokes find({
    required (int, int) lines,
    required int lineStep,
    required (int, int) range,
    required int step,
    required Uint8List cover,
    required int scale,
    double? usual,
  }) {
    // Every run of ink, by where it starts and ends in eighths of a dot.
    final counts = <(int, int), int>{};
    for (var line = lines.$1; line < lines.$2; line++) {
      final start = line * lineStep;
      var i = range.$1;
      while (i < range.$2) {
        if (cover[start + i * step] == 0) {
          i++;
          continue;
        }
        final from = i;
        var sum = 0;
        while (i < range.$2 && cover[start + i * step] != 0) {
          sum += cover[start + i * step];
          i++;
        }
        // The outer small dots are only partly covered.
        final low = (from + 1 - cover[start + from * step] / 255) / scale;
        final key = (
          (low * _classes).round(),
          ((low + sum / 255 / scale) * _classes).round(),
        );
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final most = b.value.compareTo(a.value);
        if (most != 0) return most;
        final low = a.key.$1.compareTo(b.key.$1);
        return low != 0 ? low : a.key.$2.compareTo(b.key.$2);
      });
    final strokes = <_Stroke>[];
    for (final entry in sorted) {
      if (!counts.containsKey(entry.key)) continue;
      var count = 0;
      var low = 0.0;
      var high = 0.0;
      for (var a = -1; a <= 1; a++) {
        for (var b = -1; b <= 1; b++) {
          final key = (entry.key.$1 + a, entry.key.$2 + b);
          final here = counts.remove(key);
          if (here == null) continue;
          count += here;
          low += key.$1 * here;
          high += key.$2 * here;
        }
      }
      // Shorter than two dots is a curve or a corner.
      if (count < 2 * scale) continue;
      strokes.add(
        _Stroke(low / count / _classes, high / count / _classes, count),
      );
    }
    strokes.sort((a, b) => b.count.compareTo(a.count));
    return _Strokes(strokes, usual ?? _usual(strokes));
  }

  static double _usual(List<_Stroke> strokes) {
    var best = 0.0;
    var most = 0;
    for (final stroke in strokes) {
      var count = 0;
      var sum = 0.0;
      for (final other in strokes) {
        if ((other.width - stroke.width).abs() > stroke.width * 0.12) continue;
        count += other.count;
        sum += other.count * other.width;
      }
      if (count > most) {
        most = count;
        best = sum / count;
      }
    }
    return best;
  }

  /// Whole dots for a stroke of this width. A little more than half a dot is
  /// needed to add one, because heat makes dots grow.
  int _dots(double width) {
    final off = (width - usual).abs();
    final alike = off <= usual * 0.22 && off <= 0.8;
    return math.max(1, ((alike ? usual : width) + 0.45).floor());
  }

  /// Where [stroke] would go if it were alone. It holds on to the edge that is
  /// nearer to a whole dot, so letters keep standing on their line.
  _Decision _alone(_Stroke stroke) {
    final dots = _dots(stroke.width);
    final lowOff = (stroke.low - stroke.low.round()).abs();
    final highOff = (stroke.high - stroke.high.round()).abs();
    final low = highOff < lowOff
        ? stroke.high.round() - dots
        : stroke.low.round();
    return (stroke: stroke, low: low, high: low + dots);
  }

  /// Places for [strokes], where those at about the same height agree.
  List<_Decision> decide(List<_Stroke> strokes) {
    final decided = <_Decision>[];
    for (final stroke in strokes) {
      if (_sameAs(stroke, decided) == null) decided.add(_alone(stroke));
    }
    return decided;
  }

  static _Decision? _sameAs(_Stroke stroke, List<_Decision> decided) {
    for (final other in decided) {
      if ((other.stroke.low - stroke.low).abs() < 0.5 &&
          (other.stroke.high - stroke.high).abs() < 0.5) {
        return other;
      }
    }
    return null;
  }

  /// The edges to move, in order. Thin strokes come first; an edge that would
  /// have to jump over another or close a gap stays where it is.
  List<_Move> fit(List<_Stroke> strokes, List<_Decision> shared) {
    final moves = <_Move>[];
    final thin = usual * 1.6;
    final ordered = [
      ...strokes.where((stroke) => stroke.width <= thin),
      ...strokes.where((stroke) => stroke.width > thin),
    ];
    for (final stroke in ordered) {
      final place = _sameAs(stroke, shared) ?? _alone(stroke);
      final low = _near(moves, stroke.low);
      final high = _near(moves, stroke.high);
      if (low != null && high != null) continue;
      if (stroke.width > thin) {
        if (low == null) _try(moves, [(from: stroke.low, to: place.low)]);
        if (high == null) _try(moves, [(from: stroke.high, to: place.high)]);
        continue;
      }
      final dots = place.high - place.low;
      // Next to a neighbour there may be room one dot further only.
      for (final shift in const [0, 1, -1]) {
        final at = low != null
            ? low.to
            : high != null
            ? high.to - dots
            : place.low + shift;
        if (_try(moves, [
          if (low == null) (from: stroke.low, to: at),
          if (high == null) (from: stroke.high, to: at + dots),
        ])) {
          break;
        }
      }
    }
    return moves;
  }

  static _Move? _near(List<_Move> moves, double edge) {
    for (final move in moves) {
      if ((move.from - edge).abs() < 0.3) return move;
    }
    return null;
  }

  static bool _try(List<_Move> moves, List<_Move> more) {
    final all = [...moves, ...more]..sort((a, b) => a.from.compareTo(b.from));
    for (var i = 1; i < all.length; i++) {
      if (all[i].to - all[i - 1].to < 1) return false;
    }
    if (more.any((move) => (move.to - move.from).abs() > 1.3)) return false;
    moves
      ..clear()
      ..addAll(all);
    return true;
  }
}

/// For every line between two dots, where it was before [moves], in small dots.
Float64List _edges(List<_Move> moves, int length, int scale) {
  final edges = Float64List(length + 1);
  for (var i = 0; i <= length; i++) {
    double from;
    if (moves.isEmpty) {
      from = i.toDouble();
    } else if (i <= moves.first.to) {
      from = i - moves.first.to + moves.first.from;
    } else if (i >= moves.last.to) {
      from = i - moves.last.to + moves.last.from;
    } else {
      final next = moves.indexWhere((move) => move.to >= i);
      final a = moves[next - 1];
      final b = moves[next];
      from = a.from + (i - a.to) * (b.from - a.from) / (b.to - a.to);
    }
    edges[i] = from * scale;
  }
  return edges;
}

/// Adds the covered part of every dot from one [part] of the picture.
void _resample(
  Uint8List cover,
  int wide,
  (int, int, int, int) part,
  Float64List edgesX,
  Float64List edgesY,
  Float32List sum,
  int width,
) {
  final (left, top, right, bottom) = part;
  final firstX = _dotAt(edgesX, left);
  final lastX = _dotAt(edgesX, right - 1);
  final firstY = _dotAt(edgesY, top);
  final lastY = _dotAt(edgesY, bottom - 1);
  final row = Float64List(lastX - firstX + 1);
  for (var dotY = firstY; dotY <= lastY; dotY++) {
    final y0 = edgesY[dotY];
    final y1 = edgesY[dotY + 1];
    row.fillRange(0, row.length, 0);
    final yEnd = math.min(bottom, y1.ceil());
    for (var y = math.max(top, y0.floor()); y < yEnd; y++) {
      final high = math.min(y1, y + 1.0) - math.max(y0, y.toDouble());
      if (high <= 0) continue;
      for (var dotX = firstX; dotX <= lastX; dotX++) {
        final x0 = edgesX[dotX];
        final x1 = edgesX[dotX + 1];
        final xEnd = math.min(right, x1.ceil());
        var ink = 0.0;
        for (var x = math.max(left, x0.floor()); x < xEnd; x++) {
          final value = cover[y * wide + x];
          if (value == 0) continue;
          ink += value * (math.min(x1, x + 1.0) - math.max(x0, x.toDouble()));
        }
        row[dotX - firstX] += ink * high / (x1 - x0);
      }
    }
    for (var i = 0; i < row.length; i++) {
      sum[dotY * width + firstX + i] += row[i] / (y1 - y0) / 255;
    }
  }
}

/// The dot that holds the small dot [at].
int _dotAt(Float64List edges, int at) {
  var low = 0;
  var high = edges.length - 2;
  while (low < high) {
    final middle = (low + high + 1) ~/ 2;
    if (edges[middle] <= at) {
      low = middle;
    } else {
      high = middle - 1;
    }
  }
  return low;
}
