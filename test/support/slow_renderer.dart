import 'dart:async';

import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/render/label_renderer.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';

/// Measures no text until [go]: a slow phone with a long list.
class SlowRenderer implements LabelRenderer {
  LabelRenderer? _real;
  Completer<void> _gate = Completer();

  /// How many texts were asked for.
  int asked = 0;

  /// What was drawn.
  final List<MonoBitmap> drawn = [];

  /// For `Harness.pump(renderer: ...)`.
  LabelRenderer over(LabelRenderer real) {
    _real = real;
    return this;
  }

  void go() => _gate.complete();

  void stop() => _gate = Completer();

  @override
  Future<TextFit?> fit(LabelElement element, {bool onCable = false}) async {
    asked++;
    await _gate.future;
    return _real!.fit(element, onCable: onCable);
  }

  @override
  Future<void> prepare(Iterable<TextElement> texts, {bool onCable = false}) =>
      _real!.prepare(texts, onCable: onCable);

  @override
  Future<double> capital(InkTextStyle style) => _real!.capital(style);

  @override
  Future<MonoBitmap> render(LabelDocument label, {DateTime? today}) async {
    final dots = await _real!.render(label, today: today);
    drawn.add(dots);
    return dots;
  }
}
