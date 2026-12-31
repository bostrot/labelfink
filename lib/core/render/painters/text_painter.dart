import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../in_sight.dart';
import '../../model/label_element.dart';
import '../../model/label_series.dart';
import '../label_renderer.dart';
import '../mono_bitmap.dart';
import 'text_dots.dart';

class InkTextPainter implements ElementPainter<TextElement> {
  const InkTextPainter();

  /// The largest font size there is.
  static const double largestSize = InkTextStyle.largestSize;

  /// How [element] sits in its box.
  static Future<TextFit> fit(TextElement element, RenderContext context) =>
      _fitOf(
        element.text,
        element.style,
        element.box,
        context,
        rtl: isRtlText(element.text) ?? false,
      );

  @override
  Future<void> paint(
    ui.Canvas canvas,
    TextElement element,
    RenderContext context,
  ) => _paintText(
    canvas,
    element.text,
    element.style,
    element.box,
    context,
    rtl: isRtlText(element.text) ?? false,
    base: element.base,
  );
}

class InkDatePainter implements ElementPainter<DateElement> {
  const InkDatePainter();

  /// The words on the label. The date itself never breaks over two lines.
  static String format(DateElement element, DateTime today, String locale) {
    final date = DateFormat(
      element.pattern,
      locale,
    ).format(element.resolve(today));
    final whole = date.replaceAll(' ', '\u00a0');
    return element.prefix.isEmpty ? whole : '${element.prefix} $whole';
  }

  static Future<(String, bool)> _words(
    DateElement element,
    RenderContext context,
  ) async {
    await initializeDateFormatting(context.locale);
    final text = format(element, context.today, context.locale);
    // "25/12/2026" has no letter to tell the direction.
    return (text, isRtlText(text) ?? context.locale == 'ar');
  }

  /// How [element] sits in its box.
  static Future<TextFit> fit(DateElement element, RenderContext context) async {
    final (text, rtl) = await _words(element, context);
    return _fitOf(text, element.style, element.box, context, rtl: rtl);
  }

  @override
  Future<void> paint(
    ui.Canvas canvas,
    DateElement element,
    RenderContext context,
  ) async {
    final (text, rtl) = await _words(element, context);
    await _paintText(
      canvas,
      text,
      element.style,
      element.box,
      context,
      rtl: rtl,
    );
  }
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _rtlLetter = RegExp(r'[\u0590-\u08ff\ufb1d-\ufdff\ufe70-\ufefc]');

/// By the first letter; null when there is none.
bool? isRtlText(String text) {
  final first = _letter.firstMatch(text);
  return first == null ? null : _rtlLetter.hasMatch(first[0]!);
}

/// Arabic and Hindi letters hang together: space between them would tear the
/// words apart.
final _joined = RegExp(
  '[\u0600-\u08ff\ufb50-\ufdff\ufe70-\ufefc\u0900-\u097f\u200c\u200d]+',
);

/// Whether letter spacing changes anything in [text].
bool canSpaceLetters(String text) =>
    text.replaceAll(_joined, '').trim().isNotEmpty;

/// Room around the letters on a black field.
const double _invertInset = 6;

/// Where the letters may go.
ui.Size _spaceIn(ElementBox box, InkTextStyle style) {
  final inset = style.invert ? 2 * _invertInset : 0.0;
  return ui.Size(
    (box.width - inset).floorToDouble(),
    (box.height - inset).floorToDouble(),
  );
}

/// The same words in the same space give the same dots, wherever it is.
Object _keyOf(
  String text,
  InkTextStyle style,
  ui.Size space,
  RenderContext context, {
  required bool rtl,
}) => (
  text,
  // As JSON: the style has no equality of its own.
  style.toJson().toString(),
  space,
  rtl,
  context.locale,
  context.wholeWords,
  context.fonts.fallbackFamilies.join(),
);

/// Every label of a long list is asked for again with every letter typed.
final _fits = <Object, TextFit>{};

Future<TextFit> _fitOf(
  String text,
  InkTextStyle style,
  ElementBox box,
  RenderContext context, {
  required bool rtl,
}) async {
  final space = _spaceIn(box, style);
  if (text.trim().isEmpty || space.width < 1 || space.height < 1) {
    return TextFit(style.size, whole: text.trim().isEmpty);
  }
  final key = _keyOf(text, style, space, context, rtl: rtl);
  if (_fits[key] case final known?) return known;
  await context.fonts.ensureLoaded(style.fontId, text: text);
  final setter = _Setter(text, style, space, rtl, context);
  final (fit, dots) = await setter.fit();
  if (dots != null && fit.whole) _keepDots(key, dots);
  while (_fits.length >= 2000) {
    _fits.remove(_fits.keys.first);
  }
  return _fits[key] = fit;
}

/// The dots of texts that fit, the latest last. A long list is measured first
/// and drawn later: no need to set every text twice.
final _set = <Object, _Dots>{};

void _keepDots(Object key, _Dots dots) {
  _set.remove(key);
  _set[key] = dots;
  if (_set.length > 2 * LabelSeries.most) _set.remove(_set.keys.first);
}

/// Looks at all words of [elements] in a few pictures. One by one, each text
/// would need a picture of its own, and those take long on a phone.
Future<void> measureWords(
  Iterable<TextElement> elements,
  RenderContext context,
) async {
  final alike = <Object, (_Setter, Set<String>)>{};
  for (final TextElement(:text, :style) in elements) {
    if (text.trim().isEmpty) continue;
    final rtl = isRtlText(text) ?? false;
    await context.fonts.ensureLoaded(style.fontId, text: text);
    final (_, words) = alike.putIfAbsent((
      style.fontId,
      style.bold,
      style.italic,
      rtl,
    ), () => (_Setter('', style, ui.Size.zero, rtl, context), {'H'}));
    words.addAll(_Setter._words(text));
  }
  for (final (setter, words) in alike.values) {
    await setter._measure(words);
  }
}

/// How high the capitals of a font are, for font size 1.
Future<double> capitalOf(InkTextStyle style, RenderContext context) async {
  await context.fonts.ensureLoaded(style.fontId, text: 'H');
  final setter = _Setter('H', style, ui.Size.zero, false, context);
  await setter._measure({'H'});
  // In handwriting it goes below the line as well.
  final reach = setter._reach('H');
  final height = reach.up + reach.down;
  return height > 0 ? height : 0.7;
}

Future<void> _paintText(
  ui.Canvas canvas,
  String text,
  InkTextStyle style,
  ElementBox box,
  RenderContext context, {
  required bool rtl,
  double? base,
}) async {
  if (text.trim().isEmpty) return;
  await context.fonts.ensureLoaded(style.fontId, text: text);
  final size = ui.Size(box.width, box.height);
  if (style.invert) {
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Offset.zero & size,
        const ui.Radius.circular(8),
      ),
      ui.Paint()..color = inkColor,
    );
  }
  final inset = style.invert ? _invertInset : 0.0;
  final space = _spaceIn(box, style);
  if (space.width < 1 || space.height < 1) return;

  final setter = _Setter(
    text,
    style,
    space,
    rtl,
    context,
    ofList: base != null,
  );
  final color = style.invert ? paperColor : inkColor;
  if (box.turns % 90 != 0) {
    // No whole dots to aim at when it stands at a slant.
    final (block, dots) = await setter.set();
    canvas
      ..save()
      ..translate(inset, inset);
    final place = setter.place(dots, base);
    block.paint(canvas, place.dx - dots.left, place.dy - dots.top, color);
    canvas.restore();
    block.dispose();
    return;
  }

  final words = _keyOf(text, style, space, context, rtl: rtl);
  final key = (base != null, words);
  var done = _done.remove(key);
  if (done == null) {
    final _Dots dots;
    if (_set[words] case final known?) {
      dots = known;
    } else {
      final (block, fresh) = await setter.set();
      block.dispose();
      dots = fresh;
    }
    if (dots.bitmap.width == 0) return;
    done = (dots: dots, image: await dots.bitmap.toImage(ink: color));
    // Another label may have drawn the same words meanwhile.
    _done.remove(key)?.image.dispose();
  }
  _done[key] = done;
  if (_done.length > _keep) _done.remove(_done.keys.first)!.image.dispose();

  canvas.drawImage(
    done.image,
    _onWholeDots(setter.place(done.dots, base) + ui.Offset(inset, inset), box),
    ui.Paint()..filterQuality = ui.FilterQuality.none,
  );
}

/// Finished texts, the latest last. Dragging draws the same ones many times a
/// second.
final _done = <Object, ({_Dots dots, ui.Image image})>{};
const _keep = 60;

/// Moves [point] of the element by less than a dot, so that it meets a corner
/// between dots on the label.
ui.Offset _onWholeDots(ui.Offset point, ElementBox box) {
  final (cos, sin) = switch ((box.turns % 360).round()) {
    90 => (0.0, 1.0),
    180 => (-1.0, 0.0),
    270 => (0.0, -1.0),
    _ => (1.0, 0.0),
  };
  final x = point.dx - box.width / 2;
  final y = point.dy - box.height / 2;
  final onLabelX = (box.centerX + x * cos - y * sin).roundToDouble();
  final onLabelY = (box.centerY + x * sin + y * cos).roundToDouble();
  final backX = onLabelX - box.centerX;
  final backY = onLabelY - box.centerY;
  return ui.Offset(
    backX * cos + backY * sin + box.width / 2,
    backY * cos - backX * sin + box.height / 2,
  );
}

/// The ink of a text and where it starts, seen from the corner of its block.
class _Dots {
  const _Dots(this.bitmap, this.left, this.top, this.base, this.lines);

  final MonoBitmap bitmap;
  final int left;
  final int top;

  /// The base line of the first of [lines].
  final int base;
  final int lines;
}

/// How far the ink of a word reaches from the base line, for font size 1, and
/// how far it swings out over its [width] to the sides.
class _Reach {
  const _Reach(this.up, this.down, this.width, this.side);

  final double up;
  final double down;
  final double width;
  final double side;
}

/// Finds the largest size at which a text fits, judged by its ink. What a font
/// says about its own height is of little use here: the Arabic one asks for
/// twice the room its digits need.
class _Setter {
  _Setter(
    this.text,
    this.style,
    this.space,
    this.rtl,
    this.context, {
    this.ofList = false,
  });

  final String text;
  final InkTextStyle style;
  final ui.Size space;
  final bool rtl;
  final RenderContext context;

  /// On one of several labels, where a line may be a whole page.
  final bool ofList;

  static const _smallest = 8;

  /// Below this a word that is too long may break: 1.2 mm high letters are
  /// as small as anyone can read.
  static const _smallestWhole = 14;

  /// How many times larger letters are drawn before they become dots.
  static const _scale = 4;

  /// Pictures wider or taller than this are more than some phones can do.
  static const _largestPicture = 4096;

  static final _reaches = <(String, String, bool, bool), _Reach>{};

  late final String _family =
      (context.fonts[style.fontId] ?? context.fonts[InkTextStyle.defaultFontId])
          ?.family ??
      '';

  /// For a part of a word that had to be broken: as much as any word needs.
  _Reach _piece = const _Reach(0, 0, 0, 0);

  late final List<InlineSpan> _spans = _splitJoined();

  /// Letter spacing only where letters stand alone.
  List<InlineSpan> _splitJoined() {
    if (style.letterSpacing == 0) return [TextSpan(text: text)];
    final spans = <InlineSpan>[];
    text.splitMapJoin(
      _joined,
      onMatch: (match) {
        spans.add(
          TextSpan(text: match[0], style: const TextStyle(letterSpacing: 0)),
        );
        return '';
      },
      onNonMatch: (rest) {
        if (rest.isNotEmpty) spans.add(TextSpan(text: rest));
        return '';
      },
    );
    return spans;
  }

  TextStyle _look(double size, {ui.Color color = inkColor}) => TextStyle(
    fontFamily: _family,
    fontFamilyFallback: context.fonts.fallbackFamilies,
    fontSize: size,
    fontWeight: style.bold ? FontWeight.w700 : FontWeight.w400,
    fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
    color: color,
  );

  /// With the dots, unless there is far too much text.
  Future<(TextFit, _Dots?)> fit() async {
    final least = style.autoFit ? _smallest.toDouble() : style.size;
    await _measure({..._words(text), 'H'});
    if (_farTooLong(least)) {
      return (TextFit(least, whole: false, lines: 2), null);
    }
    final (block, dots) = await set();
    block.dispose();
    final fit = TextFit(
      block._size,
      whole: holds(dots),
      broken: block.broken,
      lines: dots.lines,
      up: dots.base - dots.top,
      down: dots.top + dots.bitmap.height - dots.base,
      space: space.height,
    );
    return (fit, dots);
  }

  Future<(_Block, _Dots)> set() async {
    final words = _words(text);
    await _measure({...words, 'H'});
    for (final word in words) {
      final reach = _reach(word);
      _piece = _Reach(
        math.max(_piece.up, reach.up),
        math.max(_piece.down, reach.down),
        0,
        math.max(_piece.side, reach.side),
      );
    }
    var size = style.size.clamp(1, InkTextStyle.largestSize).toDouble();
    if (style.autoFit) {
      var (best, lines) = _largest(_limit(size, words), null);
      // One more line only for clearly larger letters: a single word below
      // the others looks lost.
      while (lines > 1) {
        final (fewer, count) = _largest(best, lines - 1);
        if (count >= lines || fewer < best * 0.85) break;
        best = fewer;
        lines = count;
      }
      size = best.toDouble();
    }
    // The measuring is good to about one dot; the finished dots decide.
    while (true) {
      final block = _Block(this, size);
      final dots = await block.dots();
      final done = holds(dots) || !style.autoFit || size <= _smallest;
      if (done) return (block, dots);
      block.dispose();
      size--;
    }
  }

  bool holds(_Dots dots) =>
      dots.bitmap.width <= space.width && dots.bitmap.height <= space.height;

  /// The largest size up to [high] that fits in [maxLines], and its lines.
  /// Whole sizes only: the same text always comes out the same.
  (int, int) _largest(int high, int? maxLines) {
    var low = _smallest;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (_fits(middle.toDouble(), maxLines)) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    final block = _Block(this, low.toDouble());
    final lines = block.lineCount;
    block.dispose();
    return (low, lines);
  }

  /// Sure before the letters are set, which takes long for a whole page: even
  /// lines without any space between them would need more room.
  bool _farTooLong(double size) {
    if (style.letterSpacing < 0) return false;
    final lines = space.height / (_reach('H').up * size) + 1;
    return _length * size > lines * space.width;
  }

  late final double _length = _words(text)
      .fold(0, (length, word) => length + _reach(word).width);

  bool _fits(double size, int? maxLines) {
    if (_farTooLong(size)) return false;
    final block = _Block(this, size);
    final fits =
        block.height <= space.height &&
        (maxLines == null || block.lineCount <= maxLines);
    block.dispose();
    return fits;
  }

  /// No size above this can fit: the capitals are too tall, or a word is too
  /// long for one line. Long words get smaller before they break.
  int _limit(double size, List<String> words) {
    var limit = math.min(size, space.height / _reach('H').up);
    for (final word in words) {
      final reach = _reach(word);
      if (reach.width == 0) continue;
      final letters = canSpaceLetters(word) ? word.runes.length - 1 : 0;
      final room = space.width - letters * style.letterSpacing;
      final double least = context.wholeWords ? 1 : _smallestWhole - 1;
      limit = math.min(limit, math.max(least, room / reach.width));
    }
    return math.max(_smallest, limit.floor());
  }

  /// Lines end here. Wider than the box when a word would break otherwise.
  double lineWidth(double size) {
    if (!context.wholeWords) return space.width;
    return _words(text).fold(space.width, (widest, word) {
      final spacing = word.runes.length * math.max(0, style.letterSpacing);
      return math.max(widest, _reach(word).width * size + spacing + 1);
    });
  }

  /// Where the ink goes: along the box as chosen, and in its middle or, for a
  /// single line, with its letters on [base], but never out of the box.
  ui.Offset place(_Dots dots, double? base) {
    final free = space.width - dots.bitmap.width;
    final spare = space.height - dots.bitmap.height;
    final top = base == null || dots.lines != 1 || spare < 0
        ? spare / 2
        : (base - (dots.base - dots.top)).clamp(0.0, spare);
    final left = switch (style.align) {
      InkAlign.center => free / 2,
      InkAlign.start => rtl ? free : 0.0,
      InkAlign.end => rtl ? 0.0 : free,
    };
    return ui.Offset(left.roundToDouble(), top.roundToDouble());
  }

  _Reach _reach(String word) => _reaches[_key(word)] ?? _piece;

  (String, String, bool, bool) _key(String word) =>
      (word, _family, style.bold, style.italic);

  static final _cjk = RegExp(r'[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]');

  /// What stays together on one line: words, and each Chinese character.
  static List<String> _words(String text) => [
    for (final part in text.split(RegExp(r'\s+')))
      if (_cjk.hasMatch(part))
        for (final piece in part.split(RegExp('(?<=$_cjkSet)|(?=$_cjkSet)')))
          piece
      else if (part.isNotEmpty)
        part,
  ];
  static const _cjkSet = r'[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]';

  /// Draws every word not seen before once, in a row of its own, and looks
  /// where its ink ends.
  Future<void> _measure(Set<String> words) async {
    const size = 48;
    const row = size * 3;
    const base = size * 2;
    const margin = size;
    final fresh = [
      for (final word in words)
        if (!_reaches.containsKey(_key(word))) word,
    ];
    for (var from = 0; from < fresh.length; from += _largestPicture ~/ row) {
      final part = fresh.skip(from).take(_largestPicture ~/ row).toList();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final widths = <double>[];
      for (final (index, word) in part.indexed) {
        final painter = TextPainter(
          text: TextSpan(text: word, style: _look(size.toDouble())),
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          textScaler: TextScaler.noScaling,
          locale: ui.Locale(context.locale),
        )..layout();
        final baseline = painter.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        painter.paint(
          canvas,
          ui.Offset(margin.toDouble(), index * row + base - baseline),
        );
        widths.add(painter.width);
        painter.dispose();
      }
      final width = math.min(
        _largestPicture,
        widths.reduce(math.max).ceil() + 2 * margin,
      );
      final alpha = await _alphaOf(recorder, width, part.length * row);
      for (final (index, word) in part.indexed) {
        var top = -1;
        var bottom = -1;
        var first = width;
        var last = 0;
        for (var y = index * row; y < (index + 1) * row; y++) {
          for (var x = 0; x < width; x++) {
            if (alpha[y * width + x] < 100) continue;
            if (top < 0) top = y;
            bottom = y + 1;
            first = math.min(first, x);
            last = math.max(last, x + 1);
          }
        }
        final line = index * row + base;
        _reaches[_key(word)] = top < 0
            ? _Reach(0, 0, widths[index] / size, 0)
            : _Reach(
                (line - top) / size,
                (bottom - line) / size,
                widths[index] / size,
                math.max(
                  0,
                  math.max(margin - first, last - margin - widths[index]) /
                      size,
                ),
              );
      }
    }
    while (_reaches.length > 2000) {
      _reaches.remove(_reaches.keys.first);
    }
  }
}

/// A text set in lines at one size.
class _Block {
  _Block(this._setter, double size) : _size = size {
    final style = _setter.style;
    var pitch = math.max(1, (size * style.lineHeight).round());
    _painter = _layout(pitch);
    _measureLines();
    // Lines may come closer than asked for, but never touch.
    var needed = pitch;
    for (var i = 1; i < _lines.length; i++) {
      final both = _lines[i - 1].down + _lines[i].up;
      // The reach is measured in 48 steps, so it can be that much too short.
      needed = math.max(needed, (both + 1 + size / 48).ceil());
    }
    if (needed > pitch) {
      pitch = needed;
      _painter.dispose();
      _painter = _layout(pitch);
      _measureLines();
    }
  }

  final _Setter _setter;
  final double _size;
  late TextPainter _painter;
  List<_Reach> _lines = const [];
  List<double> _bases = const [];

  /// Whether a line ends in the middle of a word.
  bool broken = false;

  /// Letters that stay together. Not in scripts that write without spaces.
  static final _joint = RegExp(
    r'(?![\u0e00-\u0eff\u1000-\u109f\u1780-\u17ff\u2e80-\u9fff'
    r'\uac00-\ud7af\uf900-\ufaff\uff00-\uffef])[\p{L}\p{M}\p{N}]',
    unicode: true,
  );

  TextPainter _layout(int pitch) =>
      TextPainter(
        text: TextSpan(
          style: _setter
              ._look(_size)
              .copyWith(letterSpacing: _setter.style.letterSpacing),
          children: _setter._spans,
        ),
        // One distance for all lines, whatever fonts they need.
        strutStyle: StrutStyle(
          fontFamily: _setter._family,
          fontSize: _size,
          height: pitch / _size,
          forceStrutHeight: true,
        ),
        textAlign: switch (_setter.style.align) {
          InkAlign.start => TextAlign.start,
          InkAlign.center => TextAlign.center,
          InkAlign.end => TextAlign.end,
        },
        textDirection: _setter.rtl ? TextDirection.rtl : TextDirection.ltr,
        textScaler: TextScaler.noScaling,
        locale: ui.Locale(_setter.context.locale),
      )..layout(
        minWidth: _setter.lineWidth(_size),
        maxWidth: _setter.lineWidth(_size),
      );

  void _measureLines() {
    final text = _setter.text;
    final capital = _setter._reach('H').up;
    _bases = [for (final line in _painter.computeLineMetrics()) line.baseline];
    final lines = <_Reach>[];
    broken = false;
    var from = 0;
    for (var i = 0; i < _bases.length; i++) {
      final range = _painter.getLineBoundary(TextPosition(offset: from));
      final end = math.min(math.max(range.end, from), text.length);
      // "aaa" is not set larger than "Salt": at least a capital must fit.
      var up = capital;
      var down = 0.0;
      var side = 0.0;
      for (final word in _Setter._words(text.substring(from, end))) {
        final reach = _setter._reach(word);
        up = math.max(up, reach.up);
        down = math.max(down, reach.down);
        side = math.max(side, reach.side);
      }
      lines.add(_Reach(up * _size, down * _size, 0, side * _size));
      from = end;
      if (i < _bases.length - 1 && end > 0 && end < text.length) {
        broken =
            broken ||
            _joint.hasMatch(text[end - 1]) && _joint.hasMatch(text[end]);
      }
      if (from < text.length && text[from] == '\n') from++;
    }
    _lines = lines;
  }

  int get lineCount => _lines.length;

  /// From the highest to the lowest ink.
  double get height {
    var top = double.infinity;
    var bottom = 0.0;
    for (final (i, line) in _lines.indexed) {
      top = math.min(top, _bases[i] - line.up);
      bottom = math.max(bottom, _bases[i] + line.down);
    }
    return bottom - top;
  }

  void paint(ui.Canvas canvas, double x, double y, ui.Color color) {
    canvas
      ..save()
      ..translate(x, y);
    // Draws black ink in the wanted colour.
    canvas.saveLayer(
      null,
      ui.Paint()..colorFilter = ui.ColorFilter.mode(color, ui.BlendMode.srcIn),
    );
    _painter.paint(canvas, ui.Offset.zero);
    canvas
      ..restore()
      ..restore();
  }

  /// The ink in printer dots, with every base line between two dots.
  Future<_Dots> dots() async {
    const scale = _Setter._scale;
    if (_bases.isEmpty) return _Dots(MonoBitmap(0, 0), 0, 0, 0, 0);
    final shift = _bases.first.roundToDouble() - _bases.first;
    // Only the part that can hold ink: empty paper takes just as long.
    final spare = 3 + (_size / 40).ceil();
    var x0 = double.infinity;
    var y0 = double.infinity;
    var x1 = 0.0;
    var y1 = 0.0;
    for (final (i, metrics) in _painter.computeLineMetrics().indexed) {
      final line = _lines[i];
      x0 = math.min(x0, metrics.left - line.side);
      x1 = math.max(x1, metrics.left + metrics.width + line.side);
      y0 = math.min(y0, _bases[i] - line.up);
      y1 = math.max(y1, _bases[i] + line.down);
    }
    // Of far too much text only the middle, which is all a label shows of it.
    // That can move it by a dot, so labels of before stay out of this.
    final hidden = (y1 - y0 - _setter.space.height) / 2;
    final leaveOut = hidden > (_setter.ofList ? 1024 : 8192);
    final far = leaveOut ? hidden - 1024 : 0;
    final startX = x0.floor() - spare;
    final startY = (y0 + far).floor() - spare;
    final width = x1.ceil() + spare - startX;
    final height = (y1 - far).ceil() + spare - startY;
    final wide = width * scale;
    final cover = Uint8List(wide * height * scale);
    const tile = _Setter._largestPicture ~/ scale;
    for (var top = 0; top < height; top += tile) {
      for (var left = 0; left < width; left += tile) {
        final tileWidth = math.min(tile, width - left);
        final tileHeight = math.min(tile, height - top);
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)
          ..scale(scale.toDouble())
          ..translate(
            (-startX - left).toDouble(),
            (-startY - top).toDouble() + shift,
          );
        _painter.paint(canvas, ui.Offset.zero);
        final part = await _alphaOf(
          recorder,
          tileWidth * scale,
          tileHeight * scale,
        );
        for (var y = 0; y < tileHeight * scale; y++) {
          final at = (top * scale + y) * wide + left * scale;
          cover.setRange(
            at,
            at + tileWidth * scale,
            part,
            y * tileWidth * scale,
          );
        }
      }
    }
    final all = dotsFromCover(cover, wide, scale);
    final (bitmap, left, top) = all.cropToInk();
    return _Dots(
      bitmap,
      left + startX,
      top + startY,
      _bases.first.round(),
      lineCount,
    );
  }

  void dispose() => _painter.dispose();
}

/// How many pictures of letters were made. They are what takes long.
@visibleForTesting
int picturesMade = 0;

/// Ends [recorder] and returns how much of each dot is covered.
Future<Uint8List> _alphaOf(
  ui.PictureRecorder recorder,
  int width,
  int height,
) async {
  final picture = recorder.endRecording();
  await inSight();
  picturesMade++;
  final image = await picture.toImage(width, height);
  picture.dispose();
  final data = Uint8List.sublistView((await image.toByteData())!);
  image.dispose();
  final alpha = Uint8List(width * height);
  for (var i = 0; i < alpha.length; i++) {
    alpha[i] = data[i * 4 + 3];
  }
  return alpha;
}
