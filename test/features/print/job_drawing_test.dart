import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/render/in_sight.dart';
import 'package:labelfink/features/print/job_drawing.dart';
import 'package:labelfink/printer/printer_service.dart';

const _android = TargetPlatformVariant({TargetPlatform.android});
const _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

/// What becomes of a job when somebody leaves before it is ready.
void main() {
  var now = DateTime(2026);
  setUp(() => now = DateTime(2026));

  void become(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
  const gone = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  const returned = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];

  /// Whether the job began.
  Future<bool> draw(
    WidgetTester tester,
    Duration time, {
    required bool leftBefore,
    List<AppLifecycleState> away = gone,
    List<AppLifecycleState> back = returned,
  }) async {
    become(tester, [AppLifecycleState.resumed]);
    final drawing = JobDrawing(now: () => now);
    if (leftBefore) become(tester, away);
    // Not until the app is there, also where no picture would wait.
    final gate = Future<void>.delayed(const Duration(seconds: 1));
    Object? end;
    drawing
        .run((look) async {
          await gate;
          await inSight();
          look();
        })
        .then<Object?>(
          (_) => end = true,
          onError: (Object error) => end = error,
        )
        .ignore();
    if (!leftBefore) become(tester, away);
    now = now.add(time);
    become(tester, back);
    await tester.pump(const Duration(seconds: 2));
    if (end case PrintException(:final failure)) {
      expect(failure, PrintFailure.left);
      return false;
    }
    return end! as bool;
  }

  for (final leftBefore in [false, true]) {
    testWidgets('a minute at most, left before: $leftBefore', variant: _both, (
      tester,
    ) async {
      Future<bool> after(Duration time) =>
          draw(tester, time, leftBefore: leftBefore);
      expect(await after(const Duration(seconds: 10)), isTrue);
      expect(await after(const Duration(seconds: 59)), isTrue);
      expect(await after(const Duration(seconds: 60)), isFalse);
      expect(await after(const Duration(hours: 5)), isFalse);
    });
  }

  testWidgets('counts from the first step out', variant: _both, (tester) async {
    become(tester, [AppLifecycleState.resumed]);
    final drawing = JobDrawing(now: () => now);
    Object? end;
    drawing
        .run((look) async {
          await Future<void>.delayed(const Duration(seconds: 1));
          await inSight();
          look();
        })
        .then<Object?>((_) => null, onError: (Object error) => end = error)
        .ignore();
    for (final state in [...gone, ...returned]) {
      become(tester, [state]);
      now = now.add(const Duration(seconds: 15));
    }
    await tester.pump(const Duration(seconds: 2));
    expect(end, isA<PrintException>());
  });

  testWidgets('does not begin while the app is away', variant: _both, (
    tester,
  ) async {
    become(tester, [AppLifecycleState.resumed]);
    final drawing = JobDrawing(now: () => now);
    var begun = false;
    drawing
        .run((_) => Future<void>.delayed(const Duration(seconds: 1)))
        .then((_) => begun = true)
        .ignore();
    become(tester, gone);
    await tester.pump(const Duration(seconds: 30));
    expect((begun, drawing.isRunning), (false, true));
    become(tester, returned);
    await tester.pump();
    expect((begun, drawing.isRunning), (true, false));
  });

  testWidgets('a split screen waits for a minute', variant: _android, (
    tester,
  ) async {
    for (final leftBefore in [false, true]) {
      Future<bool> after(Duration time) => draw(
        tester,
        time,
        leftBefore: leftBefore,
        // In sight, but somebody uses the other half.
        away: [AppLifecycleState.inactive],
        back: [AppLifecycleState.resumed],
      );
      expect(await after(const Duration(seconds: 59)), isTrue);
      expect(await after(const Duration(hours: 3)), isFalse);
    }
  });

  testWidgets('ends by itself after a minute, and at once with Cancel', (
    tester,
  ) async {
    become(tester, [AppLifecycleState.resumed]);
    final drawing = JobDrawing(now: () => now);
    for (final leaves in [true, false]) {
      final cancel = Completer<void>();
      Object? end;
      var steps = 0;
      drawing
          .run((look) async {
            while (true) {
              await Future<void>.delayed(const Duration(seconds: 1));
              look();
              steps++;
            }
          }, cancel: cancel.future)
          .then<Object?>((_) => null, onError: (Object error) => end = error)
          .ignore();
      await tester.pump(const Duration(seconds: 1));
      expect((end, steps), (null, 1));
      if (leaves) {
        become(tester, gone);
        await tester.pump(const Duration(seconds: 59));
        expect((end, drawing.wasLeft), (null, false));
        await tester.pump(const Duration(seconds: 1));
      } else {
        cancel.complete();
        await tester.pump();
      }
      expect(end, leaves ? isA<PrintException>() : isA<PrintCancelled>());
      expect((drawing.wasLeft, drawing.isRunning), (leaves, false));
      if (leaves) become(tester, returned);
      final before = steps;
      await tester.pump(const Duration(seconds: 5));
      expect(steps, before);
    }
  });
}
