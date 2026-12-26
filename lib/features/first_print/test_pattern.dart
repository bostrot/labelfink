import 'package:barcode/barcode.dart';

import '../../core/model/label_media.dart';
import '../../core/render/mono_bitmap.dart';

/// The test label, drawn dot by dot: what is asked here is what the printer
/// does with single dots, so no renderer stands in between.
///
/// Reading direction, 320 x 96 dots:
///
///  * a frame on the outermost dots
///  * a ruler along both long edges: a mark every mm, a number every 5 mm
///  * an arrow and TOP: way round, mirrored or not
///  * a QR code with 2 dots per module
///  * lines of 1, 2 and 3 dots, lying and standing
///  * grey patches of 1/8, 1/4, 1/2 and 3/4 black dots
///  * a line at row 284, where the vendor's own jobs were seen to end
abstract final class TestPattern {
  static const media = LabelMedia.standard;
  static const markedRow = 284;
  static const qrText = 'P21 TEST';

  /// Letters five dots wide and seven high; only what the pattern needs.
  static const Map<String, List<int>> _glyphs = {
    '0': [0x0e, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0e],
    '1': [0x04, 0x0c, 0x04, 0x04, 0x04, 0x04, 0x0e],
    '2': [0x0e, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1f],
    '3': [0x1f, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0e],
    '4': [0x02, 0x06, 0x0a, 0x12, 0x1f, 0x02, 0x02],
    '5': [0x1f, 0x10, 0x1e, 0x01, 0x01, 0x11, 0x0e],
    '8': [0x0e, 0x11, 0x11, 0x0e, 0x11, 0x11, 0x0e],
    'O': [0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e],
    'P': [0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10],
    'T': [0x1f, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
  };

  static MonoBitmap draw() {
    final bitmap = MonoBitmap(media.dotsX, media.dotsY);
    final right = bitmap.width - 1;
    final bottom = bitmap.height - 1;
    _fill(bitmap, 0, 0, bitmap.width, 1);
    _fill(bitmap, 0, bottom, bitmap.width, 1);
    _fill(bitmap, 0, 0, 1, bitmap.height);
    _fill(bitmap, right, 0, 1, bitmap.height);

    for (var mm = 0; mm <= media.lengthMm; mm++) {
      final x = (mm * LabelMedia.dotsPerMm).round().clamp(0, right);
      final long = mm % 5 == 0;
      final length = long ? 8 : 5;
      _fill(bitmap, x, 1, 1, length);
      _fill(bitmap, x, bottom - length, 1, length);
      if (!long) continue;
      final width = _textWidth('$mm', 2);
      final left = (x - width ~/ 2).clamp(3, right - 2 - width);
      _text(bitmap, '$mm', left, 10, 2);
      _text(bitmap, '$mm', left, bottom - 9 - 14, 2);
    }

    _arrow(bitmap, 29, 28);
    _text(bitmap, 'TOP', 13, 54, 2);
    _qr(bitmap, 60, 27);

    for (final (index, dots) in const [1, 2, 3].indexed) {
      _fill(bitmap, 116, 32 + index * 13, 32, dots);
      _fill(bitmap, 156 + index * 9, 30, dots, 36);
    }
    for (final (index, eighths) in const [1, 2, 4, 6].indexed) {
      _grey(bitmap, 184 + index * 14, 30, 14, 36, eighths);
    }
    _text(bitmap, '$markedRow', markedRow - 4 - _textWidth('284', 2), 41, 2);
    _fill(bitmap, markedRow, 26, 1, 44);
    return bitmap;
  }

  static void _fill(MonoBitmap bitmap, int x, int y, int width, int height) {
    for (var row = y; row < y + height; row++) {
      for (var column = x; column < x + width; column++) {
        bitmap.set(column, row);
      }
    }
  }

  static int _textWidth(String text, int scale) =>
      (text.length * 6 - 1) * scale;

  static void _text(MonoBitmap bitmap, String text, int x, int y, int scale) {
    for (final (index, letter) in text.split('').indexed) {
      for (final (row, bits) in _glyphs[letter]!.indexed) {
        for (var column = 0; column < 5; column++) {
          if (bits & (0x10 >> column) == 0) continue;
          _fill(
            bitmap,
            x + (index * 6 + column) * scale,
            y + row * scale,
            scale,
            scale,
          );
        }
      }
    }
  }

  /// Points at the top edge; [x] is its middle.
  static void _arrow(MonoBitmap bitmap, int x, int y) {
    for (var row = 0; row < 10; row++) {
      _fill(bitmap, x - row, y + row, row * 2 + 1, 1);
    }
    _fill(bitmap, x - 3, y + 10, 7, 12);
  }

  static void _qr(MonoBitmap bitmap, int x, int y) {
    const dots = 2;
    final modules = Barcode.qrCode()
        .make(qrText, width: 1, height: 1)
        .whereType<BarcodeBar>()
        .toList();
    final size = modules.map((m) => m.width).reduce((a, b) => a < b ? a : b);
    for (final module in modules) {
      if (!module.black) continue;
      _fill(
        bitmap,
        x + (module.left / size).round() * dots,
        y + (module.top / size).round() * dots,
        (module.width / size).round() * dots,
        (module.height / size).round() * dots,
      );
    }
  }

  static const _order = [
    [0, 8, 2, 10],
    [12, 4, 14, 6],
    [3, 11, 1, 9],
    [15, 7, 13, 5],
  ];

  static void _grey(
    MonoBitmap bitmap,
    int x,
    int y,
    int width,
    int height,
    int eighths,
  ) {
    for (var row = y; row < y + height; row++) {
      for (var column = x; column < x + width; column++) {
        if (_order[row % 4][column % 4] < eighths * 2) bitmap.set(column, row);
      }
    }
  }
}
