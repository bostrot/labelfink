import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/render/in_sight.dart';
import '../core/storage/label_check.dart';
import '../app/providers.dart';
import '../core/model/cable_fold.dart';
import '../core/model/label_document.dart';
import '../core/model/label_element.dart';
import '../core/model/label_media.dart';
import '../core/model/label_series.dart';
import '../core/render/label_pages.dart';
import '../core/render/label_renderer.dart';
import 'colors.dart';

/// A label as it will come out of the printer: the renderer's own dots on
/// paper in the right proportions. Fills the width it is given.
class LabelView extends ConsumerStatefulWidget {
  const LabelView({
    required this.label,
    this.semanticLabel,
    this.showUnprintable = false,
    this.inHand,
    super.key,
  });

  final LabelDocument label;
  final String? semanticLabel;

  /// Marks the strips the print head does not reach.
  final bool showUnprintable;

  /// Id of the element a finger is moving. Only this one is drawn again for
  /// every step, so a full label moves as smoothly as an empty one.
  final String? inHand;

  /// Paper height for a width, including the strips next to the print head.
  static double heightFor(LabelMedia media, double width) =>
      width * media.widthMm / media.lengthMm;

  @override
  ConsumerState<LabelView> createState() => _LabelViewState();
}

/// Dots to draw, moved by whole dots.
typedef _Layer = ({ui.Image image, Offset offset});

class _LabelViewState extends ConsumerState<LabelView> {
  /// What is on screen; owns its images.
  List<_Layer> _layers = const [];
  _Hand? _hand;
  bool _working = false;
  LabelDocument? _next;

  /// How a list set its texts the last time, by id.
  final _known = <String, TextElement>{};

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(LabelView old) {
    super.didUpdateWidget(old);
    if (old.inHand != widget.inHand || !_looksLike(old.label)) _schedule();
  }

  /// Saving, pinning and printing change a label but not its dots.
  bool _looksLike(LabelDocument old) =>
      identical(old, widget.label) ||
      labelContent(old) == labelContent(widget.label);

  void _schedule() {
    _next = widget.label;
    if (!_working) unawaited(_render());
  }

  /// One at a time, and only the newest: keeps up while a finger drags.
  Future<void> _render() async {
    _working = true;
    while (_next != null && mounted) {
      final label = _next!;
      _next = null;
      if (!needsOthers(label)) {
        await _draw(label);
      } else if (widget.inHand != null) {
        // The others would take too long for every step of a finger.
        await _draw(_alone(label));
      } else {
        await _drawOfMany(label);
      }
    }
    _working = false;
    if (mounted) return;
    _hand?.dispose();
    _hand = null;
  }

  /// The first label of a list. The size of its words depends on all of them,
  /// which can take a while: until then it shows on its own.
  Future<void> _drawOfMany(LabelDocument label) async {
    final work = settle(
      ref.read(rendererProvider),
      label,
      look: () {
        if (!mounted || _next != null) throw const OldWork();
      },
    ).then<LabelDocument?>((pages) => pages.first.label);
    final late = Completer<LabelDocument?>();
    final patience = Timer(
      const Duration(milliseconds: 300),
      () => late.complete(null),
    );
    try {
      var settled = await Future.any([work, late.future]);
      if (settled == null) {
        await _draw(_alone(label));
        settled = await work;
      }
      _known.clear();
      for (final element in settled!.elements) {
        if (element is TextElement && !element.style.autoFit) {
          _known[element.id] = element;
        }
      }
      await _draw(settled);
    } on OldWork {
      // The newer one is next.
    } finally {
      patience.cancel();
      work.ignore();
    }
  }

  /// [label] without the others, in the sizes of before when there are any.
  LabelDocument _alone(LabelDocument label) => label.copyWith(
    series: LabelSeries(on: label.series.on),
    elements: [
      for (final element in label.elements)
        if ((element, _known[element.id]) case (
          final TextElement text,
          final known?,
        ))
          text.copyWith(
            style: text.style.autoFit
                ? text.style.fixedAt(known.style.size)
                : null,
            base: text.box.height == known.box.height ? known.base : null,
          )
        else
          element,
    ],
  );

  Future<void> _draw(LabelDocument label) async {
    if (mounted) {
      final renderer = ref.read(rendererProvider);
      // On a cable label the copies move the other way: draw all of it.
      final index = label.cable != null
          ? -1
          : label.elements.indexWhere((e) => e.id == widget.inHand);
      List<_Layer> layers;
      if (index < 0) {
        _hand?.dispose();
        _hand = null;
        final dots = await renderer.render(label);
        layers = [
          (
            image: await dots.toImage(ink: FinkColors.print),
            offset: Offset.zero,
          ),
        ];
      } else {
        layers = await (_hand ??= _Hand()).draw(renderer, label, index);
      }
      if (!mounted) {
        _free(layers);
        _hand?.dispose();
        _hand = null;
        return;
      }
      setState(() {
        _free(_layers);
        _layers = layers;
      });
    }
  }

  /// How wide the empty middle is on screen; null when nothing is folded.
  static double? _fold(LabelDocument label, double perMm) {
    final media = label.media;
    final cable = label.cable ?? const CableFold();
    if (label.cable == null && media.tailMm == 0) return null;
    if (cable.styleOn(media) != CableStyle.flag) return null;
    return math.min(cable.emptyMm(media), media.lengthMm) * perMm;
  }

  static void _free(List<_Layer> layers) {
    for (final layer in layers) {
      layer.image.dispose();
    }
  }

  @override
  void dispose() {
    _free(_layers);
    // Still in use while drawing; _render cleans up then.
    if (!_working) _hand?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(rendererProvider, (_, _) => _schedule());
    final media = widget.label.media;
    final colors = context.colors;
    final paper = switch (media.color) {
      MediaColor.pink => const Color(0xffffd3dd),
      MediaColor.blue => const Color(0xffcfe6fb),
      MediaColor.yellow => const Color(0xfffff0a8),
      MediaColor.transparent => Color.lerp(colors.paper, colors.line, 0.25)!,
      MediaColor.white || MediaColor.unknown => colors.paper,
    };
    return Semantics(
      image: true,
      label: widget.semanticLabel ?? widget.label.title,
      child: AspectRatio(
        aspectRatio: media.lengthMm / media.widthMm,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final perMm = constraints.maxWidth / media.lengthMm;
            final edge = (media.widthMm - LabelMedia.headMm) / 2 * perMm;
            final round = media.kind == MediaKind.continuous ? 0.0 : 1.6;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: paper,
                borderRadius: BorderRadius.circular(round * perMm),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 3,
                    offset: Offset(0, 1.5),
                  ),
                ],
              ),
              child: CustomPaint(
                painter: _DotPainter(
                  _layers,
                  paper,
                  edge < 0 ? 0 : edge,
                  widget.showUnprintable ? colors.teal : null,
                  _fold(widget.label, perMm),
                  colors.teal,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Draws a label in three layers while one element is in hand: what is below,
/// the element, what is above. Moving it only moves its layer.
class _Hand {
  List<LabelElement>? _still;
  LabelMedia? _media;
  ui.Image? _below;
  ui.Image? _above;
  ui.Image? _element;
  String? _look;
  ElementBox? _box;

  /// White in the layers, so that it can be tinted like the paper.
  static const int _paper = 0xffffffff;

  Future<List<_Layer>> draw(
    LabelRenderer renderer,
    LabelDocument label,
    int index,
  ) async {
    final hand = label.elements[index];
    final still = [...label.elements]..removeAt(index);
    if (_media != label.media || !listEquals(still, _still)) {
      final below = await _cutOut(
        renderer,
        label.copyWith(elements: label.elements.sublist(0, index)),
      );
      final above = await _cutOut(
        renderer,
        label.copyWith(elements: label.elements.sublist(index + 1)),
      );
      _below?.dispose();
      _above?.dispose();
      _below = below;
      _above = above;
      _still = still;
    }
    final look = jsonEncode(hand.withBox(const ElementBox(0, 0, 0, 0)));
    if (_media != label.media || look != _look || !_onlyMoved(hand.box)) {
      final element = await _cutOut(renderer, label.copyWith(elements: [hand]));
      _element?.dispose();
      _element = element;
      _look = look;
      // Drawn at the rim, a part of it may be missing: draw it again then.
      _box = _isWhole(hand.box, label.media) ? hand.box : null;
      _media = label.media;
      return _layers(Offset.zero);
    }
    return _layers(Offset(hand.box.x - _box!.x, hand.box.y - _box!.y));
  }

  List<_Layer> _layers(Offset offset) => [
    if (_below != null) (image: _below!.clone(), offset: Offset.zero),
    if (_element != null) (image: _element!.clone(), offset: offset),
    if (_above != null) (image: _above!.clone(), offset: Offset.zero),
  ];

  bool _onlyMoved(ElementBox box) {
    final old = _box;
    if (old == null) return false;
    bool whole(double way) => way == way.roundToDouble();
    return old.copyWith(x: box.x, y: box.y) == box &&
        whole(box.x - old.x) &&
        whole(box.y - old.y);
  }

  static bool _isWhole(ElementBox box, LabelMedia media) {
    final reach = Offset(box.width, box.height).distance / 2;
    final upright = box.turns == 0;
    final x = upright ? box.width / 2 : reach;
    final y = upright ? box.height / 2 : reach;
    return box.centerX - x >= 0 &&
        box.centerY - y >= 0 &&
        box.centerX + x <= media.dotsX &&
        box.centerY + y <= media.dotsY;
  }

  /// The renderer always starts with white paper. Drawing once on white and
  /// once on black shows which dots belong to the elements.
  static Future<ui.Image?> _cutOut(
    LabelRenderer renderer,
    LabelDocument label,
  ) async {
    if (label.elements.isEmpty) return null;
    final onWhite = await renderer.render(label);
    final onBlack = await renderer.render(
      label.copyWith(
        elements: [
          FrameElement(
            id: 'ground',
            box: ElementBox(
              -8,
              -8,
              label.media.dotsX + 16,
              label.media.dotsY + 16,
            ),
            shape: FrameShape.rectangle,
            filled: true,
          ),
          ...label.elements,
        ],
      ),
    );
    final ink = FinkColors.print.toARGB32();
    final rgba = Uint8List(onWhite.dots.length * 4);
    for (var i = 0; i < onWhite.dots.length; i++) {
      final int argb;
      if (onWhite.dots[i] != 0) {
        argb = ink;
      } else if (onBlack.dots[i] == 0) {
        argb = _paper;
      } else {
        continue;
      }
      rgba[i * 4] = (argb >> 16) & 0xff;
      rgba[i * 4 + 1] = (argb >> 8) & 0xff;
      rgba[i * 4 + 2] = argb & 0xff;
      rgba[i * 4 + 3] = 0xff;
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: onWhite.width,
      height: onWhite.height,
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

  void dispose() {
    _below?.dispose();
    _above?.dispose();
    _element?.dispose();
    _below = _above = _element = null;
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter(
    this.layers,
    this.paper,
    this.edge,
    this.guide,
    this.fold,
    this.foldColor,
  );

  final List<_Layer> layers;
  final Color paper;
  final double edge;
  final Color? guide;

  /// Width of the empty middle of a label that gets folded. Only on the
  /// screen, never in print.
  final double? fold;
  final Color foldColor;

  @override
  void paint(Canvas canvas, Size size) {
    final target = Rect.fromLTRB(0, edge, size.width, size.height - edge);
    if (guide != null) {
      final paint = Paint()
        ..color = guide!.withValues(alpha: 0.5)
        ..strokeWidth = 1;
      if (edge > 1) {
        for (var x = 6.0; x < size.width - 6; x += 8) {
          for (final y in [target.top, target.bottom]) {
            canvas.drawLine(Offset(x, y), Offset(x + 4, y), paint);
          }
        }
      }
    }
    if (fold case final fold?) {
      final middle = size.width / 2;
      canvas.drawRect(
        Rect.fromLTRB(middle - fold / 2, 0, middle + fold / 2, size.height),
        Paint()..color = foldColor.withValues(alpha: 0.05),
      );
      final paint = Paint()
        ..color = foldColor.withValues(alpha: 0.7)
        ..strokeWidth = 1;
      for (var y = 2.0; y < size.height - 2; y += 6) {
        canvas.drawLine(Offset(middle, y), Offset(middle, y + 3), paint);
      }
    }
    if (layers.isEmpty) return;
    final image = layers.first.image;
    final scale = target.width / image.width;
    final paint = Paint()
      ..filterQuality = size.width > image.width
          ? FilterQuality.none
          : FilterQuality.medium;
    if (layers.length > 1) {
      // Turns the white of the layers into the colour of the paper.
      paint.colorFilter = ColorFilter.mode(paper, BlendMode.modulate);
      canvas
        ..save()
        ..clipRect(target);
    }
    for (final (:image, :offset) in layers) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        target.shift(offset * scale),
        paint,
      );
    }
    if (layers.length > 1) canvas.restore();
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      !identical(old.layers, layers) ||
      old.paper != paper ||
      old.edge != edge ||
      old.guide != guide ||
      old.fold != fold ||
      old.foldColor != foldColor;
}
