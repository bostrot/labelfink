import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:barcode/barcode.dart';
import 'package:flutter/painting.dart';

import '../../model/label_element.dart';
import '../label_renderer.dart';

/// The black parts of a code in modules, its smallest squares or bars.
class CodeSymbol {
  const CodeSymbol(this.columns, this.rows, this.black);

  final int columns;

  /// 1 for barcodes.
  final int rows;
  final List<({int x, int y, int width, int height})> black;
}

/// Where a code goes in its box, in whole dots.
class CodeLayout {
  const CodeLayout({
    required this.symbol,
    required this.dots,
    required this.code,
    required this.textHeight,
  });

  final CodeSymbol symbol;

  /// Dots per module.
  final int dots;

  /// The black part, without the white around it.
  final ui.Rect code;

  /// Room for the text below the bars, 0 for none.
  final double textHeight;
}

/// QR codes and barcodes on whole dots, so scanners can read them.
class CodePainter implements ElementPainter<CodeElement> {
  const CodePainter();

  static bool isFlat(CodeKind kind) =>
      kind == CodeKind.code128 || kind == CodeKind.ean13;

  /// White modules a scanner needs at each side. The standards ask for 4 (QR)
  /// and 10 (Code 128); phones are content with less, and on 12 mm larger
  /// modules help more than a wider rim.
  static int quietModules(CodeKind kind) => switch (kind) {
    CodeKind.qr => 2,
    CodeKind.dataMatrix => 1,
    CodeKind.code128 => 5,
    CodeKind.ean13 => 7,
  };

  /// The part of [quietModules] that has to be inside the box. A QR code gets
  /// the rest from the paper beyond the print head.
  static int _innerQuiet(CodeKind kind) =>
      kind == CodeKind.qr ? 1 : quietModules(kind);

  static const int _cacheLimit = 24;
  static final Map<(CodeKind, String), CodeSymbol?> _cache = {};

  static bool isValid(CodeKind kind, String data) =>
      symbolFor(kind, data) != null;

  /// Null when this kind of code cannot hold [data].
  static CodeSymbol? symbolFor(CodeKind kind, String data) {
    final key = (kind, data);
    if (_cache.containsKey(key)) return _cache[key];
    if (_cache.length >= _cacheLimit) _cache.remove(_cache.keys.first);
    return _cache[key] = _encode(kind, data);
  }

  static CodeSymbol? _encode(CodeKind kind, String data) {
    if (data.isEmpty) return null;
    if (kind != CodeKind.qr) {
      return _build(switch (kind) {
        CodeKind.code128 => Barcode.code128(),
        CodeKind.ean13 => Barcode.ean13(),
        _ => Barcode.dataMatrix(),
      }, data);
    }
    // As much repair data as fits without making the code any larger.
    CodeSymbol? best;
    for (final level in BarcodeQRCorrectionLevel.values) {
      final next = _build(Barcode.qrCode(errorCorrectLevel: level), data);
      if (next == null || best != null && next.columns > best.columns) break;
      best = next;
    }
    return best;
  }

  static CodeSymbol? _build(Barcode barcode, String data) {
    if (!barcode.isValid(data)) return null;
    final bars = barcode
        .make(data, width: 1, height: 1)
        .whereType<BarcodeBar>()
        .toList();
    if (bars.isEmpty) return null;
    final columns = (1 / bars.map((bar) => bar.width).reduce(math.min)).round();
    final rows = (1 / bars.map((bar) => bar.height).reduce(math.min)).round();
    return CodeSymbol(columns, rows, [
      for (final bar in bars)
        if (bar.black)
          (
            x: (bar.left * columns).round(),
            y: (bar.top * rows).round(),
            width: (bar.width * columns).round(),
            height: (bar.height * rows).round(),
          ),
    ]);
  }

  /// Dots per module for this box, or 0 when the code does not fit.
  static int moduleDots(CodeElement element) => layoutOf(element)?.dots ?? 0;

  /// Null when there is nothing to draw.
  static CodeLayout? layoutOf(CodeElement element) {
    final symbol = symbolFor(element.kind, element.data);
    if (symbol == null) return null;
    final box = element.box;
    final flat = isFlat(element.kind);
    final quiet = 2 * _innerQuiet(element.kind);
    final across = box.width ~/ (symbol.columns + quiet);
    final dots = flat
        ? across
        : math.min(across, box.height ~/ (symbol.rows + quiet));
    if (dots < 1) return null;
    // Below this height the bars need all there is.
    final textHeight = flat && element.showText && box.height >= 44
        ? (box.height * 0.28).clamp(18.0, 28.0).roundToDouble()
        : 0.0;
    final width = (symbol.columns * dots).toDouble();
    final height = flat
        ? box.height.floorToDouble() - textHeight
        : (symbol.rows * dots).toDouble();
    return CodeLayout(
      symbol: symbol,
      dots: dots,
      code: ui.Rect.fromLTWH(
        ((box.width - width) / 2).floorToDouble(),
        flat ? 0 : ((box.height - height) / 2).floorToDouble(),
        width,
        height,
      ),
      textHeight: textHeight,
    );
  }

  /// The code with the white it needs, in the coordinates of the box.
  static ui.Rect quietZone(CodeElement element, CodeLayout layout) {
    final quiet = (quietModules(element.kind) * layout.dots).toDouble();
    final code = layout.code;
    return isFlat(element.kind)
        ? ui.Rect.fromLTRB(
            code.left - quiet,
            code.top,
            code.right + quiet,
            code.bottom + layout.textHeight,
          )
        : code.inflate(quiet);
  }

  @override
  Future<void> paint(
    ui.Canvas canvas,
    CodeElement element,
    RenderContext context,
  ) async {
    final layout = layoutOf(element);
    if (layout == null) return;
    final CodeLayout(:symbol, :dots, :code, :textHeight) = layout;
    final flat = isFlat(element.kind);
    // White below it, so that it can also be read on a filled frame.
    canvas.drawRect(
      quietZone(element, layout),
      ui.Paint()
        ..color = paperColor
        ..isAntiAlias = false,
    );
    final ink = ui.Paint()
      ..color = inkColor
      ..isAntiAlias = false;
    for (final part in symbol.black) {
      canvas.drawRect(
        ui.Rect.fromLTWH(
          code.left + part.x * dots,
          code.top + part.y * dots,
          (part.width * dots).toDouble(),
          flat ? code.height : (part.height * dots).toDouble(),
        ),
        ink,
      );
    }
    if (textHeight > 0) await _paintText(canvas, element, layout, context);
  }

  /// What people read below the bars; EAN-13 with its check digit.
  static String textBelow(CodeKind kind, String data) {
    if (kind != CodeKind.ean13) {
      return data.replaceAll(RegExp(r'[^ -~]'), ' ').trim();
    }
    final digits = data.length == 12 ? '$data${eanCheckDigit(data)}' : data;
    return '${digits[0]} ${digits.substring(1, 7)} ${digits.substring(7)}';
  }

  /// The last digit that belongs to the first twelve.
  static int eanCheckDigit(String digits) {
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += int.parse(digits[i]) * (i.isOdd ? 3 : 1);
    }
    return (10 - sum % 10) % 10;
  }

  static Future<void> _paintText(
    ui.Canvas canvas,
    CodeElement element,
    CodeLayout layout,
    RenderContext context,
  ) async {
    final text = textBelow(element.kind, element.data);
    if (text.isEmpty) return;
    const font = InkTextStyle.defaultFontId;
    await context.fonts.ensureLoaded(font, text: text);
    TextPainter at(double size) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: context.fonts[font]?.family,
          fontSize: size,
          height: 1,
          color: inkColor,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    var painter = at(layout.textHeight - 2);
    if (painter.width > element.box.width) {
      final size = (layout.textHeight - 2) * element.box.width / painter.width;
      painter.dispose();
      painter = at(size.floorToDouble());
    }
    painter.paint(
      canvas,
      ui.Offset(
        (layout.code.center.dx - painter.width / 2).roundToDouble(),
        layout.code.bottom + 2,
      ),
    );
    painter.dispose();
  }
}
