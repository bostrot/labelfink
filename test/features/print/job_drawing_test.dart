import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/render/in_sight.dart';
import 'package:labelfink/features/print/job_drawing.dart';
import 'package:labelfink/printer/printer_service.dart';

const _android = TargetPlatformVariant({TargetPlatform.android});
const _ios = TargetPlatformVariant({TargetPlatform.iOS});

/// How long a job waits for an app that was left.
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
    expect(drawing.isRunning, isFalse);
    if (end case PrintException(:final failure)) {
      expect(failure, PrintFailure.left);
      return false;
    }
    return end! as bool;
  }

  for (final leftBefore in [false, true]) {
    testWidgets(
      'a minute at most, left before: $leftBefore',
      variant: _android,
      (tester) async {
        Future<bool> after(Duration time) =>
            draw(tester, time, leftBefore: leftBefore);
        expect(await after(const Duration(seconds: 59)), isTrue);
        expect(await after(const Duration(seconds: 60)), isFalse);
        expect(await after(const Duration(hours: 5)), isFalse);
      },
    );
  }

  testWidgets('a split screen counts too', variant: _android, (tester) async {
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

  testWidgets('counts from the first step out', variant: _android, (
    tester,
  ) async {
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

  testWidgets('an iPhone does as before', variant: _ios, (tester) async {
    expect(
      await draw(tester, const Duration(hours: 5), leftBefore: true),
      isTrue,
    );
  });
}
