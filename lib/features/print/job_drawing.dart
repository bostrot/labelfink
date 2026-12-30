import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../printer/ios_device.dart';
import '../../printer/printer_service.dart';

final jobDrawingProvider = Provider<JobDrawing>((ref) => JobDrawing());

/// The time between Print and the first label: the labels are drawn.
///
/// On Android that waits while the app is not in front, see inSight(): out of
/// sight, or in a split screen while somebody uses the other half. A short look
/// elsewhere does no harm. But nobody expects labels to come out by
/// themselves when they open the app hours later.
class JobDrawing {
  JobDrawing({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const patience = Duration(minutes: 1);

  /// Not a stopwatch: those stand still while the phone sleeps.
  final DateTime Function() _now;
  int _running = 0;

  /// The same as inSight() waits for.
  static bool _inFront(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  /// Whether a job waits for its labels.
  bool get isRunning => _running > 0;

  /// Runs [work], which calls `look` after every label. That throws a
  /// [PrintException] when the app was left for longer than [patience].
  Future<T> run<T>(Future<T> Function(VoidCallback look) work) async {
    if (!onAndroid) return work(() {});
    // The app may be gone already when this begins.
    final life = WidgetsBinding.instance.lifecycleState;
    var left = _inFront(life) ? null : _now();
    var late = false;
    void check() {
      if (left case final left?) {
        late = late || _now().difference(left) >= patience;
      }
    }

    final listener = AppLifecycleListener(
      onStateChange: (state) {
        check();
        left = _inFront(state) ? null : left ?? _now();
      },
    );
    _running++;
    try {
      return await work(() {
        check();
        if (!late) return;
        throw const PrintException(PrintFailure.left);
      });
    } finally {
      _running--;
      listener.dispose();
    }
  }
}
