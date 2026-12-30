import 'dart:typed_data';
import 'dart:ui' as ui;

import 'in_sight.dart';

/// A picture of black dots, one byte per dot (1 = black).
///
/// The screen and the printer both start from this, so they cannot differ.
class MonoBitmap {
  MonoBitmap(this.width, this.height) : dots = Uint8List(width * height);

  final int width;
  final int height;
  final Uint8List dots;

  bool isInk(int x, int y) => dots[y * width + x] != 0;

  void set(int x, int y, {bool ink = true}) {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    dots[y * width + x] = ink ? 1 : 0;
  }

  int get inkCount => dots.fold(0, (sum, dot) => sum + dot);

  /// Only the part with ink, and how far its corner was from the left and the
  /// top. A picture without ink becomes 0 by 0 dots.
  (MonoBitmap, int, int) cropToInk() {
    var (left, top, right, bottom) = (width, height, 0, 0);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (dots[y * width + x] == 0) continue;
        if (x < left) left = x;
        if (x >= right) right = x + 1;
        if (y < top) top = y;
        bottom = y + 1;
      }
    }
    if (right == 0) return (MonoBitmap(0, 0), 0, 0);
    final cropped = MonoBitmap(right - left, bottom - top);
    for (var y = top; y < bottom; y++) {
      cropped.dots.setRange(
        (y - top) * cropped.width,
        (y - top + 1) * cropped.width,
        dots,
        y * width + left,
      );
    }
    return (cropped, left, top);
  }

  /// Turned clockwise and packed the way the print head wants it: rows across
  /// the head, first bit on the left, 0 for black.
  Uint8List packForHead() {
    final rowBytes = (height + 7) ~/ 8;
    final out = Uint8List(rowBytes * width)
      ..fillRange(0, rowBytes * width, 0xff);
    for (var y = 0; y < height; y++) {
      final across = height - 1 - y;
      final mask = ~(0x80 >> (across & 7)) & 0xff;
      for (var x = 0; x < width; x++) {
        if (dots[y * width + x] != 0) {
          out[x * rowBytes + (across >> 3)] &= mask;
        }
      }
    }
    return out;
  }

  /// The opposite of [packForHead]; the fake printer uses it.
  factory MonoBitmap.fromHead(Uint8List data, int rowBytes, int rows) {
    final bitmap = MonoBitmap(rows, rowBytes * 8);
    for (var row = 0; row < rows; row++) {
      for (var across = 0; across < bitmap.height; across++) {
        final byte = data[row * rowBytes + (across >> 3)];
        if (byte & (0x80 >> (across & 7)) == 0) {
          bitmap.set(row, bitmap.height - 1 - across);
        }
      }
    }
    return bitmap;
  }

  /// As an image with [ink] dots on a transparent ground.
  Future<ui.Image> toImage({ui.Color ink = const ui.Color(0xff101820)}) async {
    final argb = ink.toARGB32();
    final rgba = Uint8List(width * height * 4);
    for (var i = 0; i < dots.length; i++) {
      if (dots[i] == 0) continue;
      rgba[i * 4] = (argb >> 16) & 0xff;
      rgba[i * 4 + 1] = (argb >> 8) & 0xff;
      rgba[i * 4 + 2] = argb & 0xff;
      rgba[i * 4 + 3] = 0xff;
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
}
