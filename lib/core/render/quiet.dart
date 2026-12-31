import 'package:flutter/gestures.dart';

/// Long work waits here while somebody scrolls or types, so that a slow phone
/// follows the finger.
abstract final class Quiet {
  static const _pause = Duration(milliseconds: 400);

  static DateTime? _last;
  static bool _listens = false;

  /// Somebody uses the app. Touches are noticed without this.
  static void touched() => _last = DateTime.now();

  /// Over once nobody touched anything for a moment.
  static Future<void> wait() async {
    if (!_listens) {
      _listens = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute((_) => touched());
    }
    while (_last != null) {
      final left = _pause - DateTime.now().difference(_last!);
      // The clock of the phone may have been set back.
      if (left <= Duration.zero || left > _pause) {
        _last = null;
      } else {
        await Future<void>.delayed(left);
      }
    }
  }
}
