import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'in_sight.dart';
import '../model/label_element.dart';
import 'mono_bitmap.dart';

/// Printed dots grow into each other, so greys darker than this come out
/// solid. Photos are squeezed below it first.
const double maxCoverage = 0.45;

/// Turns grey values (0 = black, 1 = white) into black dots.
///
/// [brightness] and [contrast] go from -1 to 1. A picture without greys
/// ([DitherMode.threshold]) finds its own border between black and white, so
/// thin and pale lines stay; contrast has nothing to do there.
MonoBitmap ditherGrey(
  Float32List grey,
  int width,
  int height, {
  DitherMode mode = DitherMode.floydSteinberg,
  double brightness = 0,
  double contrast = 0,
  bool invert = false,
}) {
  assert(grey.length == width * height);
  final bitmap = MonoBitmap(width, height);
  final work = Float32List(grey.length);
  for (var i = 0; i < grey.length; i++) {
    work[i] = invert ? 1 - grey[i] : grey[i];
  }
  if (mode == DitherMode.threshold) {
    final limit = _border(work);
    final moved = brightness < 0
        ? limit - (0.98 - limit) * brightness
        : limit - (limit - 0.02) * brightness;
    for (var i = 0; i < work.length; i++) {
      if (work[i] < moved) bitmap.dots[i] = 1;
    }
    return bitmap;
  }

  final gain = math.pow(4, contrast).toDouble();
  for (var i = 0; i < work.length; i++) {
    final value = ((work[i] - 0.5) * gain + 0.5 + brightness * 0.5).clamp(
      0.0,
      1.0,
    );
    // Pure black stays black; just above it the squeeze sets in softly.
    final squeezed = (1 - value) * maxCoverage;
    final solid = ((0.08 - value) / 0.06).clamp(0.0, 1.0);
    work[i] = 1 - (squeezed + (1 - squeezed) * solid);
  }

  const bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
  for (var y = 0; y < height; y++) {
    // Every other row runs backwards: no slanted stripes in even greys.
    final step = mode == DitherMode.floydSteinberg && y.isOdd ? -1 : 1;
    void spread(int x, int y, double error) {
      if (x < 0 || x >= width || y >= height) return;
      work[y * width + x] += error;
    }

    for (var n = 0; n < width; n++) {
      final x = step > 0 ? n : width - 1 - n;
      final value = work[y * width + x];
      final limit = mode == DitherMode.ordered
          ? (bayer[(y & 3) * 4 + (x & 3)] + 0.5) / 16
          : 0.5;
      final ink = value < limit;
      if (ink) bitmap.set(x, y);
      final error = value - (ink ? 0 : 1);
      switch (mode) {
        case DitherMode.floydSteinberg:
          spread(x + step, y, error * 7 / 16);
          spread(x - step, y + 1, error * 3 / 16);
          spread(x, y + 1, error * 5 / 16);
          spread(x + step, y + 1, error / 16);
        case DitherMode.atkinson:
          for (final (dx, dy) in const [
            (1, 0),
            (2, 0),
            (-1, 1),
            (0, 1),
            (1, 1),
            (0, 2),
          ]) {
            spread(x + dx, y + dy, error / 8);
          }
        case DitherMode.threshold || DitherMode.ordered:
          break;
      }
    }
  }
  return bitmap;
}

/// The grey that best parts dark from light (Otsu's method).
double _border(Float32List grey) {
  final counts = Int32List(256);
  var low = 255;
  var high = 0;
  var sum = 0.0;
  for (final value in grey) {
    final level = (value.clamp(0.0, 1.0) * 255).round();
    counts[level]++;
    low = math.min(low, level);
    high = math.max(high, level);
    sum += level;
  }
  // One even grey: nothing to part.
  if (high - low < 26) return 0.5;
  var best = -1.0;
  var from = 0;
  var to = 0;
  var dark = 0;
  var darkSum = 0.0;
  for (var level = low; level < high; level++) {
    dark += counts[level];
    darkSum += level * counts[level];
    final light = grey.length - dark;
    final apart = darkSum / dark - (sum - darkSum) / light;
    final score = apart * apart * dark * light;
    if (score > best * (1 + 1e-9)) {
      best = score;
      from = to = level;
    } else if (score >= best * (1 - 1e-9)) {
      // Empty levels between the two: take the middle of the gap.
      to = level;
    }
  }
  return ((from + to + 1) / 2 / 255).clamp(0.25, 0.85);
}

/// Makes edges a little crisper, as small photos need it.
Float32List sharpened(Float32List grey, int width, int height) {
  const amount = 0.5;
  final out = Float32List(grey.length);
  for (var y = 0; y < height; y++) {
    final up = math.max(0, y - 1) * width;
    final here = y * width;
    final down = math.min(height - 1, y + 1) * width;
    for (var x = 0; x < width; x++) {
      final left = math.max(0, x - 1);
      final right = math.min(width - 1, x + 1);
      final around =
          (grey[up + x] +
              grey[down + x] +
              grey[here + left] +
              grey[here + right]) /
          4;
      final value = grey[here + x];
      out[here + x] = (value + (value - around) * amount).clamp(0.0, 1.0);
    }
  }
  return out;
}

/// A picture without colour, one byte per pixel (0 = black, 255 = white).
class GreyPicture {
  GreyPicture(this.width, this.height, this.pixels)
    : assert(pixels.length == width * height);

  final int width;
  final int height;
  final Uint8List pixels;

  ui.Size get size => ui.Size(width.toDouble(), height.toDouble());

  /// See-through parts become white, like the paper.
  static Future<GreyPicture> fromImage(ui.Image image) async {
    final data = (await image.toByteData())!;
    final grey = Uint8List(image.width * image.height);
    for (var i = 0; i < grey.length; i++) {
      final at = i * 4;
      // The colours are already multiplied by the opacity.
      grey[i] =
          ((299 * data.getUint8(at) +
                          587 * data.getUint8(at + 1) +
                          114 * data.getUint8(at + 2)) /
                      1000 +
                  255 -
                  data.getUint8(at + 3))
              .round()
              .clamp(0, 255);
    }
    return GreyPicture(image.width, image.height, grey);
  }

  Future<ui.Image> toImage() async {
    final rgba = Uint8List(pixels.length * 4);
    for (var i = 0; i < pixels.length; i++) {
      final at = i * 4;
      rgba[at] = rgba[at + 1] = rgba[at + 2] = pixels[i];
      rgba[at + 3] = 0xff;
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    await inSight();
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    return frame.image;
  }

  /// The part inside [cut] at another size, from 0 (black) to 1 (white).
  /// Every new pixel is the mean of all it covers, so nothing flickers.
  Float32List scaled(int toWidth, int toHeight, {ui.Rect? cut}) {
    final area = cut ?? ui.Offset.zero & size;
    final across = _Shares(area.left, area.width, toWidth, width);
    final down = _Shares(area.top, area.height, toHeight, height);
    final firstRow = down.first[0];
    final lastRow = down.last[toHeight - 1];
    final rows = Float32List((lastRow - firstRow + 1) * toWidth);
    for (var y = firstRow; y <= lastRow; y++) {
      for (var x = 0; x < toWidth; x++) {
        var sum = 0.0;
        for (var from = across.first[x]; from <= across.last[x]; from++) {
          sum += pixels[y * width + from] * across.of(x, from);
        }
        rows[(y - firstRow) * toWidth + x] = sum / 255;
      }
    }
    final out = Float32List(toWidth * toHeight);
    for (var y = 0; y < toHeight; y++) {
      for (var from = down.first[y]; from <= down.last[y]; from++) {
        final share = down.of(y, from);
        for (var x = 0; x < toWidth; x++) {
          out[y * toWidth + x] += rows[(from - firstRow) * toWidth + x] * share;
        }
      }
    }
    return out;
  }
}

/// How much every old pixel adds to a new one, in one direction.
class _Shares {
  _Shares(this._start, double length, int count, int limit)
    : _step = length / count,
      first = Int32List(count),
      last = Int32List(count) {
    for (var i = 0; i < count; i++) {
      first[i] = (_start + i * _step + 1e-6).floor().clamp(0, limit - 1);
      last[i] = ((_start + (i + 1) * _step - 1e-6).ceil() - 1).clamp(
        first[i],
        limit - 1,
      );
    }
  }

  final double _start;
  final double _step;
  final Int32List first;
  final Int32List last;

  double of(int index, int from) {
    if (first[index] == last[index]) return 1;
    final low = math.max(_start + index * _step, from.toDouble());
    final high = math.min(_start + (index + 1) * _step, from + 1.0);
    return math.max(0, high - low) / _step;
  }
}
