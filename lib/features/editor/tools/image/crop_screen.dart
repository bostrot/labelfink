import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/dither.dart';
import '../../../../core/render/mono_bitmap.dart';
import '../../../../core/render/painters/image_painter.dart';
import '../../../../design/colors.dart';
import '../../../../design/keys.dart';
import '../../../../design/pieces.dart';
import '../../../../l10n/l10n.dart';
import 'picture_edit.dart';

sealed class CropResult {
  const CropResult();
}

class CropDone extends CropResult {
  const CropDone(this.picture, this.dither);

  final GreyPicture picture;

  /// What suits this picture best.
  final DitherMode dither;
}

/// This one does not open; the user wants to choose another.
class CropAgain extends CropResult {
  const CropAgain();
}

String pictureTrouble(BuildContext context, Object error) =>
    error is PictureTooLarge
    ? context.l10n.imageTooLarge
    : context.l10n.imageBroken;

/// As large as fits on the label, in whole dots.
(double, double) printedSize(Size picture, Size label) {
  final scale = math.min(
    label.width / picture.width,
    label.height / picture.height,
  );
  // Very long and thin pictures must not vanish.
  return (
    math.max(8, (picture.width * scale).roundToDouble()),
    math.max(8, (picture.height * scale).roundToDouble()),
  );
}

/// Crop, turn and clean a picture, with the printed dots below it.
class CropScreen extends StatefulWidget {
  const CropScreen({
    required this.bytes,
    required this.labelSize,
    this.look,
    super.key,
  });

  final Uint8List bytes;

  /// Room on the label, in dots.
  final Size labelSize;

  /// How a picture that is already on the label is printed.
  final ImageElement? look;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

enum _Shape { free, square, label }

class _CropScreenState extends State<CropScreen> {
  GreyPicture? _picture;
  Object? _error;

  /// The picture as it is shown above; owned here.
  ui.Image? _image;
  Rect _frame = Rect.zero;
  _Shape _shape = _Shape.free;
  bool _clean = false;
  bool _nothingToClean = false;

  CropDone? _result;
  ui.Image? _dots;
  int _round = 0;

  double? get _ratio => switch (_shape) {
    _Shape.free => null,
    _Shape.square => 1,
    _Shape.label => widget.labelSize.aspectRatio,
  };

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final picture = await readPicture(widget.bytes);
      await _show(picture, Offset.zero & picture.size);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _show(GreyPicture picture, Rect frame) async {
    final image = await picture.toImage();
    if (!mounted) return image.dispose();
    setState(() {
      _image?.dispose();
      _image = image;
      _picture = picture;
      _frame = frame;
    });
    _update();
  }

  /// Makes the picture as it would be used now, and its dots.
  void _update() {
    var picture = _picture!.cropped(_frame);
    final clean = _clean ? picture.withoutBackground() : null;
    // One that is on the label already has been stretched before.
    if (clean != null || widget.look == null) {
      picture = (clean ?? picture).stretched();
    }
    final dither =
        widget.look?.dither ??
        (picture.looksDrawn ? DitherMode.threshold : DitherMode.floydSteinberg);
    final (width, height) = printedSize(picture.size, widget.labelSize);
    final look =
        widget.look ??
        ImageElement(
          id: '',
          box: ElementBox(0, 0, width, height),
          imageId: '',
          dither: dither,
        );
    final w = width.round();
    final h = height.round();
    final dots = pictureDots(picture.scaled(w, h), w, h, look);
    setState(() {
      _nothingToClean = _clean && clean == null;
      _result = CropDone(picture, dither);
    });
    unawaited(_showDots(dots));
  }

  Future<void> _showDots(MonoBitmap dots) async {
    final round = ++_round;
    final image = await dots.toImage(ink: FinkColors.print);
    if (!mounted || round != _round) return image.dispose();
    setState(() {
      _dots?.dispose();
      _dots = image;
    });
  }

  @override
  void dispose() {
    _image?.dispose();
    _dots?.dispose();
    super.dispose();
  }

  void _setFrame(Rect frame, {bool settled = true}) {
    setState(() => _frame = frame);
    if (settled) _update();
  }

  void _setShape(_Shape shape) {
    _shape = shape;
    final picture = _picture!.size;
    _setFrame(switch (_ratio) {
      // Free starts with everything again.
      null => Offset.zero & picture,
      final ratio => frameWithRatio(_frame, picture, ratio),
    });
  }

  Future<void> _turn(int quarters) async {
    var picture = _picture!;
    var frame = _frame;
    for (var i = 0; i < quarters; i++) {
      frame = frameTurnedRight(frame, picture.size);
      picture = picture.turnedRight();
    }
    final ratio = _ratio;
    if (ratio != null) frame = frameWithRatio(frame, picture.size, ratio);
    await _show(picture, frame);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 0,
        title: Text(l10n.imageCrop, maxLines: 2),
        actions: [
          if (_error == null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: Gap.m),
              child: KeyButton(
                tone: KeyTone.main,
                icon: Icons.check_rounded,
                label: l10n.imageDone,
                onPressed: _result == null
                    ? null
                    : () => Navigator.pop<CropResult>(context, _result),
              ),
            ),
        ],
      ),
      body: SafeArea(top: false, child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    final error = _error;
    if (error != null) {
      return Notice(
        icon: Icons.broken_image_outlined,
        trouble: true,
        title: context.l10n.imageBrokenTitle,
        text: pictureTrouble(context, error),
        action: context.l10n.imageOther,
        onAction: () => Navigator.pop<CropResult>(context, const CropAgain()),
      );
    }
    final image = _image;
    if (image == null) return const Center(child: CircularProgressIndicator());
    final area = _CropArea(
      image: image,
      frame: _frame,
      ratio: _ratio,
      onChanged: (frame) => _setFrame(frame, settled: false),
      onSettled: _update,
      onStep: _setFrame,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth > constraints.maxHeight) {
          return Row(
            children: [
              Expanded(child: area),
              Expanded(child: SingleChildScrollView(child: _tools(context))),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: area),
            // With very large letters the tools scroll, the picture stays.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * 0.6,
              ),
              child: SingleChildScrollView(child: _tools(context)),
            ),
          ],
        );
      },
    );
  }

  Widget _tools(BuildContext context) {
    final l10n = context.l10n;
    Widget row(List<Widget> keys) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: Row(spacing: Gap.s, children: keys),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: Gap.s),
        row([
          for (final (shape, name) in [
            (_Shape.free, l10n.imageFree),
            (_Shape.square, l10n.imageSquare),
            (_Shape.label, l10n.imageWhole),
          ])
            ChoiceKey(
              label: name,
              selected: _shape == shape,
              onTap: () => _setShape(shape),
            ),
        ]),
        const SizedBox(height: Gap.s),
        row([
          IconToggle(
            icon: Icons.rotate_left_rounded,
            name: l10n.imageTurnLeft,
            selected: false,
            onTap: () => _turn(3),
          ),
          IconToggle(
            icon: Icons.rotate_right_rounded,
            name: l10n.imageTurnRight,
            selected: false,
            onTap: () => _turn(1),
          ),
          ChoiceKey(
            icon: Icons.auto_fix_high_rounded,
            label: l10n.imageClean,
            selected: _clean,
            onTap: () {
              _clean = !_clean;
              _update();
            },
          ),
        ]),
        if (_nothingToClean)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Gap.screen,
              Gap.s,
              Gap.screen,
              0,
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(l10n.imageCleanNone, style: context.text.bodySmall),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Gap.screen,
            Gap.m,
            Gap.screen,
            Gap.l,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Text(l10n.imagePreview, style: context.text.bodySmall),
              ),
              const SizedBox(height: Gap.xs),
              Semantics(
                image: true,
                label: l10n.imagePreview,
                child: AspectRatio(
                  aspectRatio: widget.labelSize.aspectRatio,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.colors.paper,
                      borderRadius: BorderRadius.circular(Gap.xs),
                    ),
                    child: CustomPaint(
                      painter: _DotsPainter(_dots, widget.labelSize),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The dots in the middle of an empty label.
class _DotsPainter extends CustomPainter {
  _DotsPainter(this.dots, this.label);

  final ui.Image? dots;
  final Size label;

  @override
  void paint(Canvas canvas, Size size) {
    final dots = this.dots;
    if (dots == null) return;
    final scale = size.width / label.width;
    canvas
      ..clipRect(Offset.zero & size)
      ..drawImageRect(
        dots,
        Offset.zero & Size(dots.width.toDouble(), dots.height.toDouble()),
        Rect.fromCenter(
          center: size.center(Offset.zero),
          width: dots.width * scale,
          height: dots.height * scale,
        ),
        Paint()
          ..filterQuality = scale > 1
              ? FilterQuality.none
              : FilterQuality.medium,
      );
  }

  @override
  bool shouldRepaint(_DotsPainter old) =>
      !identical(old.dots, dots) || old.label != label;
}

/// The picture with a frame around the part to keep. Corners and sides can
/// be pulled, the inside moves the frame. For screen readers every side is
/// something to turn up and down.
class _CropArea extends StatefulWidget {
  const _CropArea({
    required this.image,
    required this.frame,
    required this.ratio,
    required this.onChanged,
    required this.onSettled,
    required this.onStep,
  });

  final ui.Image image;
  final Rect frame;
  final double? ratio;
  final ValueChanged<Rect> onChanged;
  final VoidCallback onSettled;

  /// A change that is finished at once.
  final ValueChanged<Rect> onStep;

  @override
  State<_CropArea> createState() => _CropAreaState();
}

class _CropAreaState extends State<_CropArea> {
  static const double _reach = 32;
  static const double _target = 48;

  /// Null: nothing in hand. Zero: the whole frame.
  Offset? _side;
  Rect _startFrame = Rect.zero;
  Offset _startPoint = Offset.zero;

  Size get _picture =>
      Size(widget.image.width.toDouble(), widget.image.height.toDouble());

  /// What a finger at [point] takes hold of; [frame] is on screen.
  static Offset? _sideAt(Offset point, Rect frame) {
    // In a small frame the middle still has to move it.
    double reach(double side) =>
        frame.contains(point) ? math.min(_reach, side / 3) : _reach;
    int pull(double at, double low, double high) {
      final within = reach(high - low);
      final toLow = (at - low).abs();
      final toHigh = (at - high).abs();
      if (math.min(toLow, toHigh) > within) return 0;
      return toLow < toHigh ? -1 : 1;
    }

    if (!frame.inflate(_reach).contains(point)) return null;
    return Offset(
      pull(point.dx, frame.left, frame.right).toDouble(),
      pull(point.dy, frame.top, frame.bottom).toDouble(),
    );
  }

  void _start(Offset point, Rect shown, double scale) {
    final frame = widget.frame;
    final onScreen = Rect.fromLTRB(
      shown.left + frame.left * scale,
      shown.top + frame.top * scale,
      shown.left + frame.right * scale,
      shown.top + frame.bottom * scale,
    );
    _side = _sideAt(point, onScreen);
    _startFrame = frame;
    _startPoint = point;
  }

  void _move(Offset point, double scale) {
    final side = _side;
    if (side == null) return;
    final by = (point - _startPoint) / scale;
    widget.onChanged(
      side == Offset.zero
          ? frameInside(_startFrame.shift(by), _picture)
          : framePulled(_startFrame, side, by, _picture, ratio: widget.ratio),
    );
  }

  void _end() {
    if (_side == null) return;
    _side = null;
    widget.onSettled();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = Rect.fromLTRB(
        Gap.xl,
        Gap.l,
        constraints.maxWidth - Gap.xl,
        math.max(Gap.l + 1, constraints.maxHeight - Gap.l),
      );
      final scale = math.min(
        room.width / _picture.width,
        room.height / _picture.height,
      );
      final shown = Rect.fromCenter(
        center: room.center,
        width: _picture.width * scale,
        height: _picture.height * scale,
      );
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        excludeFromSemantics: true,
        onPanStart: (details) => _start(details.localPosition, shown, scale),
        onPanUpdate: (details) => _move(details.localPosition, scale),
        onPanEnd: (_) => _end(),
        onPanCancel: _end,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _CropPainter(
                  image: widget.image,
                  shown: shown,
                  frame: widget.frame,
                  colors: context.colors,
                ),
              ),
            ),
            ..._handles(context, shown, scale),
          ],
        ),
      );
    },
  );

  List<Widget> _handles(BuildContext context, Rect shown, double scale) {
    final l10n = context.l10n;
    final frame = widget.frame;
    final percent = NumberFormat.percentPattern(l10n.localeName);
    final picture = _picture;
    return [
      for (final (side, name, cut, at) in [
        (
          const Offset(-1, 0),
          l10n.imageCutLeft,
          frame.left / picture.width,
          frame.centerLeft,
        ),
        (
          const Offset(0, -1),
          l10n.imageCutTop,
          frame.top / picture.height,
          frame.topCenter,
        ),
        (
          const Offset(1, 0),
          l10n.imageCutRight,
          1 - frame.right / picture.width,
          frame.centerRight,
        ),
        (
          const Offset(0, 1),
          l10n.imageCutBottom,
          1 - frame.bottom / picture.height,
          frame.bottomCenter,
        ),
      ])
        () {
          final middle = shown.topLeft + at * scale;
          Rect stepped(double part) => framePulled(
            frame,
            side,
            Offset(side.dx * picture.width, side.dy * picture.height) * -part,
            picture,
            ratio: widget.ratio,
          );
          String words(double part) => percent.format(part.clamp(0, 1));
          return Positioned(
            left: middle.dx - _target / 2,
            top: middle.dy - _target / 2,
            width: _target,
            height: _target,
            child: Semantics(
              container: true,
              slider: true,
              label: name,
              value: words(cut),
              increasedValue: words(cut + 0.05),
              decreasedValue: words(cut - 0.05),
              onIncrease: () => widget.onStep(stepped(0.05)),
              onDecrease: () => widget.onStep(stepped(-0.05)),
            ),
          );
        }(),
    ];
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter({
    required this.image,
    required this.shown,
    required this.frame,
    required this.colors,
  });

  final ui.Image image;
  final Rect shown;
  final Rect frame;
  final FinkColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = shown.width / image.width;
    final kept = Rect.fromLTRB(
      shown.left + frame.left * scale,
      shown.top + frame.top * scale,
      shown.left + frame.right * scale,
      shown.top + frame.bottom * scale,
    );
    canvas
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        shown,
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(shown.inflate(0.5))
          ..addRect(kept),
        Paint()..color = colors.liner.withValues(alpha: 0.75),
      );
    // Light in dark, so the frame shows on every picture.
    for (final (color, width) in [(colors.slot, 5.0), (colors.onSlot, 2.0)]) {
      final line = Paint()
        ..color = color
        ..strokeWidth = width
        ..style = PaintingStyle.stroke;
      canvas.drawRect(kept, line);
    }
    final fill = Paint()..color = colors.onSlot;
    final rim = Paint()
      ..color = colors.slot
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final corner in [
      kept.topLeft,
      kept.topRight,
      kept.bottomLeft,
      kept.bottomRight,
    ]) {
      canvas
        ..drawCircle(corner, 9, fill)
        ..drawCircle(corner, 9, rim);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      !identical(old.image, image) ||
      old.shown != shown ||
      old.frame != frame ||
      old.colors != colors;
}
