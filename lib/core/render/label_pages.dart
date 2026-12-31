import 'dart:math' as math;

import '../model/label_document.dart';
import '../model/label_element.dart';
import '../model/label_media.dart';
import '../model/label_series.dart';
import 'label_renderer.dart';
import 'quiet.dart';

/// One label as it comes out, with the size of its words settled.
class LabelPage {
  const LabelPage(
    this.label, {
    this.tooLarge = const [],
    this.canFit = false,
    this.smaller = false,
    this.tiny = false,
  });

  final LabelDocument label;

  /// What does not fit into its box, by place in [LabelDocument.elements].
  final List<int> tooLarge;

  /// Whether [madeToFit] helps.
  final bool canFit;

  /// Its words are smaller than those of the others, as somebody wished.
  final bool smaller;

  /// Nobody chose letters this small, and they are hard to read, see
  /// [leastLetterMm].
  final bool tiny;

  bool get fits => tooLarge.isEmpty;

  LabelPage _with(List<LabelElement> elements) => LabelPage(
    label.copyWith(elements: elements),
    tooLarge: tooLarge,
    canFit: canFit,
    smaller: smaller,
    tiny: tiny,
  );

  /// Its words on one line, to talk about it.
  String get name => label.words;
}

InkTextStyle? styleOf(LabelElement element) => switch (element) {
  TextElement(:final style) || DateElement(:final style) => style,
  _ => null,
};

LabelElement withStyle(LabelElement element, InkTextStyle style) =>
    switch (element) {
      TextElement() => element.copyWith(style: style),
      DateElement() => element.copyWith(style: style),
      _ => element,
    };

/// The smallest letters there are.
const double _smallest = 8;

/// Lower capitals than this are hard to read when a P21 prints them. The
/// screen for cables warns at the same height.
const double leastLetterMm = 1.4;

/// The font size with capitals of [leastLetterMm].
Future<double> leastSize(LabelRenderer renderer, InkTextStyle style) async =>
    (leastLetterMm * LabelMedia.dotsPerMm / await renderer.capital(style))
        .ceilToDouble();

/// Whether a text comes out in several sizes when each label is on its own:
/// it fits itself, and its words are not the same everywhere.
bool sizesDiffer(LabelDocument label, List<LabelDocument> pages) {
  for (var i = 0; i < label.elements.length; i++) {
    final words = {
      for (final page in pages)
        if (page.elements[i] case final TextElement text
            when text.style.autoFit)
          text.text,
    };
    if (words.length > 1) return true;
  }
  return false;
}

/// Whether how [label] looks depends on the other labels it gives.
bool needsOthers(LabelDocument label) {
  final series = label.series;
  return series.sameSize ||
      series.smaller.isNotEmpty ||
      series.others.isNotEmpty && !(label.seriesText?.style.autoFit ?? true);
}

/// How far the ink of several texts reaches from one base line.
class _Union {
  var _up = 0;
  var _down = 0;
  double _space = 0;

  /// Texts of several lines stand on their own.
  void add(TextFit fit) {
    if (fit.lines != 1) return;
    _up = math.max(_up, fit.up);
    _down = math.max(_down, fit.down);
    _space = fit.space;
  }

  int get height => _up + _down;
  bool get holds => height <= _space;

  /// How much smaller the letters have to be.
  double get less => holds ? 1 : _space / height;

  /// Where the letters stand when all of it is in the middle.
  double get base => ((_space - height) / 2).roundToDouble() + _up;
}

/// A newer label is worked out instead.
class OldWork implements Exception {
  const OldWork();
}

/// More labels than this wait while somebody uses the screen.
const int _few = 20;

/// All labels that [label] gives, or [pages] made from it, with their final
/// sizes. What a page looks like depends on the others only here.
///
/// Calls [look] after every step; when that throws, the work ends.
Future<List<LabelPage>> settle(
  LabelRenderer renderer,
  LabelDocument label, {
  List<LabelDocument>? pages,
  void Function()? look,
}) async {
  final series = label.series;
  final all = [
    for (final page in pages ?? label.pages)
      page.copyWith(series: LabelSeries(on: series.on)),
  ];
  final onCable = label.cable != null;
  Future<TextFit> fit(LabelElement element) async {
    final fit = (await renderer.fit(element, onCable: onCable))!;
    look?.call();
    if (all.length > _few) {
      await Quiet.wait();
      look?.call();
    }
    return fit;
  }

  if (all.length > 1) {
    await renderer.prepare([
      for (final page in all) ...page.elements.whereType<TextElement>(),
    ], onCable: onCable);
    look?.call();
  }
  final sizes = <int, double>{};
  final least = <int, double>{};
  final tooLong = <int, Set<String>>{};
  final several = series.others.isNotEmpty || series.sameSize;
  for (var i = 0; several && i < label.elements.length; i++) {
    final texts = {
      for (final page in all)
        if (page.elements[i] case final TextElement text
            when text.style.autoFit && text.text.trim().isNotEmpty)
          text.text: text,
    };
    if (texts.length < 2) continue;
    final style = texts.values.first.style;
    final low = least[i] = math.min(
      await leastSize(renderer, style),
      style.size,
    );
    if (!series.sameSize) continue;
    final own = <TextElement, double>{};
    for (final text in texts.values) {
      own[text] = (await fit(text)).size;
    }
    Future<bool> holds(TextElement text, double size) async {
      final now = await fit(text.copyWith(style: style.fixedAt(size)));
      return now.whole && !now.broken;
    }

    // One very long text must not make all the others unreadable.
    final good = <TextElement>[];
    for (final MapEntry(key: text, value: size) in own.entries) {
      if (size >= low || await holds(text, low)) good.add(text);
    }
    // Unless the box is too small for any of them.
    final floor = good.isEmpty ? _smallest : low;
    if (good.isEmpty) good.addAll(texts.values);
    var size = good.map((text) => math.max(own[text]!, floor)).reduce(math.min);
    // Fewer lines or closer ones can be higher in smaller letters.
    // And all of them stand on one line.
    Future<double> next() async {
      final union = _Union();
      for (final text in good) {
        final now = await fit(text.copyWith(style: style.fixedAt(size)));
        if (!now.whole) return size - 1;
        union.add(now);
      }
      return union.holds
          ? size
          : math.min(size - 1, (size * union.less).floorToDouble());
    }

    while (size > floor) {
      final smaller = math.max(floor, await next());
      if (smaller == size) break;
      size = smaller;
    }
    sizes[i] = size;
    tooLong[i] = {
      for (final text in texts.values)
        if (!good.contains(text)) text.text,
    };
  }

  final settled = <LabelPage>[];
  for (final page in all) {
    final elements = [...page.elements];
    final tooLarge = <int>[];
    var canFit = false;
    var smaller = false;
    var tiny = false;
    for (final (i, element) in page.elements.indexed) {
      var style = styleOf(element);
      if (style == null) continue;
      if (sizes[i] case final size?) {
        style = style.fixedAt(size);
        elements[i] = withStyle(element, style);
      }
      var now = await fit(elements[i]);
      final long =
          element is TextElement &&
          (tooLong[i]?.contains(element.text) ?? false);
      var fits =
          now.whole &&
          !long &&
          (style.autoFit || sizes[i] != null || !now.broken);
      if (!fits && !style.autoFit) {
        final less = withStyle(element, style.fitted(atMost: style.size));
        final fitted = await fit(less);
        if (element is TextElement && series.smaller.contains(element.text)) {
          elements[i] = less;
          now = fitted;
          fits = fitted.whole;
          smaller = true;
        } else {
          canFit = canFit || fitted.whole;
        }
      }
      if (!fits) {
        tooLarge.add(i);
        continue;
      }
      final chosen = !(styleOf(elements[i])!.autoFit || sizes[i] != null);
      final low = least[i] ?? (smaller ? await leastSize(renderer, style) : 0);
      tiny = tiny || !chosen && now.size < low;
    }
    settled.add(
      LabelPage(
        page.copyWith(elements: elements),
        tooLarge: tooLarge,
        canFit: canFit,
        smaller: smaller,
        tiny: tiny,
      ),
    );
  }
  return several ? _onOneLine(settled, label, fit) : settled;
}

/// The texts of [pages] that have one line stand at the same height, whether
/// they have a "g" or not. Automatic sizes stay in the middle.
Future<List<LabelPage>> _onOneLine(
  List<LabelPage> pages,
  LabelDocument label,
  Future<TextFit> Function(LabelElement element) fit,
) async {
  final bases = <int, double>{};
  for (var i = 0; i < label.elements.length; i++) {
    final texts = {
      for (final page in pages)
        if (page.label.elements[i] case final TextElement text
            when text.text.trim().isNotEmpty)
          text.text: text,
    }.values;
    // Texts made smaller than the others fit themselves.
    if (texts.length < 2 || texts.every((text) => text.style.autoFit)) continue;
    final union = _Union();
    for (final text in texts) {
      union.add(await fit(text));
    }
    bases[i] = union.base;
  }
  if (bases.isEmpty) return pages;
  return [
    for (final page in pages)
      page._with([
        for (final (i, element) in page.label.elements.indexed)
          element is TextElement ? element.copyWith(base: bases[i]) : element,
      ]),
  ];
}

/// [label] with smaller letters on those of [pages] where they do not fit; the
/// others stay as they are.
Future<LabelDocument> madeToFit(
  LabelRenderer renderer,
  LabelDocument label,
  Iterable<LabelPage> pages,
) async {
  final elements = [...label.elements];
  final smaller = {...label.series.smaller};
  for (final page in pages) {
    for (final i in page.tooLarge) {
      final element = page.label.elements[i];
      final style = styleOf(element)!;
      if (style.autoFit) continue;
      Future<TextFit> fit(InkTextStyle style) async => (await renderer.fit(
        withStyle(element, style),
        onCable: label.cable != null,
      ))!;
      final fitted = style.fitted(atMost: style.size);
      final now = await fit(fitted);
      // Only fewer words help.
      if (!now.whole) continue;
      if (element is TextElement &&
          (label.count > 1 || !_isOn(label, element))) {
        smaller.add(element.text);
        continue;
      }
      var size = now.size;
      while (size > _smallest && (await fit(style.fixedAt(size))).broken) {
        size--;
      }
      // A word longer than the box has to break, as it does by itself.
      final broken = (await fit(style.fixedAt(size))).broken;
      elements[i] = withStyle(
        elements[i],
        broken ? fitted : style.fixedAt(size),
      );
    }
  }
  return label.copyWith(
    elements: elements,
    series: label.series.copyWith(smaller: [...smaller]),
  );
}

bool _isOn(LabelDocument label, TextElement text) => label.elements
    .whereType<TextElement>()
    .any((other) => other.id == text.id && other.text == text.text);
