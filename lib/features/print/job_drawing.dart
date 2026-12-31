import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../printer/printer_service.dart';

final jobDrawingProvider = Provider<JobDrawing>((ref) => JobDrawing());

/// Print was tapped, then somebody thought better of it. Nothing came out.
class PrintCancelled implements Exception {
  const PrintCancelled();
}

/// The time between Print and the first label: the sizes are worked out and
/// the labels are drawn, which takes a while for a long list.
///
/// The job begins only while the app is in front: not out of sight, and not in
/// a split screen while somebody uses the other half. A short look elsewhere
/// does no harm. But nobody expects labels to come out by themselves when they
/// open the app hours later.
class JobDrawing {
  JobDrawing({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const patience = Duration(minutes: 1);

  /// Not a stopwatch: those stand still while the phone sleeps.
  final DateTime Function() _now;
  int _running = 0;

  /// Whether a job waits for its labels.
  bool get isRunning => _running > 0;

  /// Whether one came to nothing while the app was away, until it is back.
  bool get wasLeft => _wasLeft;
  bool _wasLeft = false;

  /// How many jobs are under way, from the tap on Print to the last label. The
  /// screen stays on for them: going dark counts as leaving the app.
  ValueListenable<int> get awake => _awake;
  final _awake = ValueNotifier(0);

  Future<T> keepAwake<T>(Future<T> Function() job) async {
    _awake.value++;
    try {
      return await job();
    } finally {
      _awake.value--;
    }
  }

  static bool _inFront(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  /// Runs [work], which calls `look` after every label. Ends at once with
  /// [PrintCancelled] after [cancel], and with a [PrintException] when the app
  /// was left for [patience]; `look` then throws the same, so that the work
  /// ends too.
  Future<T> run<T>(
    Future<T> Function(VoidCallback look) work, {
    Future<void>? cancel,
  }) async {
    final end = Completer<T>();
    var life = WidgetsBinding.instance.lifecycleState;
    Exception? stopped;
    DateTime? left;
    Timer? late;
    Completer<void>? back;
    void stop(Exception reason) {
      if (end.isCompleted) return;
      stopped = reason;
      end.completeError(reason);
    }

    void tooLate() {
      _wasLeft = switch (life) {
        AppLifecycleState.hidden ||
        AppLifecycleState.paused ||
        AppLifecycleState.detached => !end.isCompleted,
        _ => false,
      };
      stop(const PrintException(PrintFailure.left));
    }

    // The app may go on working before it hears that it is back.
    void check() {
      if (left case final left? when _now().difference(left) >= patience) {
        tooLate();
      }
    }

    void moved(AppLifecycleState? state) {
      life = state;
      check();
      if (_inFront(state)) {
        left = null;
        late?.cancel();
        late = null;
        back?.complete();
        back = null;
      } else {
        left ??= _now();
        late ??= Timer(patience, tooLate);
      }
    }

    Future<void> finish() async {
      final result = await work(() {
        check();
        if (stopped case final reason?) throw reason;
      });
      while (!_inFront(life) && !end.isCompleted) {
        await (back ??= Completer()).future;
      }
      check();
      if (!end.isCompleted) end.complete(result);
    }

    _wasLeft = false;
    _running++;
    final listener = AppLifecycleListener(onStateChange: moved);
    cancel?.then((_) => stop(const PrintCancelled())).ignore();
    // The app may be gone already when this begins.
    moved(life);
    unawaited(
      finish().onError<Object>((error, trace) {
        if (!end.isCompleted) end.completeError(error, trace);
      }),
    );
    try {
      return await end.future;
    } finally {
      _running--;
      late?.cancel();
      listener.dispose();
    }
  }

  /// The app is back, and says itself what happened.
  void back() => _wasLeft = false;
}
