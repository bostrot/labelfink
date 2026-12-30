import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../in_sight.dart';
import '../../model/label_element.dart';
import '../dither.dart';
import '../label_renderer.dart';
import '../mono_bitmap.dart';

/// The file is a picture, but too large to open on a phone.
class PictureTooLarge implements Exception {
  const PictureTooLarge();
}

/// The file is damaged or no picture at all.
class PictureBroken implements Exception {
  const PictureBroken();
}

/// Longest side of a picture in memory. A label is a few hundred dots long.
const int _longestSide = 1600;

/// A JPEG is made smaller while it is read; everything else has to fit into
/// memory as a whole first.
const int _mostPixels = 52000000;
const int _mostJpegPixels = 250000000;

/// Opens a picture file, small enough to work with. Throws [PictureTooLarge]
/// or [PictureBroken].
Future<GreyPicture> readPicture(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final (width, height) = (descriptor.width, descriptor.height);
    final isJpeg = bytes.length > 2 && bytes[0] == 0xff && bytes[1] == 0xd8;
    if (width * height > (isJpeg ? _mostJpegPixels : _mostPixels)) {
      throw const PictureTooLarge();
    }
    final scale = _longestSide / math.max(width, height);
    await inSight();
    codec = scale < 1
        ? await descriptor.instantiateCodec(
            targetWidth: math.max(1, (width * scale).round()),
            targetHeight: math.max(1, (height * scale).round()),
          )
        : await descriptor.instantiateCodec();
    image = (await codec.getNextFrame()).image;
    return await GreyPicture.fromImage(image);
  } on PictureTooLarge {
    rethrow;
  } on Object {
    throw const PictureBroken();
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// The dots of a picture that fills [width] by [height] dots.
MonoBitmap pictureDots(
  Float32List grey,
  int width,
  int height,
  ImageElement look,
) => ditherGrey(
  look.dither == DitherMode.threshold ? grey : sharpened(grey, width, height),
  width,
  height,
  mode: look.dither,
  brightness: look.brightness,
  contrast: look.contrast,
  invert: look.invert,
);

/// Pictures, dithered at the exact size and angle they are printed in.
class ImagePainter implements ElementPainter<ImageElement> {
  const ImagePainter();

  /// More than any label has; a damaged label file could ask for it.
  static const int _mostDots = 4000000;

  @override
  Future<void> paint(
    ui.Canvas canvas,
    ImageElement element,
    RenderContext context,
  ) async {
    final box = element.box;
    if (box.width.round() < 1 ||
        box.height.round() < 1 ||
        box.width * box.height > _mostDots) {
      return;
    }
    final GreyPicture picture;
    try {
      final bytes = await context.readImage(element.imageId);
      if (bytes == null) throw const PictureBroken();
      picture = await readPicture(bytes);
    } on Object {
      // The rest of the label still counts, but nobody should print this
      // without seeing that something is missing.
      _paintMissing(canvas, box);
      return;
    }
    final width = box.width.round();
    final height = box.height.round();
    final grey = picture.scaled(width, height);
    if (box.turns == 0) {
      final dots = pictureDots(grey, width, height, element);
      await _paintDots(canvas, dots, ui.Offset.zero);
    } else {
      await _paintTurned(canvas, grey, width, height, element);
    }
  }

  /// Turning finished dots would tear holes into them, so the greys are
  /// turned first and become dots on the label itself.
  static Future<void> _paintTurned(
    ui.Canvas canvas,
    Float32List grey,
    int width,
    int height,
    ImageElement element,
  ) async {
    final turn = canvas.getTransform();
    final corners = [
      for (final (x, y) in [(0, 0), (width, 0), (0, height), (width, height)])
        ui.Offset(
          turn[0] * x + turn[4] * y + turn[12],
          turn[1] * x + turn[5] * y + turn[13],
        ),
    ];
    // A hair less, or rounding errors would add an empty row.
    final left = (corners.map((c) => c.dx).reduce(math.min) + 1e-3).floor();
    final top = (corners.map((c) => c.dy).reduce(math.min) + 1e-3).floor();
    final right = (corners.map((c) => c.dx).reduce(math.max) - 1e-3).ceil();
    final bottom = (corners.map((c) => c.dy).reduce(math.max) - 1e-3).ceil();
    final across = right - left;
    final down = bottom - top;

    final upright = await GreyPicture(
      width,
      height,
      Uint8List.fromList([for (final value in grey) (value * 255).round()]),
    ).toImage();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..translate(-left.toDouble(), -top.toDouble())
      ..transform(turn)
      ..drawImage(
        upright,
        ui.Offset.zero,
        ui.Paint()..filterQuality = ui.FilterQuality.low,
      );
    final record = recorder.endRecording();
    await inSight();
    final image = await record.toImage(across, down);
    record.dispose();
    upright.dispose();
    final data = (await image.toByteData())!;
    image.dispose();

    final turned = Float32List(across * down);
    final covered = List<bool>.filled(turned.length, false);
    for (var i = 0; i < turned.length; i++) {
      final opacity = data.getUint8(i * 4 + 3);
      covered[i] = opacity >= 128;
      turned[i] = covered[i]
          ? math.min(1, data.getUint8(i * 4) / opacity)
          // Outside is paper, whatever happens to the picture.
          : (element.invert ? 0 : 1);
    }
    final dots = pictureDots(turned, across, down, element);
    for (var i = 0; i < turned.length; i++) {
      if (!covered[i]) dots.dots[i] = 0;
    }

    final size = turn[0] * turn[5] - turn[1] * turn[4];
    canvas
      ..save()
      ..transform(
        // Back to the label's own dots.
        Float64List(16)
          ..[0] = turn[5] / size
          ..[1] = -turn[1] / size
          ..[4] = -turn[4] / size
          ..[5] = turn[0] / size
          ..[10] = 1
          ..[12] = (turn[4] * turn[13] - turn[5] * turn[12]) / size
          ..[13] = (turn[1] * turn[12] - turn[0] * turn[13]) / size
          ..[15] = 1,
      );
    await _paintDots(canvas, dots, ui.Offset(left.toDouble(), top.toDouble()));
    canvas.restore();
  }

  static Future<void> _paintDots(
    ui.Canvas canvas,
    MonoBitmap dots,
    ui.Offset at,
  ) async {
    final image = await dots.toImage(ink: inkColor);
    canvas.drawImage(
      image,
      at,
      ui.Paint()..filterQuality = ui.FilterQuality.none,
    );
    image.dispose();
  }

  static void _paintMissing(ui.Canvas canvas, ElementBox box) {
    final paint = ui.Paint()
      ..color = inkColor
      ..strokeWidth = 2
      ..style = ui.PaintingStyle.stroke;
    canvas
      ..drawRect(ui.Rect.fromLTRB(1, 1, box.width - 1, box.height - 1), paint)
      ..drawLine(ui.Offset.zero, ui.Offset(box.width, box.height), paint)
      ..drawLine(ui.Offset(0, box.height), ui.Offset(box.width, 0), paint);
  }
}
