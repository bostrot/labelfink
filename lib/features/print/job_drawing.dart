import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../printer/ios_device.dart';
import '../../printer/printer_service.dart';
import '../printer/printer_keeper.dart';

final jobDrawingProvider = Provider<JobDrawing>((ref) => JobDrawing());

/// The time between Print and the first label: the labels are drawn.
///
/// On Android that waits while the app is out of sight, see inSight(). A short
/// look elsewhere does no harm. But nobody expects labels to come out by
/// themselves when they open the app hours later.
class JobDrawing {
  JobDrawing({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const patience = Duration(minutes: 1);

  /// Not a stopwatch: those stand still while the phone sleeps.
  final DateTime Function() _now;
  int _running = 0;

  /// Whether a job waits for its labels.
  bool get isRunning => _running > 0;

  /// Runs [work], which calls `look` after every label. That throws a
  /// [PrintException] when the app was left for longer than [patience].
  Future<T> run<T>(Future<T> Function(VoidCallback look) work) async {
    if (!onAndroid) return work(() {});
    // The app may be gone already when this begins.
    final life = WidgetsBinding.instance.lifecycleState;
    var left = isAway(life) ? _now() : null;
    var late = false;
    void check() {
      if (left case final left?) {
        late = late || _now().difference(left) >= patience;
      }
    }

    final listener = AppLifecycleListener(
      onStateChange: (state) {
        check();
        left = isAway(state) ? left ?? _now() : null;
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
