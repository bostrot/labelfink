import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/design/colors.dart';
import 'package:path_parsing/path_parsing.dart';

/// Makes every icon of the app from tool/brand/finch.svg:
///
///     flutter test tool/brand --dart-define=WRITE=true
///
/// Without WRITE it checks that the files still fit the drawing.
const _write = bool.fromEnvironment('WRITE');

const _res = 'android/app/src/main/res';
const _ios = 'ios/Runner/Assets.xcassets';

/// Android's icon canvas. A launcher shows at most the middle 72, a round one
/// surely the middle 66.
const double _canvas = 108;
const double _shown = 72;
const double _safe = 66;

/// The part of the canvas in the notification icon.
const double _notice = 60;

void main() {
  final svg = File('tool/brand/finch.svg').readAsStringSync();
  final background = _shapes(svg, 'background');
  final finch = _shapes(svg, 'finch');
  final mono = _shapes(svg, 'mono');

  void drawIcon(ui.Canvas canvas) {
    _draw(canvas, background);
    _draw(canvas, finch);
  }

  final texts = {
    '$_res/drawable/ic_finch.xml': _vector(finch),
    '$_res/drawable/ic_finch_mono.xml': _vector(mono),
    '$_res/drawable/ic_notice.xml': _vector(mono, small: true),
    '$_res/mipmap-anydpi-v26/ic_launcher.xml': _adaptive,
    '$_res/values/colors.xml': _colors({
      'icon_background': background.single.fill!,
      'splash_background': FinkColors.light.liner,
    }),
    '$_res/values-night/colors.xml': _colors({
      'splash_background': FinkColors.dark.liner,
    }),
    '$_ios/AppIcon.appiconset/Contents.json': _assets({
      'images': [
        {
          'filename': 'AppIcon.png',
          'idiom': 'universal',
          'platform': 'ios',
          'size': '1024x1024',
        },
      ],
    }),
    '$_ios/LaunchImage.imageset/Contents.json': _assets({
      'images': [
        for (final scale in _scales)
          {
            'filename': 'LaunchImage@${scale}x.png',
            'idiom': 'universal',
            'scale': '${scale}x',
          },
      ],
    }),
    '$_ios/LaunchBackground.colorset/Contents.json': _assets({
      'colors': [
        {'color': _iosColor(FinkColors.light.liner), 'idiom': 'universal'},
        {
          'appearances': [
            {'appearance': 'luminosity', 'value': 'dark'},
          ],
          'color': _iosColor(FinkColors.dark.liner),
          'idiom': 'universal',
        },
      ],
    }),
  };

  // Android uses the adaptive icon; these are for stores and tools that only
  // read pictures.
  final pictures = <String, Future<ui.Image> Function()>{
    for (final MapEntry(key: density, value: size) in {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    }.entries)
      '$_res/mipmap-$density/ic_launcher.png': () =>
          _picture(size, drawIcon, margin: 1 / 24, corner: 0.22),
    // The Play Store wants a full square and rounds it by itself.
    'docs/images/store-icon.png': () => _picture(512, drawIcon),
    'docs/images/icon.png': () => _picture(512, drawIcon, corner: 0.22),
    // The start screen: the finch alone, as large as on Android.
    for (final scale in _scales)
      '$_ios/LaunchImage.imageset/LaunchImage@${scale}x.png': () =>
          _picture(192 * scale, (canvas) => _draw(canvas, finch)),
  };

  // iOS makes every size from this one and rounds it by itself. The App Store
  // refuses a picture that could be transparent, so it has no alpha at all.
  const solid = '$_ios/AppIcon.appiconset/AppIcon.png';
  pictures[solid] = () => _picture(1024, drawIcon);

  texts.forEach((path, text) {
    test(path, () {
      final file = File(path);
      if (_write) {
        file
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }
      expect(file.readAsStringSync(), text, reason: _old);
    });
  });

  pictures.forEach((path, make) {
    test(path, () async {
      final file = File(path);
      final image = await make();
      if (_write) {
        file
          ..createSync(recursive: true)
          ..writeAsBytesSync(
            path == solid ? await _solidPng(image) : await _png(image),
          );
      }
      final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
      final saved = (await codec.getNextFrame()).image;
      expect((saved.width, saved.height), (image.width, image.height));
      // Edges may differ a little from one computer to the next.
      expect(await _difference(saved, image), lessThan(1), reason: _old);
    });
  });

  test('the icon for the App Store has no transparency', () {
    // The colour type in the head of a PNG; 2 is RGB without alpha.
    expect(File(solid).readAsBytesSync()[25], 2);
  });

  test('a round mask cuts nothing off', () {
    for (final shape in [...finch, ...mono]) {
      expect(shape.reach, lessThanOrEqualTo(_safe / 2), reason: shape.data);
    }
  });

  test('the drawing uses the colours of the app', () {
    const fink = FinkColors.light;
    expect(background.single.fill, fink.teal);
    expect(
      finch.map((s) => s.fill),
      containsAll([fink.paper, fink.ink, fink.face, fink.wing]),
    );
  });

  test('the one-colour finch has one colour', () {
    expect(
      {for (final s in mono) s.fill ?? s.stroke},
      {const Color(0xffffffff)},
    );
  });
}

const _old = 'Run: flutter test tool/brand --dart-define=WRITE=true';

class _Shape {
  _Shape(Map<String, String> attributes)
    : data = attributes['d']!,
      fill = _color(attributes['fill']),
      stroke = _color(attributes['stroke']),
      strokeWidth = double.parse(attributes['stroke-width'] ?? '0'),
      evenOdd = attributes['fill-rule'] == 'evenodd' {
    writeSvgPathDataToPath(data, _PathSink(path));
    if (evenOdd) path.fillType = ui.PathFillType.evenOdd;
  }

  final String data;
  final Color? fill;
  final Color? stroke;
  final double strokeWidth;
  final bool evenOdd;
  final ui.Path path = ui.Path();

  /// How far the shape gets from the middle of the canvas.
  double get reach {
    const middle = Offset(_canvas / 2, _canvas / 2);
    var most = 0.0;
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at <= metric.length; at += 0.25) {
        final point = metric.getTangentForOffset(at)!.position;
        most = math.max(most, (point - middle).distance);
      }
    }
    return most + strokeWidth / 2;
  }
}

/// The paths of one `<g>`. Anything the script does not know is an error, so
/// that no icon silently lacks a part.
List<_Shape> _shapes(String svg, String id) {
  final group = RegExp(
    '<g id="$id"[^>]*>(.*?)</g>',
    dotAll: true,
  ).firstMatch(svg)![1]!.replaceAll(RegExp('<!--.*?-->', dotAll: true), '');
  final path = RegExp('<path([^>]*)/>');
  final rest = group.replaceAll(path, '').trim();
  if (rest.isNotEmpty) throw FormatException('Only <path> works', rest);
  return [
    for (final match in path.allMatches(group))
      _Shape({
        for (final a in RegExp('([a-z-]+)="([^"]*)"').allMatches(match[1]!))
          a[1]!: a[2]!,
      }),
  ];
}

Color? _color(String? text) => text == null || text == 'none'
    ? null
    : Color(0xff000000 | int.parse(text.substring(1), radix: 16));

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

void _draw(ui.Canvas canvas, List<_Shape> shapes) {
  for (final shape in shapes) {
    if (shape.fill case final color?) {
      canvas.drawPath(shape.path, ui.Paint()..color = color);
    }
    if (shape.stroke case final color?) {
      canvas.drawPath(
        shape.path,
        ui.Paint()
          ..color = color
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = shape.strokeWidth
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round,
      );
    }
  }
}

/// The part of the canvas a launcher shows, [size] dots wide. [margin] and
/// [corner] are parts of the size.
Future<ui.Image> _picture(
  int size,
  void Function(ui.Canvas canvas) draw, {
  double margin = 0,
  double corner = 0,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final box = Rect.fromLTWH(
    0,
    0,
    size * 1.0,
    size * 1.0,
  ).deflate(size * margin);
  if (corner > 0) {
    canvas.clipRRect(
      RRect.fromRectAndRadius(box, Radius.circular(box.width * corner)),
    );
  }
  canvas
    ..translate(box.left, box.top)
    ..scale(box.width / _shown)
    ..translate((_shown - _canvas) / 2, (_shown - _canvas) / 2);
  draw(canvas);
  return recorder.endRecording().toImage(size, size);
}

Future<Uint8List> _png(ui.Image image) async =>
    (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();

/// Flutter always writes the alpha of a picture; this leaves it out.
Future<Uint8List> _solidPng(ui.Image image) async {
  final (width, height) = (image.width, image.height);
  final rgba = (await image.toByteData())!.buffer.asUint8List();
  final rows = BytesBuilder(copy: false);
  for (var y = 0; y < height; y++) {
    final row = Uint8List(1 + width * 3); // 0: the row as it is
    for (var x = 0; x < width; x++) {
      final from = (y * width + x) * 4;
      expect(rgba[from + 3], 255, reason: 'see-through at $x, $y');
      row.setRange(1 + x * 3, 4 + x * 3, rgba, from);
    }
    rows.add(row);
  }
  final head = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bits per colour
    ..setUint8(9, 2); // RGB
  final out = BytesBuilder()
    ..add([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  void chunk(String name, List<int> data) {
    final body = [...name.codeUnits, ...data];
    out
      ..add(_uint32(data.length))
      ..add(body)
      ..add(_uint32(_crc(body)));
  }

  chunk('IHDR', head.buffer.asUint8List());
  chunk('sRGB', [0]);
  chunk('IDAT', ZLibCodec(level: 9).encode(rows.takeBytes()));
  chunk('IEND', const []);
  return out.takeBytes();
}

List<int> _uint32(int value) =>
    (ByteData(4)..setUint32(0, value)).buffer.asUint8List();

int _crc(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}

/// Mean difference per colour value, 0 to 255.
Future<double> _difference(ui.Image a, ui.Image b) async {
  Future<Uint8List> bytes(ui.Image image) async =>
      (await image.toByteData())!.buffer.asUint8List();
  final (left, right) = (await bytes(a), await bytes(b));
  var sum = 0;
  for (var i = 0; i < left.length; i++) {
    sum += (left[i] - right[i]).abs();
  }
  return sum / left.length;
}

const _head =
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<!-- Made by tool/brand/icons_test.dart; do not edit. -->\n';
const _android = 'xmlns:android="http://schemas.android.com/apk/res/android"';

/// [small] is for the bar at the top of the phone: 24 dp and hardly a margin.
String _vector(List<_Shape> shapes, {bool small = false}) {
  final side = small ? 24 : 108;
  const from = (_canvas - _notice) / 2;
  final out = StringBuffer(
    '$_head<vector $_android\n'
    '    android:width="${side}dp"\n'
    '    android:height="${side}dp"\n'
    '    android:viewportWidth="${(small ? _notice : _canvas).round()}"\n'
    '    android:viewportHeight="${(small ? _notice : _canvas).round()}">\n',
  );
  if (small) {
    out.writeln(
      '    <group android:translateX="-$from" android:translateY="-$from">',
    );
  }
  for (final shape in shapes) {
    out.writeln('    <path');
    if (shape.fill case final color?) {
      out.writeln('        android:fillColor="${_hex(color)}"');
    }
    if (shape.evenOdd) out.writeln('        android:fillType="evenOdd"');
    if (shape.stroke case final color?) {
      out
        ..writeln('        android:strokeColor="${_hex(color)}"')
        ..writeln('        android:strokeWidth="${shape.strokeWidth}"')
        ..writeln('        android:strokeLineCap="round"')
        ..writeln('        android:strokeLineJoin="round"');
    }
    out.writeln('        android:pathData="${shape.data}" />');
  }
  if (small) out.writeln('    </group>');
  return '$out</vector>\n';
}

const _adaptive =
    '$_head<adaptive-icon $_android>\n'
    '    <background android:drawable="@color/icon_background" />\n'
    '    <foreground android:drawable="@drawable/ic_finch" />\n'
    '    <monochrome android:drawable="@drawable/ic_finch_mono" />\n'
    '</adaptive-icon>\n';

String _colors(Map<String, Color> colors) => [
  '$_head<resources>',
  for (final MapEntry(:key, :value) in colors.entries)
    '    <color name="$key">${_hex(value)}</color>',
  '</resources>\n',
].join('\n');

const _scales = [1, 2, 3];

String _assets(Map<String, Object> content) =>
    '${const JsonEncoder.withIndent('  ').convert({
      ...content,
      'info': {'author': 'xcode', 'version': 1},
    })}\n';

Map<String, Object> _iosColor(Color color) {
  final hex = _hex(color).substring(1).toUpperCase();
  return {
    'color-space': 'srgb',
    'components': {
      'alpha': '1.000',
      'blue': '0x${hex.substring(4)}',
      'green': '0x${hex.substring(2, 4)}',
      'red': '0x${hex.substring(0, 2)}',
    },
  };
}

class _PathSink extends PathProxy {
  _PathSink(this.path);

  final ui.Path path;

  @override
  void close() => path.close();

  @override
  void cubicTo(double a, double b, double c, double d, double e, double f) =>
      path.cubicTo(a, b, c, d, e, f);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
}
