import 'package:flutter_test/flutter_test.dart';

/// The keyboard of a phone: it slides in and out as the app asks for it and
/// takes its room away from the screen, as the real one does.
class SlidingKeyboard {
  SlidingKeyboard(this._tester, {this.height = 300});

  final WidgetTester _tester;
  final double height;
  double _now = 0;

  bool get isOpen => _now == height;
  bool get isClosed => _now == 0;

  /// Long enough to open, and to close again when something is wrong.
  Future<void> settle() async {
    for (var i = 0; i < 40; i++) {
      final wanted = _tester.testTextInput.isVisible ? height : 0.0;
      final next = wanted > _now
          ? (_now + height / 5).clamp(0.0, wanted)
          : (_now - height / 5).clamp(wanted, height);
      if (next != _now) {
        _now = next;
        final view = _tester.view;
        view.viewInsets = FakeViewPadding(bottom: _now * view.devicePixelRatio);
      }
      await _tester.pump(const Duration(milliseconds: 16));
    }
  }
}
