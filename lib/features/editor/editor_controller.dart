import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../../core/model/label_series.dart';
import '../cables/cable_design.dart';
import 'geometry.dart';

enum AlignTo { left, centerX, right, top, centerY, bottom, fill }

typedef _Step = ({LabelDocument label, String? selected});

/// The label being edited, what is selected on it, and the way back.
class EditorController extends ChangeNotifier {
  EditorController(this._label) {
    if (_label.elements.isNotEmpty) _selectedId = _label.elements.last.id;
  }

  static const _historyLimit = 100;
  static const double minWidth = 12;
  static const double minHeight = 8;

  LabelDocument _label;
  String? _selectedId;
  final List<_Step> _undo = [];
  final List<_Step> _redo = [];

  /// Where an open gesture or drag began; null when there is none.
  _Step? _before;
  bool _gesture = false;
  bool _dragging = false;
  bool _disposed = false;
  bool _wantsToType = false;

  /// Steps of the same kind in a row, such as nudges, count as one.
  String? _lastKind;

  /// Size before a turn or another paper made things smaller, so that going
  /// on or back does not shrink them again and again.
  ({ElementBox from, ElementBox to})? _turned;
  ({LabelDocument from, LabelDocument to})? _repapered;
  int _lastId = 0;

  LabelDocument get label => _label;
  String? get selectedId => _selectedId;
  bool get isDragging => _dragging;

  bool get _hasOpenChange =>
      _before != null && !identical(_before!.label, _label);
  bool get canUndo => _undo.isNotEmpty || _hasOpenChange;
  bool get canRedo => _redo.isNotEmpty && !_hasOpenChange;

  LabelElement? get selected => _find(_selectedId);

  Rect get area => printableArea(_label.media, _label.cable);

  LabelElement? _find(String? id) {
    for (final element in _label.elements) {
      if (element.id == id) return element;
    }
    return null;
  }

  Fit fit(LabelElement element) =>
      fitOf(element.box, _label.media, _label.cable);

  /// The first element that will not be printed whole.
  LabelElement? get firstOutside {
    for (final element in _label.elements) {
      if (fit(element) == Fit.outside) return element;
    }
    return null;
  }

  /// Things that must not be stretched.
  static bool keepsRatio(LabelElement element) => switch (element) {
    MotifElement() || ImageElement() => true,
    CodeElement(:final kind) =>
      kind == CodeKind.qr || kind == CodeKind.dataMatrix,
    TextElement() || DateElement() || FrameElement() => false,
  };

  /// An id not used on this label yet.
  String newId() {
    String id;
    do {
      id = 'e${++_lastId}';
    } while (_label.elements.any((element) => element.id == id));
    return id;
  }

  /// A box of this size in the middle of the label, or as much of it as fits.
  ElementBox centeredBox(double width, double height) {
    final w = math.min(width, area.width);
    final h = math.min(height, area.height);
    return ElementBox(
      (area.center.dx - w / 2).roundToDouble(),
      (area.center.dy - h / 2).roundToDouble(),
      w,
      h,
    );
  }

  void select(String? id) {
    if (_selectedId == id) return;
    // What was open belongs to the old one, whose panel is about to go.
    _commit();
    _gesture = false;
    if (!_dragging) _before = null;
    _lastKind = null;
    _wantsToType = false;
    _selectedId = id;
    if (_dragging && !_hasOpenChange) _before = (label: _label, selected: id);
    notifyListeners();
  }

  /// The keyboard should open for the selected text.
  bool get wantsToType => _wantsToType;

  /// Asks for the keyboard; the panel of the selected text answers with
  /// [typingStarts].
  void type() {
    _wantsToType = true;
    notifyListeners();
  }

  void typingStarts() => _wantsToType = false;

  /// Selects the next element, or the one before; for everyone who cannot
  /// tap on the label.
  void selectNext([int by = 1]) {
    final elements = _label.elements;
    if (elements.isEmpty) return;
    final now = elements.indexWhere((element) => element.id == _selectedId);
    final next = now < 0 ? (by > 0 ? 0 : -1) : now + by;
    select(elements[next % elements.length].id);
  }

  void add(LabelElement element) {
    _step(
      _label.copyWith(elements: [..._label.elements, element]),
      select: () => element.id,
    );
  }

  /// Replaces the element with the same id. Between [beginGesture] and
  /// [endGesture] all updates become one step to undo.
  void update(LabelElement element) => change(
    _label.copyWith(
      elements: [
        for (final other in _label.elements)
          if (other.id == element.id) element else other,
      ],
    ),
  );

  /// Replaces the label by one with the same elements, only different.
  void change(LabelDocument next) {
    if (_before == null) {
      _step(next);
    } else {
      _lastKind = null;
      _label = next;
      notifyListeners();
    }
  }

  void remove(String id) => _step(
    _label.copyWith(
      elements: [
        for (final element in _label.elements)
          if (element.id != id) element,
      ],
      // The words for more labels go on with the text that is left.
      series: id == _label.series.on
          ? LabelSeries(
              others: _label.series.others,
              sameSize: _label.series.sameSize,
              smaller: _label.series.smaller,
            )
          : null,
    ),
    select: () => _selectedId == id ? null : _selectedId,
  );

  void duplicate(String id) {
    final element = _find(id);
    if (element == null) return;
    var box = movedInto(shifted(element.box, const Offset(8, 8)), area);
    if (box == element.box) {
      box = movedInto(shifted(element.box, const Offset(-8, -8)), area);
    }
    add(element.withId(newId()).withBox(box));
  }

  /// Moves an element to the front or to the back.
  void restack(String id, {required bool front}) {
    final element = _find(id);
    if (element == null) return;
    final rest = [
      for (final other in _label.elements)
        if (other.id != id) other,
    ];
    _step(
      _label.copyWith(
        elements: front ? [...rest, element] : [element, ...rest],
      ),
    );
  }

  void align(String id, AlignTo to) {
    final element = _find(id);
    if (element == null) return;
    final box = element.box;
    final bounds = boundsOf(box);
    final safe = safeArea(_label.media, _label.cable);
    ElementBox by(double dx, double dy) =>
        onWholeDots(shifted(box, Offset(dx, dy)));
    _place(element, switch (to) {
      AlignTo.left => by(safe.left - bounds.left, 0),
      AlignTo.centerX => by(area.center.dx - bounds.center.dx, 0),
      AlignTo.right => by(safe.right - bounds.right, 0),
      AlignTo.top => by(0, area.top - bounds.top),
      AlignTo.centerY => by(0, area.center.dy - bounds.center.dy),
      AlignTo.bottom => by(0, area.bottom - bounds.bottom),
      AlignTo.fill => _filled(element),
    });
  }

  ElementBox _filled(LabelElement element) {
    final box = element.box;
    final room = safeArea(_label.media, _label.cable).deflateY(4);
    final middle = shifted(box, room.center - Offset(box.centerX, box.centerY));
    if (keepsRatio(element) || !isUpright(box)) {
      final bounds = boundsOf(box);
      final scale = math.min(
        room.width / bounds.width,
        room.height / bounds.height,
      );
      return onWholeDots(
        resized(middle, box.width * scale, box.height * scale),
      );
    }
    return box.turns % 180 == 0
        ? resized(middle, room.width, room.height)
        : resized(middle, room.height, room.width);
  }

  /// Moves by whole dots, never off the label.
  void nudge(String id, int dx, int dy) {
    final element = _find(id);
    if (element == null) return;
    final by = Offset(dx.toDouble(), dy.toDouble());
    final box = shifted(element.box, by);
    // What is already outside may come back, but not go further.
    final kept = fit(element) == Fit.outside ? box : movedInto(box, area);
    _place(element, kept, kind: 'nudge $id');
  }

  /// Makes the element wider and higher by this many dots around its middle.
  void grow(String id, double width, double height) {
    final element = _find(id);
    if (element == null) return;
    final box = element.box;
    var w = math.max(minWidth, box.width + width);
    var h = math.max(minHeight, box.height + height);
    if (keepsRatio(element)) {
      final ratio = box.width / box.height;
      if (width != 0) {
        h = w / ratio;
      } else {
        w = h * ratio;
      }
    }
    final next = resized(box, w, h);
    final bounds = boundsOf(next);
    final grows = w > box.width || h > box.height;
    if (grows &&
        (bounds.width > area.width + 0.5 ||
            bounds.height > area.height + 0.5)) {
      return;
    }
    _place(element, movedInto(onWholeDots(next), area), kind: 'grow $id');
  }

  /// Turns to the next multiple of [step] degrees; negative goes back.
  void turn(String id, double step) {
    final element = _find(id);
    if (element == null) return;
    final now = element.box.turns / step.abs();
    final next = step > 0
        ? (now + 0.001).floorToDouble() + 1
        : (now - 0.001).ceilToDouble() - 1;
    final from = _turned?.to == element.box ? _turned!.from : element.box;
    final box = turnedTo(from, next * step.abs());
    _turned = (from: from, to: box);
    _place(element, box, kind: 'turn $id');
  }

  /// The box at this angle around its middle, small enough for the label.
  ElementBox turnedTo(ElementBox from, double degrees) {
    final turned = from.copyWith(turns: (degrees % 360 + 360) % 360);
    // Something wider than the label on purpose stays as it is.
    if (fitOf(from, _label.media, _label.cable) == Fit.outside) return turned;
    return onWholeDots(fittedInto(turned, area));
  }

  /// The element's box with another size, the top left corner staying where it
  /// is. Stops growing at the end of the label.
  ElementBox stretched(LabelElement element, double width, double height) {
    final box = element.box;
    final corner =
        Offset(box.centerX, box.centerY) +
        turned(Offset(-box.width / 2, -box.height / 2), box.turns);
    ElementBox sized(double w, double h) {
      final centre = corner + turned(Offset(w / 2, h / 2), box.turns);
      return ElementBox(
        centre.dx - w / 2,
        centre.dy - h / 2,
        w,
        h,
        turns: box.turns,
      );
    }

    bool fits(double w, double h) =>
        fitOf(sized(w, h), _label.media, _label.cable) != Fit.outside;
    final free = !fits(box.width, box.height);

    /// How far to go from the old size (0) to the wanted one (1).
    double reach(bool Function(double way) fits) {
      if (free || fits(1)) return 1;
      var low = 0.0;
      var high = 1.0;
      for (var i = 0; i < 12; i++) {
        final middle = (low + high) / 2;
        fits(middle) ? low = middle : high = middle;
      }
      return low;
    }

    double w;
    double h;
    if (keepsRatio(element)) {
      final least = math.max(minWidth / box.width, minHeight / box.height);
      final wanted = math.max(
        least,
        math.max(width / box.width, height / box.height),
      );
      double scale(double way) => 1 + (wanted - 1) * way;
      final best = scale(
        reach((way) => fits(box.width * scale(way), box.height * scale(way))),
      );
      w = box.width * best;
      h = box.height * best;
    } else {
      double wide(double way) =>
          box.width + (math.max(minWidth, width) - box.width) * way;
      double high(double way) =>
          box.height + (math.max(minHeight, height) - box.height) * way;
      w = wide(reach((way) => fits(wide(way), box.height)));
      h = high(reach((way) => fits(w, high(way))));
    }
    var next = sized(w.roundToDouble(), h.roundToDouble());
    if (!free && fitOf(next, _label.media, _label.cable) == Fit.outside) {
      next = sized(w.floorToDouble(), h.floorToDouble());
    }
    return isUpright(box) ? onWholeDots(next) : next;
  }

  /// Brings an element back onto the label, smaller if it has to be.
  void bringInside(String id) {
    final element = _find(id);
    if (element == null) return;
    _place(
      element,
      onWholeDots(
        fittedInto(element.box, safeArea(_label.media, _label.cable)),
      ),
    );
  }

  void rename(String name) => _step(_label.copyWith(name: name));

  /// Changes the paper. Things keep their size and their distance from the
  /// middle; what filled the old label fills the new one, and what would no
  /// longer fit gets smaller together.
  void setMedia(LabelMedia media) {
    final back = _repapered;
    final from = back != null && identical(back.to, _label)
        ? back.from
        : _label;
    final to = from.media == media ? from : _onPaper(from, media);
    if (!_step(to)) return;
    _repapered = (from: from, to: to);
  }

  static LabelDocument _onPaper(LabelDocument label, LabelMedia media) {
    // Nothing was moved by hand yet: laid out anew it can still be opened as
    // a cable label, where thickness and kind can be changed.
    if (CableDesign.of(label)?.copyWith(media: media) case final design?) {
      final drawn = design.draw(label.id);
      return label.copyWith(media: media, elements: drawn.elements);
    }
    final oldSafe = safeArea(label.media, label.cable);
    final newSafe = safeArea(media, label.cable);
    bool fills(LabelElement element) {
      final bounds = boundsOf(element.box);
      return !keepsRatio(element) &&
          element.box.turns % 180 == 0 &&
          bounds.left <= oldSafe.left + 4 &&
          bounds.right >= oldSafe.right - 4;
    }

    Rect? rest;
    for (final element in label.elements) {
      if (fills(element)) continue;
      final bounds = boundsOf(element.box);
      rest = rest?.expandToInclude(bounds) ?? bounds;
    }
    var scale = 1.0;
    var middle = newSafe.center.dx;
    if (rest != null) {
      scale = math.min(1, newSafe.width / rest.width);
      final half = rest.width * scale / 2;
      middle = (middle + (rest.center.dx - oldSafe.center.dx) * scale).clamp(
        newSafe.left + half,
        math.max(newSafe.left + half, newSafe.right - half),
      );
    }

    LabelElement place(LabelElement element) {
      final box = element.box;
      if (fills(element)) {
        // Keeps its own distance from both ends.
        final left = newSafe.left + box.x - oldSafe.left;
        final right = newSafe.right + box.x + box.width - oldSafe.right;
        return element.withBox(
          box.copyWith(x: left, width: math.max(minWidth, right - left)),
        );
      }
      final centre = Offset(
        middle + (box.centerX - rest!.center.dx) * scale,
        newSafe.center.dy + (box.centerY - newSafe.center.dy) * scale,
      );
      final smaller = resized(
        shifted(box, centre - Offset(box.centerX, box.centerY)),
        box.width * scale,
        box.height * scale,
      );
      final moved = element.withBox(onWholeDots(smaller));
      return scale == 1 ? moved : _withSmallerType(moved, scale);
    }

    return label.copyWith(
      media: media,
      elements: [for (final element in label.elements) place(element)],
    );
  }

  /// Text that fits itself into its box needs no help.
  static LabelElement _withSmallerType(LabelElement element, double scale) {
    InkTextStyle smaller(InkTextStyle style) => style.autoFit
        ? style
        : style.copyWith(size: math.max(8, style.size * scale));
    return switch (element) {
      TextElement(:final style) => element.copyWith(style: smaller(style)),
      DateElement(:final style) => element.copyWith(style: smaller(style)),
      _ => element,
    };
  }

  /// Typing or a slider: everything until [endGesture] is one step.
  void beginGesture() {
    if (_gesture) return;
    _gesture = true;
    if (!_dragging) _before ??= (label: _label, selected: _selectedId);
  }

  void endGesture() {
    if (!_gesture) return;
    _gesture = false;
    if (_dragging) return;
    final open = _hasOpenChange;
    _commit();
    _before = null;
    if (open) notifyListeners();
  }

  /// A finger on the label. Its own step, also in the middle of typing.
  void beginDrag() {
    if (_dragging) return;
    _commit();
    _dragging = true;
    _before = (label: _label, selected: _selectedId);
  }

  void endDrag() {
    if (!_dragging) return;
    _dragging = false;
    _commit();
    _before = _gesture ? (label: _label, selected: _selectedId) : null;
    notifyListeners();
  }

  void undo() {
    _stopDrag();
    _commit();
    if (_undo.isEmpty) return;
    _redo.add((label: _label, selected: _selectedId));
    _goTo(_undo.removeLast());
  }

  void redo() {
    _stopDrag();
    _commit();
    if (_redo.isEmpty) return;
    _undo.add((label: _label, selected: _selectedId));
    _goTo(_redo.removeLast());
  }

  void _stopDrag() {
    if (!_dragging) return;
    _commit();
    _dragging = false;
    if (!_gesture) _before = null;
  }

  void _goTo(_Step step) {
    _label = step.label;
    _selectedId = step.selected;
    _lastKind = null;
    if (_before != null) _before = step;
    notifyListeners();
  }

  void _place(LabelElement element, ElementBox box, {String? kind}) => _step(
    _label.copyWith(
      elements: [
        for (final other in _label.elements)
          if (other.id == element.id) element.withBox(box) else other,
      ],
    ),
    kind: kind,
  );

  /// One change with its own step to undo. False when nothing is different.
  bool _step(LabelDocument next, {String? Function()? select, String? kind}) {
    _stopDrag();
    _commit();
    if (_same(_label, next)) return false;
    if (kind == null || kind != _lastKind) {
      _push((label: _label, selected: _selectedId));
    }
    _lastKind = kind;
    _label = next;
    if (select != null) _selectedId = select();
    if (_before != null) _before = (label: _label, selected: _selectedId);
    notifyListeners();
    return true;
  }

  /// Closes what is open into a step and starts the next one from here.
  void _commit() {
    final before = _before;
    if (before == null || identical(before.label, _label)) return;
    _before = (label: _label, selected: _selectedId);
    if (_same(before.label, _label)) return;
    _push(before);
    _lastKind = null;
  }

  static bool _same(LabelDocument a, LabelDocument b) =>
      identical(a, b) || jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  void _push(_Step step) {
    _undo.add(step);
    if (_undo.length > _historyLimit) _undo.removeAt(0);
    _redo.clear();
  }

  @override
  void notifyListeners() {
    // A picker can still be open when the editor closes.
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

extension on Rect {
  Rect deflateY(double by) => Rect.fromLTRB(left, top + by, right, bottom - by);
}
