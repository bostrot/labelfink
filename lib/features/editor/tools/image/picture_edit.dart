import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../../../core/render/dither.dart';

/// Changes that become part of the stored picture. All of them return a new
/// one.
extension PictureEdit on GreyPicture {
  GreyPicture turnedRight() {
    final out = Uint8List(pixels.length);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        out[x * height + height - 1 - y] = pixels[y * width + x];
      }
    }
    return GreyPicture(height, width, out);
  }

  /// The part inside [area], no larger than a label can show with some room
  /// to size and cut again.
  GreyPicture cropped(Rect area) {
    const shortSide = 480;
    const longSide = 1600;
    final scale = [
      1.0,
      shortSide / area.shortestSide,
      longSide / area.longestSide,
    ].reduce(math.min);
    final w = math.max(1, (area.width * scale).round());
    final h = math.max(1, (area.height * scale).round());
    final values = scaled(w, h, cut: area);
    return GreyPicture(
      w,
      h,
      Uint8List.fromList([for (final value in values) (value * 255).round()]),
    );
  }

  /// Dark becomes black and light becomes white, within reason: a pale photo
  /// would print as one grey.
  GreyPicture stretched() {
    final counts = _counts();
    final aside = pixels.length ~/ 100;
    var low = 0;
    for (var sum = counts[0]; sum <= aside && low < 255; sum += counts[low]) {
      low++;
    }
    var high = 255;
    for (var sum = counts[255]; sum <= aside && high > 0; sum += counts[high]) {
      high--;
    }
    final from = math.min(low, 76);
    final to = math.max(high, 178);
    return _mapped((value) => (value - from) * 255 / (to - from));
  }

  /// Makes a light, plain background white, also when the light falls on it
  /// unevenly. Null when there is no such background.
  GreyPicture? withoutBackground() {
    const cells = 32;
    final across = math.min(cells, width);
    final down = math.min(cells, height);
    final points = <({double x, double y, double light})>[];
    for (var cy = 0; cy < down; cy++) {
      for (var cx = 0; cx < across; cx++) {
        final left = cx * width ~/ across;
        final right = (cx + 1) * width ~/ across;
        final top = cy * height ~/ down;
        final bottom = (cy + 1) * height ~/ down;
        final values = <int>[
          for (var y = top; y < bottom; y += math.max(1, (bottom - top) ~/ 8))
            for (var x = left; x < right; x += math.max(1, (right - left) ~/ 8))
              pixels[y * width + x],
        ]..sort();
        points.add((
          x: (cx + 0.5) / across * 2 - 1,
          y: (cy + 0.5) / down * 2 - 1,
          // Most of a cell with a thin line in it is still background.
          light: values[(values.length - 1) * 4 ~/ 5].toDouble(),
        ));
      }
    }
    // A soft, bent surface through the light cells; what lies clearly below
    // it belongs to the picture and is left out of the next round.
    var kept = points;
    var surface = List<double>.filled(6, 0);
    for (var round = 0; round < 10; round++) {
      surface = _surfaceThrough(kept);
      final next = [
        for (final point in points)
          if (point.light >= 0.9 * _at(surface, point.x, point.y)) point,
      ];
      if (next.length < points.length / 10) return null;
      kept = next;
    }
    final lights = [for (final point in kept) point.light]..sort();
    if (lights[lights.length ~/ 2] < 100) return null;
    final (darkest, lightest) = (lights.first, lights.last);

    final out = Uint8List(pixels.length);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final ground = _at(
          surface,
          (x + 0.5) / width * 2 - 1,
          (y + 0.5) / height * 2 - 1,
        ).clamp(darkest, lightest);
        final part = pixels[y * width + x] / ground;
        final value = part < 0.7 ? part : 0.7 + (part - 0.7) * 0.3 / 0.18;
        out[y * width + x] = (value * 255).round().clamp(0, 255);
      }
    }
    return GreyPicture(width, height, out);
  }

  /// Lines and areas without greys, so it prints best in black and white.
  bool get looksDrawn {
    final counts = _counts();
    var dark = 0;
    var middle = 0;
    for (var level = 0; level < 256; level++) {
      if (level < 64) dark += counts[level];
      if (level >= 64 && level < 200) middle += counts[level];
    }
    return middle < pixels.length * 0.12 && middle < dark;
  }

  Future<Uint8List> toPng() async {
    final image = await toImage();
    final data = await image.toByteData(format: ImageByteFormat.png);
    image.dispose();
    return Uint8List.sublistView(data!);
  }

  Int32List _counts() {
    final counts = Int32List(256);
    for (final value in pixels) {
      counts[value]++;
    }
    return counts;
  }

  GreyPicture _mapped(double Function(int value) change) {
    final table = [
      for (var i = 0; i < 256; i++) change(i).round().clamp(0, 255),
    ];
    return GreyPicture(
      width,
      height,
      Uint8List.fromList([for (final value in pixels) table[value]]),
    );
  }
}

List<double> _terms(double x, double y) => [1, x, y, x * x, x * y, y * y];

double _at(List<double> surface, double x, double y) =>
    surface[0] +
    surface[1] * x +
    surface[2] * y +
    surface[3] * x * x +
    surface[4] * x * y +
    surface[5] * y * y;

/// Least squares, solved by elimination.
List<double> _surfaceThrough(
  List<({double x, double y, double light})> points,
) {
  const n = 6;
  final rows = [for (var i = 0; i < n; i++) List<double>.filled(n + 1, 0)];
  for (final point in points) {
    final terms = _terms(point.x, point.y);
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        rows[i][j] += terms[i] * terms[j];
      }
      rows[i][n] += terms[i] * point.light;
    }
  }
  for (var i = 0; i < n; i++) {
    // Keeps it solvable when the points lie on a line.
    rows[i][i] += 1e-3;
  }
  for (var i = 0; i < n; i++) {
    for (var row = i + 1; row < n; row++) {
      final factor = rows[row][i] / rows[i][i];
      for (var j = i; j <= n; j++) {
        rows[row][j] -= rows[i][j] * factor;
      }
    }
  }
  final out = List<double>.filled(n, 0);
  for (var i = n - 1; i >= 0; i--) {
    var value = rows[i][n];
    for (var j = i + 1; j < n; j++) {
      value -= rows[i][j] * out[j];
    }
    out[i] = value / rows[i][i];
  }
  return out;
}

// The frame around the part to keep, in pixels of the picture.

/// The largest frame with this shape, around the same middle if it can be.
Rect frameWithRatio(Rect frame, Size picture, double ratio) {
  final width = math.min(picture.width, picture.height * ratio);
  return frameInside(
    Rect.fromCenter(center: frame.center, width: width, height: width / ratio),
    picture,
  );
}

Rect frameInside(Rect frame, Size picture) => frame.shift(
  Offset(
    math.max(0, -frame.left) - math.max(0, frame.right - picture.width),
    math.max(0, -frame.top) - math.max(0, frame.bottom - picture.height),
  ),
);

/// Where the frame goes when the picture is turned right.
Rect frameTurnedRight(Rect frame, Size picture) => Rect.fromLTRB(
  picture.height - frame.bottom,
  frame.left,
  picture.height - frame.top,
  frame.right,
);

/// Pulls a side or a corner: [side] is -1 or 1 for left or right and top or
/// bottom, 0 where nothing is pulled. The other side stays.
Rect framePulled(
  Rect frame,
  Offset side,
  Offset by,
  Size picture, {
  double? ratio,
}) {
  final least = math.min(picture.shortestSide, picture.longestSide / 25);
  final roomX = side.dx < 0 ? frame.right : picture.width - frame.left;
  final roomY = side.dy < 0 ? frame.bottom : picture.height - frame.top;
  var width = frame.width + side.dx * by.dx;
  var height = frame.height + side.dy * by.dy;
  if (ratio == null) {
    width = side.dx == 0 ? width : width.clamp(math.min(least, roomX), roomX);
    height = side.dy == 0
        ? height
        : height.clamp(math.min(least, roomY), roomY);
  } else {
    if (side.dx == 0) {
      width = height * ratio;
    } else if (side.dy != 0) {
      width = math.max(width, height * ratio);
    }
    final most = math.min(
      side.dx == 0 ? picture.width : roomX,
      (side.dy == 0 ? picture.height : roomY) * ratio,
    );
    final smallest = math.max(least, least * ratio);
    width = width.clamp(math.min(smallest, most), most);
    height = width / ratio;
  }
  final left = switch (side.dx) {
    < 0 => frame.right - width,
    > 0 => frame.left,
    _ => frame.center.dx - width / 2,
  };
  final top = switch (side.dy) {
    < 0 => frame.bottom - height,
    > 0 => frame.top,
    _ => frame.center.dy - height / 2,
  };
  return frameInside(Rect.fromLTWH(left, top, width, height), picture);
}
