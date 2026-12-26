import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_parsing/path_parsing.dart';

/// Where a motif comes from and under which licence it is used.
@immutable
class AssetSource {
  const AssetSource({
    required this.id,
    required this.name,
    required this.author,
    required this.license,
    required this.url,
  });

  final String id;
  final String name;
  final String author;

  /// SPDX id; the full text is in `assets/licenses/`.
  final String license;
  final String url;

  factory AssetSource.fromJson(String id, Map<String, Object?> json) =>
      AssetSource(
        id: id,
        name: json['name'] as String? ?? id,
        author: json['author'] as String? ?? '',
        license: json['license'] as String? ?? '',
        url: json['url'] as String? ?? '',
      );
}

/// One stroke or filled outline of a motif.
@immutable
class MotifShape {
  const MotifShape(this.data, {this.stroke = 0});

  /// SVG path data in the motif's own units.
  final String data;

  /// Line width; 0 means filled.
  final double stroke;
}

/// A black and white drawing that scales to any size.
class Motif {
  Motif({
    required this.id,
    required this.category,
    required this.sourceId,
    required this.width,
    required this.height,
    required this.shapes,
  });

  final String id;
  final String category;
  final String sourceId;
  final double width;
  final double height;
  final List<MotifShape> shapes;

  late final List<(ui.Path, double)> _paths = [
    for (final shape in shapes) (_parse(shape.data), shape.stroke),
  ];

  /// Draws the motif as large as fits into [size], centred.
  void paint(ui.Canvas canvas, ui.Size size, ui.Color color) {
    final scale = (size.width / width) < (size.height / height)
        ? size.width / width
        : size.height / height;
    canvas
      ..save()
      ..translate(
        (size.width - width * scale) / 2,
        (size.height - height * scale) / 2,
      )
      ..scale(scale);
    for (final (path, stroke) in _paths) {
      final paint = ui.Paint()..color = color;
      if (stroke > 0) {
        paint
          ..style = ui.PaintingStyle.stroke
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          // Thinner than two dots breaks up on paper.
          ..strokeWidth = stroke * scale < 2 ? 2 / scale : stroke;
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  factory Motif.fromJson(String category, Map<String, Object?> json) {
    final size = (json['v'] as List?) ?? const [24, 24];
    return Motif(
      id: json['id']! as String,
      category: category,
      sourceId: json['s'] as String? ?? '',
      width: (size[0] as num).toDouble(),
      height: (size[1] as num).toDouble(),
      shapes: [
        for (final shape in json['p']! as List)
          if (shape is String)
            MotifShape(shape)
          else
            MotifShape(
              (shape as Map)['d'] as String,
              stroke: (shape['w'] as num).toDouble(),
            ),
      ],
    );
  }
}

ui.Path _parse(String data) {
  final proxy = _PathProxy();
  writeSvgPathDataToPath(data, proxy);
  return proxy.path;
}

class _PathProxy extends PathProxy {
  final ui.Path path = ui.Path();

  @override
  void close() => path.close();

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
}
