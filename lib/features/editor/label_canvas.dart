import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../../design/colors.dart';
import '../../design/label_view.dart';
import '../../l10n/l10n.dart';
import 'editor_controller.dart';
import 'element_words.dart';
import 'geometry.dart';

enum _Mode { none, move, resize, turn, view }

/// Where the paper is on the screen.
@immutable
class _Place {
  const _Place({
    required this.origin,
    required this.paper,
    required this.scale,
    required this.edge,
  });

  final Offset origin;
  final Size paper;

  /// Screen points per printer dot.
  final double scale;

  /// The strip above the print head's reach.
  final double edge;

  Offset toScreen(Offset dots) =>
      origin + Offset(dots.dx * scale, edge + dots.dy * scale);

  Offset toDots(Offset screen) => Offset(
    (screen.dx - origin.dx) / scale,
    (screen.dy - origin.dy - edge) / scale,
  );
}

/// The label to work on. One finger moves, sizes and turns; two fingers zoom.
/// Tapping again on the same spot selects what lies below, or opens the
/// keyboard when it is a text.
class LabelCanvas extends ConsumerStatefulWidget {
  const LabelCanvas({required this.controller, super.key});

  final EditorController controller;

  @override
  ConsumerState<LabelCanvas> createState() => _LabelCanvasState();
}

class _LabelCanvasState extends ConsumerState<LabelCanvas> {
  static const double _touch = 24;
  static const double _snap = 7;
  static const double _turnStep = 15;

  /// The largest a dot can get on screen.
  static const double _dotSize = 10;

  double _zoom = 1;
  Offset _pan = Offset.zero;
  Size _size = Size.zero;

  _Mode _mode = _Mode.none;
  int _fingers = 0;
  bool _pinched = false;
  Offset _down = Offset.zero;
  Offset _start = Offset.zero;
  LabelElement? _held;
  SnapLines? _lines;
  Set<Guide> _guides = const {};
  double _startZoom = 1;
  Offset _startPan = Offset.zero;

  String? _lastSelected;
  ElementBox? _lastBox;
  LabelMedia? _lastMedia;

  EditorController get _editor => widget.controller;

  @override
  void initState() {
    super.initState();
    _remember();
    _editor.addListener(_changed);
  }

  @override
  void didUpdateWidget(LabelCanvas old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_changed);
    _editor.addListener(_changed);
  }

  @override
  void dispose() {
    _editor.removeListener(_changed);
    super.dispose();
  }

  void _remember() {
    _lastSelected = _editor.selectedId;
    _lastBox = _editor.selected?.box;
    _lastMedia = _editor.label.media;
  }

  void _changed() => setState(() {
    if (_lastMedia != _editor.label.media) {
      _zoom = 1;
      _pan = Offset.zero;
    } else if (_mode == _Mode.none &&
        (_lastSelected != _editor.selectedId ||
            _lastBox != _editor.selected?.box)) {
      _reveal();
    }
    _remember();
  });

  // ---- Where things are ----

  /// Less while the keyboard leaves only a strip for the label.
  double get _margin => math.min(Gap.xl, _size.height / 8);

  double _fitWidth(LabelMedia media) => math.max(
    40,
    math.min(
      _size.width - 2 * _margin,
      (_size.height - 2 * _margin) * media.lengthMm / media.widthMm,
    ),
  );

  double get _maxZoom {
    final media = _editor.label.media;
    return math.max(1, _dotSize * media.dotsX / _fitWidth(media));
  }

  _Place _place([double? zoom, Offset? pan]) {
    final media = _editor.label.media;
    final width = _fitWidth(media) * (zoom ?? _zoom);
    final paper = Size(width, LabelView.heightFor(media, width));
    return _Place(
      origin: _size.center(-paper.center(Offset.zero)) + (pan ?? _pan),
      paper: paper,
      scale: width / media.dotsX,
      edge:
          math.max(0, media.widthMm - LabelMedia.headMm) /
          2 *
          width /
          media.lengthMm,
    );
  }

  /// Never lets go of the paper.
  Offset _onScreen(Offset pan, double zoom) {
    final paper = _place(zoom, Offset.zero).paper;
    double limit(double way, double paper, double room) {
      final free = math.max(0.0, (paper + 2 * _margin - room) / 2);
      return way.clamp(-free, free);
    }

    return Offset(
      limit(pan.dx, paper.width, _size.width),
      limit(pan.dy, paper.height, _size.height),
    );
  }

  /// Zooms so that what is at [focus] stays there.
  void _zoomTo(double zoom, Offset focus, {Offset? from}) {
    final next = zoom.clamp(1.0, _maxZoom);
    final point = _place().toDots(from ?? focus);
    _pan += focus - _place(next, _pan).toScreen(point);
    _zoom = next;
    _pan = _onScreen(_pan, _zoom);
  }

  void _zoomBy(double factor) => setState(() {
    final box = _editor.selected?.box;
    final middle = _size.center(Offset.zero);
    if (box == null) return _zoomTo(_zoom * factor, middle);
    _zoomTo(
      _zoom * factor,
      middle,
      from: _place().toScreen(Offset(box.centerX, box.centerY)),
    );
  });

  /// Brings the selected element into view after a button moved it.
  void _reveal() {
    final box = _editor.selected?.box;
    if (box == null || _zoom <= 1 || _size.isEmpty) return;
    final place = _place();
    final bounds = boundsOf(box);
    final seen = (Offset.zero & _size).deflate(Gap.s);
    final from = place.toScreen(bounds.topLeft);
    final to = place.toScreen(bounds.bottomRight);
    if (from.dx >= seen.left &&
        from.dy >= seen.top &&
        to.dx <= seen.right &&
        to.dy <= seen.bottom) {
      return;
    }
    _pan = _onScreen(_pan + _size.center(Offset.zero) - (from + to) / 2, _zoom);
  }

  /// The two handles, a little outside the corners so that they do not cover
  /// small things.
  static ({Offset resize, Offset turn}) _handles(ElementBox box, _Place place) {
    final middle = place.toScreen(Offset(box.centerX, box.centerY));
    final x = box.width / 2 * place.scale + 8;
    final y = box.height / 2 * place.scale + 8;
    return (
      resize: middle + turned(Offset(x, y), box.turns),
      turn: middle + turned(Offset(x, -y), box.turns),
    );
  }

  _Mode _handleAt(Offset point) {
    final box = _editor.selected?.box;
    if (box == null) return _Mode.none;
    final handles = _handles(box, _place());
    final resize = (point - handles.resize).distance;
    final turn = (point - handles.turn).distance;
    if (math.min(resize, turn) > _touch) return _Mode.none;
    return resize <= turn ? _Mode.resize : _Mode.turn;
  }

  List<LabelElement> _under(Offset point) {
    final place = _place();
    return elementsAt(
      _editor.label.elements,
      place.toDots(point),
      slop: 12 / place.scale,
    );
  }

  // ---- Fingers ----

  void _tap(TapUpDetails details) {
    final point = details.localPosition;
    if (_handleAt(point) == _Mode.turn) {
      return _editor.turn(_editor.selectedId!, 90);
    }
    final under = _under(point);
    if (_hitsSelectedText(point, under)) return _editor.type();
    // Something else, or nothing: closes the keyboard.
    FocusManager.instance.primaryFocus?.unfocus();
    if (under.isEmpty) return _editor.select(null);
    final now = under.indexWhere((e) => e.id == _editor.selectedId);
    _editor.select(under[(now + 1) % under.length].id);
  }

  /// Not a finger beside the text that is on something else.
  bool _hitsSelectedText(Offset point, List<LabelElement> under) {
    final selected = _editor.selected;
    return selected is TextElement &&
        under.contains(selected) &&
        (under.length == 1 || covers(selected.box, _place().toDots(point)));
  }

  void _begin(ScaleStartDetails details) {
    _start = details.localFocalPoint;
    _startZoom = _zoom;
    _startPan = _pan;
    if (details.pointerCount > 1) _pinched = true;
    if (_pinched) {
      _mode = _Mode.view;
      return;
    }
    var mode = _handleAt(_down);
    var id = _editor.selectedId;
    if (mode == _Mode.none) {
      final under = _under(_down);
      if (under.isEmpty) {
        _mode = _Mode.view;
        return;
      }
      final place = _place();
      final point = place.toDots(_down);
      // What is selected goes first, unless it is only the frame around.
      final selected = under
          .where((e) => e.id == _editor.selectedId && covers(e.box, point))
          .firstOrNull;
      final frameOnly = selected is FrameElement && !selected.filled;
      id = (frameOnly ? under.first : selected ?? under.first).id;
      mode = _Mode.move;
    }
    _mode = mode;
    // First the drag, then the choice: the panels below wait for the end of a
    // drag, so the label does not jump away under the finger.
    _editor
      ..beginDrag()
      ..select(id);
    _held = _editor.selected;
    _lines = SnapLines(_editor.label.media, [
      for (final element in _editor.label.elements)
        if (element.id != _held!.id) element.box,
    ], _editor.label.cable);
    setState(() {});
  }

  void _drag(ScaleUpdateDetails details) {
    if (_mode == _Mode.none) return;
    if (_mode == _Mode.view) {
      setState(() {
        _zoom = _startZoom;
        _pan = _startPan;
        _zoomTo(
          _startZoom * details.scale,
          details.localFocalPoint,
          from: _start,
        );
      });
      return;
    }
    // Undo or remove can end it while the finger is still down.
    final held = _held!;
    final now = _editor.selected;
    if (!_editor.isDragging || now == null || now.id != held.id) return;
    final place = _place();
    final way = (details.localFocalPoint - _start) / place.scale;
    final reach = _snap / place.scale;
    final box = switch (_mode) {
      _Mode.move => onWholeDots(
        movedInto(_lines!.move(shifted(held.box, way), reach), _editor.area),
      ),
      _Mode.resize => _resize(held, way, reach),
      _ => _turn(held.box, place, details.localFocalPoint),
    };
    final guides = _mode == _Mode.turn ? <Guide>{} : _lines!.touching(box);
    if (guides.difference(_guides).isNotEmpty) {
      HapticFeedback.selectionClick();
    }
    _guides = guides;
    if (box != now.box) _editor.update(now.withBox(box));
  }

  ElementBox _resize(LabelElement held, Offset way, double reach) {
    final box = held.box;
    final by = turned(way, -box.turns);
    var width = box.width + by.dx;
    var height = box.height + by.dy;
    if (box.turns == 0) {
      if (EditorController.keepsRatio(held)) {
        final ratio = box.width / box.height;
        width = math.max(width, height * ratio);
        width = _lines!.edgeX(box.x + width, reach) - box.x;
        height = width / ratio;
      } else {
        width = _lines!.edgeX(box.x + width, reach) - box.x;
        height = _lines!.edgeY(box.y + height, reach) - box.y;
      }
    }
    return _editor.stretched(held, width, height);
  }

  ElementBox _turn(ElementBox box, _Place place, Offset finger) {
    final middle = place.toScreen(Offset(box.centerX, box.centerY));
    final by =
        ((finger - middle).direction - (_start - middle).direction) *
        180 /
        math.pi;
    final degrees = ((box.turns + by) / _turnStep).round() * _turnStep;
    return _editor.turnedTo(box, degrees);
  }

  void _end([ScaleEndDetails? _]) {
    final dragged = _mode != _Mode.view && _mode != _Mode.none;
    _mode = _Mode.none;
    _held = null;
    _lines = null;
    _guides = const {};
    if (dragged) _editor.endDrag();
    if (mounted) setState(() {});
  }

  void _pointerDown(PointerDownEvent event) {
    if (_fingers++ > 0) return;
    _down = event.localPosition;
    _pinched = false;
  }

  void _pointerUp(PointerEvent _) => _fingers = math.max(0, _fingers - 1);

  // ---- What it looks like ----

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final shrinks = constraints.maxHeight < _size.height;
      _size = constraints.biggest;
      _zoom = _zoom.clamp(1.0, _maxZoom);
      _pan = _onScreen(_pan, _zoom);
      // The keyboard opens: what is typed must stay in sight.
      if (shrinks) _reveal();
      final place = _place();
      final label = _editor.label;
      final selected = _editor.selected;
      final media = MediaQuery.of(context);
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaQuery(
              // Starts to move after a shorter way than a list would.
              data: media.copyWith(
                gestureSettings: const DeviceGestureSettings(touchSlop: 5),
              ),
              child: Listener(
                onPointerDown: _pointerDown,
                onPointerUp: _pointerUp,
                onPointerCancel: _pointerUp,
                child: Builder(
                  builder: (context) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: _tap,
                    onScaleStart: _begin,
                    onScaleUpdate: _drag,
                    onScaleEnd: _end,
                    child: Stack(
                      children: [
                        Positioned(
                          left: place.origin.dx,
                          top: place.origin.dy,
                          width: place.paper.width,
                          height: place.paper.height,
                          child: ExcludeSemantics(
                            child: RepaintBoundary(
                              child: LabelView(
                                label: label,
                                showUnprintable: true,
                                inHand: _editor.isDragging
                                    ? selected?.id
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _Marks(
                              place: place,
                              selected: selected?.box,
                              outside: [
                                for (final element in label.elements)
                                  if (_editor.fit(element) == Fit.outside)
                                    element.box,
                              ],
                              guides: _guides,
                              area: _editor.area,
                            ),
                          ),
                        ),
                        for (final element in label.elements)
                          _spoken(context, element, place),
                        if (selected != null) ..._knobs(selected.box, place),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_size.height >= 180)
              PositionedDirectional(
                end: Gap.s,
                bottom: 0,
                child: _zoomButtons(context),
              ),
          ],
        ),
      );
    },
  );

  Iterable<Widget> _knobs(ElementBox box, _Place place) {
    final handles = _handles(box, place);
    return [
      for (final (at, icon, turns) in [
        (handles.resize, Icons.open_in_full_rounded, box.turns + 90),
        (handles.turn, Icons.rotate_right_rounded, 0.0),
      ])
        Positioned(
          left: at.dx - _Knob.size / 2,
          top: at.dy - _Knob.size / 2,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Transform.rotate(
                angle: turns * math.pi / 180,
                child: _Knob(icon),
              ),
            ),
          ),
        ),
    ];
  }

  /// One node for screen readers, with everything a finger could do.
  Widget _spoken(BuildContext context, LabelElement element, _Place place) {
    final l10n = context.l10n;
    final bounds = boundsOf(element.box);
    final middle = place.toScreen(bounds.center);
    final id = element.id;
    CustomSemanticsAction named(String name) =>
        CustomSemanticsAction(label: name);
    return Positioned.fromRect(
      rect: Rect.fromCenter(
        center: middle,
        width: math.max(48, bounds.width * place.scale),
        height: math.max(48, bounds.height * place.scale),
      ),
      child: Semantics(
        key: ValueKey('element-$id'),
        container: true,
        button: true,
        selected: id == _editor.selectedId,
        label: elementName(l10n, ref.read(motifCatalogProvider), element),
        value: elementPlace(l10n, element.box),
        onTap: () => id == _editor.selectedId && element is TextElement
            ? _editor.type()
            : _editor.select(id),
        customSemanticsActions: {
          named(l10n.editorNudgeLeft): () => _editor.nudge(id, -1, 0),
          named(l10n.editorNudgeRight): () => _editor.nudge(id, 1, 0),
          named(l10n.editorNudgeUp): () => _editor.nudge(id, 0, -1),
          named(l10n.editorNudgeDown): () => _editor.nudge(id, 0, 1),
          named(l10n.editorLarger): () => _editor.grow(id, 4, 4),
          named(l10n.editorSmaller): () => _editor.grow(id, -4, -4),
          named(l10n.editorTurnRight(90)): () => _editor.turn(id, 90),
          named(l10n.editorDelete): () => _editor.remove(id),
        },
        child: const SizedBox.expand(),
      ),
    );
  }

  Widget _zoomButtons(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_zoom > 1.01)
          IconButton(
            tooltip: l10n.editorZoomFit,
            onPressed: () => setState(() {
              _zoom = 1;
              _pan = Offset.zero;
            }),
            icon: const Icon(Icons.zoom_out_map_rounded),
          ),
        IconButton(
          tooltip: l10n.editorZoomOut,
          onPressed: _zoom > 1.01 ? () => _zoomBy(1 / 1.5) : null,
          icon: const Icon(Icons.zoom_out_rounded),
        ),
        IconButton(
          tooltip: l10n.editorZoomIn,
          onPressed: _zoom < _maxZoom - 0.01 ? () => _zoomBy(1.5) : null,
          icon: const Icon(Icons.zoom_in_rounded),
        ),
      ],
    );
  }
}

/// A handle. Its colours stay the same in the dark theme, since it lies on
/// white paper there as well.
class _Knob extends StatelessWidget {
  const _Knob(this.icon);

  static const double size = 28;

  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: FinkColors.light.teal,
      shape: BoxShape.circle,
      border: Border.all(color: FinkColors.light.paper, width: 2),
    ),
    child: SizedBox.square(
      dimension: size,
      child: Icon(icon, size: 16, color: FinkColors.light.paper),
    ),
  );
}

/// Outlines and guide lines on top of the label.
class _Marks extends CustomPainter {
  _Marks({
    required this.place,
    required this.selected,
    required this.outside,
    required this.guides,
    required this.area,
  });

  final _Place place;
  final ElementBox? selected;
  final List<ElementBox> outside;
  final Set<Guide> guides;
  final Rect area;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = FinkColors.light;
    for (final guide in guides) {
      final paint = Paint()
        ..color = colors.teal
        ..strokeWidth = 1;
      final from = place.toScreen(area.topLeft) - const Offset(12, 12);
      final to = place.toScreen(area.bottomRight) + const Offset(12, 12);
      final at = place.toScreen(Offset(guide.at, guide.at));
      guide.isVertical
          ? canvas.drawLine(Offset(at.dx, from.dy), Offset(at.dx, to.dy), paint)
          : canvas.drawLine(
              Offset(from.dx, at.dy),
              Offset(to.dx, at.dy),
              paint,
            );
    }
    for (final box in outside) {
      _outline(canvas, box, colors.face);
    }
    final selected = this.selected;
    if (selected != null && !outside.contains(selected)) {
      _outline(canvas, selected, colors.teal);
    }
  }

  void _outline(Canvas canvas, ElementBox box, Color color) {
    final middle = place.toScreen(Offset(box.centerX, box.centerY));
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: box.width * place.scale,
      height: box.height * place.scale,
    ).inflate(1);
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(box.turns * math.pi / 180)
      ..drawRect(
        rect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Marks old) =>
      old.place.origin != place.origin ||
      old.place.scale != place.scale ||
      old.selected != selected ||
      !listEquals(old.outside, outside) ||
      !setEquals(old.guides, guides);
}
