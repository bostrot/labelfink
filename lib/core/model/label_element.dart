import 'package:flutter/foundation.dart';

/// Where an element sits, in printer dots in reading direction.
///
/// [x] and [y] are the top left corner before the turn; [turns] rotates
/// around the centre in degrees, clockwise.
@immutable
class ElementBox {
  const ElementBox(this.x, this.y, this.width, this.height, {this.turns = 0});

  final double x;
  final double y;
  final double width;
  final double height;
  final double turns;

  double get centerX => x + width / 2;
  double get centerY => y + height / 2;

  ElementBox copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    double? turns,
  }) => ElementBox(
    x ?? this.x,
    y ?? this.y,
    width ?? this.width,
    height ?? this.height,
    turns: turns ?? this.turns,
  );

  Map<String, Object?> toJson() => {
    'x': x,
    'y': y,
    'w': width,
    'h': height,
    if (turns != 0) 'turns': turns,
  };

  factory ElementBox.fromJson(Map<String, Object?> json) {
    double read(String key) => (json[key] as num?)?.toDouble() ?? 0;
    return ElementBox(
      read('x'),
      read('y'),
      read('w'),
      read('h'),
      turns: read('turns'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ElementBox &&
      x == other.x &&
      y == other.y &&
      width == other.width &&
      height == other.height &&
      turns == other.turns;

  @override
  int get hashCode => Object.hash(x, y, width, height, turns);
}

enum InkAlign { start, center, end }

/// How a photo is turned into black dots.
enum DitherMode { threshold, floydSteinberg, atkinson, ordered }

enum CodeKind { qr, dataMatrix, code128, ean13 }

/// Saved by name: only add at the end, never rename.
enum FrameShape {
  rectangle,
  rounded,
  ellipse,
  line,
  doubleFrame,
  dashedFrame,
  ticket,
  stamp,
  corners,
  tag,
  dashedLine,
  dottedLine,
  doubleLine,
  wave,
  zigzag,
}

/// One thing on a label. Immutable; saved as JSON with a `type`.
@immutable
sealed class LabelElement {
  const LabelElement({required this.id, required this.box});

  final String id;
  final ElementBox box;

  String get type;

  LabelElement withBox(ElementBox box);

  LabelElement withId(String id);

  Map<String, Object?> properties();

  Map<String, Object?> toJson() => {
    'type': type,
    'id': id,
    'box': box.toJson(),
    ...properties(),
  };

  /// Null for a type this version does not know, so newer files still open.
  static LabelElement? fromJson(Map<String, Object?> json) {
    final id = json['id'] as String? ?? '';
    final box = ElementBox.fromJson(
      (json['box'] as Map?)?.cast<String, Object?>() ?? const {},
    );
    T pick<T extends Enum>(String key, List<T> values, T fallback) =>
        values.asNameMap()[json[key]] ?? fallback;
    double number(String key, double fallback) =>
        (json[key] as num?)?.toDouble() ?? fallback;

    return switch (json['type']) {
      'text' => TextElement(
        id: id,
        box: box,
        text: json['text'] as String? ?? '',
        style: InkTextStyle.fromJson(json),
      ),
      'motif' => MotifElement(
        id: id,
        box: box,
        motifId: json['motif'] as String? ?? '',
      ),
      'image' => ImageElement(
        id: id,
        box: box,
        imageId: json['image'] as String? ?? '',
        dither: pick('dither', DitherMode.values, DitherMode.floydSteinberg),
        brightness: number('brightness', 0),
        contrast: number('contrast', 0),
        invert: json['invert'] as bool? ?? false,
      ),
      'code' => CodeElement(
        id: id,
        box: box,
        kind: pick('code', CodeKind.values, CodeKind.qr),
        data: json['data'] as String? ?? '',
        showText: json['showText'] as bool? ?? false,
      ),
      'frame' => FrameElement(
        id: id,
        box: box,
        shape: pick('shape', FrameShape.values, FrameShape.rounded),
        stroke: number('stroke', 3),
        radius: number('radius', 12),
        filled: json['filled'] as bool? ?? false,
      ),
      'date' => DateElement(
        id: id,
        box: box,
        offsetDays: (json['offsetDays'] as num?)?.toInt() ?? 0,
        offsetMonths: (json['offsetMonths'] as num?)?.toInt() ?? 0,
        pattern: json['pattern'] as String? ?? 'yMd',
        prefix: json['prefix'] as String? ?? '',
        fixed: DateTime.tryParse(json['fixed'] as String? ?? ''),
        style: InkTextStyle.fromJson(json),
      ),
      _ => null,
    };
  }
}

/// Type settings shared by text and dates.
@immutable
class InkTextStyle {
  const InkTextStyle({
    this.fontId = defaultFontId,
    this.size = 40,
    this.autoFit = true,
    this.bold = false,
    this.italic = false,
    this.align = InkAlign.center,
    this.lineHeight = 1.05,
    this.letterSpacing = 0,
    this.invert = false,
    this.largest,
  });

  static const defaultFontId = 'rubik';

  final String fontId;

  /// Font size in dots; the largest one allowed when [autoFit] is on.
  final double size;

  /// Shrinks or grows the text until it fills its box.
  final bool autoFit;
  final bool bold;
  final bool italic;
  final InkAlign align;
  final double lineHeight;
  final double letterSpacing;

  /// White letters on a black field.
  final bool invert;

  /// While the size is fixed, the [size] it had when it was not: going back
  /// gives the same picture as before.
  final double? largest;

  /// Letters of exactly this size, whatever the words are.
  InkTextStyle fixedAt(double size) =>
      _sized(size, autoFit: false, largest: autoFit ? this.size : largest);

  /// As large as the box allows, but not larger than [atMost].
  InkTextStyle fitted({double? atMost}) => autoFit && atMost == null
      ? this
      : _sized(atMost ?? largest ?? largestSize, autoFit: true);

  /// Larger than any label. A text with this size is only limited by its box.
  static const double largestSize = 400;

  InkTextStyle _sized(double size, {required bool autoFit, double? largest}) =>
      InkTextStyle(
        fontId: fontId,
        size: size,
        autoFit: autoFit,
        bold: bold,
        italic: italic,
        align: align,
        lineHeight: lineHeight,
        letterSpacing: letterSpacing,
        invert: invert,
        largest: largest,
      );

  InkTextStyle copyWith({
    String? fontId,
    double? size,
    bool? autoFit,
    bool? bold,
    bool? italic,
    InkAlign? align,
    double? lineHeight,
    double? letterSpacing,
    bool? invert,
  }) => InkTextStyle(
    fontId: fontId ?? this.fontId,
    size: size ?? this.size,
    autoFit: autoFit ?? this.autoFit,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    align: align ?? this.align,
    lineHeight: lineHeight ?? this.lineHeight,
    letterSpacing: letterSpacing ?? this.letterSpacing,
    invert: invert ?? this.invert,
    largest: largest,
  );

  Map<String, Object?> toJson() => {
    'font': fontId,
    'size': size,
    'autoFit': autoFit,
    if (bold) 'bold': true,
    if (italic) 'italic': true,
    'align': align.name,
    'lineHeight': lineHeight,
    if (letterSpacing != 0) 'letterSpacing': letterSpacing,
    if (invert) 'invertText': true,
    'largest': ?largest,
  };

  factory InkTextStyle.fromJson(Map<String, Object?> json) => InkTextStyle(
    fontId: json['font'] as String? ?? defaultFontId,
    size: (json['size'] as num?)?.toDouble() ?? 40,
    autoFit: json['autoFit'] as bool? ?? true,
    bold: json['bold'] as bool? ?? false,
    italic: json['italic'] as bool? ?? false,
    align: InkAlign.values.asNameMap()[json['align']] ?? InkAlign.center,
    lineHeight: (json['lineHeight'] as num?)?.toDouble() ?? 1.05,
    letterSpacing: (json['letterSpacing'] as num?)?.toDouble() ?? 0,
    invert: json['invertText'] as bool? ?? false,
    largest: (json['largest'] as num?)?.toDouble(),
  );
}

class TextElement extends LabelElement {
  const TextElement({
    required super.id,
    required super.box,
    required this.text,
    this.style = const InkTextStyle(),
    this.base,
  });

  final String text;
  final InkTextStyle style;

  /// How far below the top the letters of a single line stand, in dots. Null:
  /// their ink is in the middle. Only on the finished labels of a list, where
  /// it is the same on all of them; saved labels do not have it.
  final double? base;

  @override
  String get type => 'text';

  TextElement copyWith({String? text, InkTextStyle? style, double? base}) =>
      TextElement(
        id: id,
        box: box,
        text: text ?? this.text,
        style: style ?? this.style,
        base: base ?? this.base,
      );

  @override
  TextElement withBox(ElementBox box) =>
      TextElement(id: id, box: box, text: text, style: style, base: base);

  @override
  TextElement withId(String id) =>
      TextElement(id: id, box: box, text: text, style: style, base: base);

  @override
  Map<String, Object?> properties() => {
    'text': text,
    ...style.toJson(),
    'base': ?base,
  };
}

class MotifElement extends LabelElement {
  const MotifElement({
    required super.id,
    required super.box,
    required this.motifId,
  });

  final String motifId;

  @override
  String get type => 'motif';

  @override
  MotifElement withBox(ElementBox box) =>
      MotifElement(id: id, box: box, motifId: motifId);

  @override
  MotifElement withId(String id) =>
      MotifElement(id: id, box: box, motifId: motifId);

  @override
  Map<String, Object?> properties() => {'motif': motifId};
}

class ImageElement extends LabelElement {
  const ImageElement({
    required super.id,
    required super.box,
    required this.imageId,
    this.dither = DitherMode.floydSteinberg,
    this.brightness = 0,
    this.contrast = 0,
    this.invert = false,
  });

  /// Key in the [LabelStore] picture folder.
  final String imageId;
  final DitherMode dither;

  /// Both from -1 to 1.
  final double brightness;
  final double contrast;
  final bool invert;

  @override
  String get type => 'image';

  ImageElement copyWith({
    DitherMode? dither,
    double? brightness,
    double? contrast,
    bool? invert,
  }) => ImageElement(
    id: id,
    box: box,
    imageId: imageId,
    dither: dither ?? this.dither,
    brightness: brightness ?? this.brightness,
    contrast: contrast ?? this.contrast,
    invert: invert ?? this.invert,
  );

  @override
  ImageElement withBox(ElementBox box) => ImageElement(
    id: id,
    box: box,
    imageId: imageId,
    dither: dither,
    brightness: brightness,
    contrast: contrast,
    invert: invert,
  );

  @override
  ImageElement withId(String id) => ImageElement(
    id: id,
    box: box,
    imageId: imageId,
    dither: dither,
    brightness: brightness,
    contrast: contrast,
    invert: invert,
  );

  @override
  Map<String, Object?> properties() => {
    'image': imageId,
    'dither': dither.name,
    'brightness': brightness,
    'contrast': contrast,
    if (invert) 'invert': true,
  };
}

class CodeElement extends LabelElement {
  const CodeElement({
    required super.id,
    required super.box,
    required this.data,
    this.kind = CodeKind.qr,
    this.showText = false,
  });

  final CodeKind kind;
  final String data;

  /// Prints the content below a barcode.
  final bool showText;

  @override
  String get type => 'code';

  CodeElement copyWith({CodeKind? kind, String? data, bool? showText}) =>
      CodeElement(
        id: id,
        box: box,
        kind: kind ?? this.kind,
        data: data ?? this.data,
        showText: showText ?? this.showText,
      );

  @override
  CodeElement withBox(ElementBox box) =>
      CodeElement(id: id, box: box, kind: kind, data: data, showText: showText);

  @override
  CodeElement withId(String id) =>
      CodeElement(id: id, box: box, kind: kind, data: data, showText: showText);

  @override
  Map<String, Object?> properties() => {
    'code': kind.name,
    'data': data,
    if (showText) 'showText': true,
  };
}

class FrameElement extends LabelElement {
  const FrameElement({
    required super.id,
    required super.box,
    this.shape = FrameShape.rounded,
    this.stroke = 3,
    this.radius = 12,
    this.filled = false,
  });

  final FrameShape shape;
  final double stroke;
  final double radius;
  final bool filled;

  @override
  String get type => 'frame';

  FrameElement copyWith({
    FrameShape? shape,
    double? stroke,
    double? radius,
    bool? filled,
  }) => FrameElement(
    id: id,
    box: box,
    shape: shape ?? this.shape,
    stroke: stroke ?? this.stroke,
    radius: radius ?? this.radius,
    filled: filled ?? this.filled,
  );

  @override
  FrameElement withBox(ElementBox box) => FrameElement(
    id: id,
    box: box,
    shape: shape,
    stroke: stroke,
    radius: radius,
    filled: filled,
  );

  @override
  FrameElement withId(String id) => FrameElement(
    id: id,
    box: box,
    shape: shape,
    stroke: stroke,
    radius: radius,
    filled: filled,
  );

  @override
  Map<String, Object?> properties() => {
    'shape': shape.name,
    'stroke': stroke,
    'radius': radius,
    if (filled) 'filled': true,
  };
}

/// A date worked out when the label is printed, such as "best before".
class DateElement extends LabelElement {
  const DateElement({
    required super.id,
    required super.box,
    this.offsetDays = 0,
    this.offsetMonths = 0,
    this.pattern = 'yMd',
    this.prefix = '',
    this.fixed,
    this.style = const InkTextStyle(),
  });

  /// Days after today; ignored when [fixed] is set.
  final int offsetDays;

  /// Months after today, added before the days; the 31st becomes the last day
  /// of a shorter month.
  final int offsetMonths;

  /// An `intl` date skeleton, so the order follows the language.
  final String pattern;
  final String prefix;
  final DateTime? fixed;
  final InkTextStyle style;

  @override
  String get type => 'date';

  DateTime resolve(DateTime today) {
    if (fixed case final fixed?) return fixed;
    final month = today.month + offsetMonths;
    final last = DateTime(today.year, month + 1, 0).day;
    final day = today.day < last ? today.day : last;
    return DateTime(today.year, month, day + offsetDays);
  }

  DateElement copyWith({
    int? offsetDays,
    int? offsetMonths,
    String? pattern,
    String? prefix,
    DateTime? Function()? fixed,
    InkTextStyle? style,
  }) => DateElement(
    id: id,
    box: box,
    offsetDays: offsetDays ?? this.offsetDays,
    offsetMonths: offsetMonths ?? this.offsetMonths,
    pattern: pattern ?? this.pattern,
    prefix: prefix ?? this.prefix,
    fixed: fixed == null ? this.fixed : fixed(),
    style: style ?? this.style,
  );

  @override
  DateElement withBox(ElementBox box) => DateElement(
    id: id,
    box: box,
    offsetDays: offsetDays,
    offsetMonths: offsetMonths,
    pattern: pattern,
    prefix: prefix,
    fixed: fixed,
    style: style,
  );

  @override
  DateElement withId(String id) => DateElement(
    id: id,
    box: box,
    offsetDays: offsetDays,
    offsetMonths: offsetMonths,
    pattern: pattern,
    prefix: prefix,
    fixed: fixed,
    style: style,
  );

  @override
  Map<String, Object?> properties() => {
    'offsetDays': offsetDays,
    if (offsetMonths != 0) 'offsetMonths': offsetMonths,
    'pattern': pattern,
    if (prefix.isNotEmpty) 'prefix': prefix,
    if (fixed != null) 'fixed': fixed!.toIso8601String(),
    ...style.toJson(),
  };
}
