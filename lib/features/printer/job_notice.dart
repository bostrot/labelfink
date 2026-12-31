import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../l10n/l10n.dart';
import '../../printer/ios_device.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../print/job_drawing.dart';
import '../print/print_action.dart';
import 'printer_keeper.dart';

/// Lets a job with several labels go on when somebody leaves the app, with a
/// notification. Only Android can do that; the other end is
/// PrintJobService.kt. Shows only its [child].
class JobNotice extends ConsumerStatefulWidget {
  const JobNotice({required this.onOpen, required this.child, super.key});

  static const channel = MethodChannel('labelfink/job');

  /// Somebody tapped the notification.
  final VoidCallback onOpen;
  final Widget child;

  @override
  ConsumerState<JobNotice> createState() => _JobNoticeState();
}

class _JobNoticeState extends ConsumerState<JobNotice> {
  AppLifecycleListener? _life;
  late final PrinterService _service = ref.read(printerServiceProvider);
  late AppL10n _l10n;
  late bool _away;

  /// The job the notification is about, until the last look at the roll.
  PrintJob? _job;

  /// What the notification shows; the printer changes more often than that.
  Object? _shown;

  /// Text and button of it.
  Object? _words;

  /// Android builds the button anew each time, and a tap at that moment is
  /// lost. So a new number alone waits for this.
  static const _calm = Duration(seconds: 15);
  Timer? _quiet;

  /// Runs while the app is away and may have to say that a job waits.
  Timer? _waiting;
  bool _saidWaits = false;

  @override
  void initState() {
    super.initState();
    if (!onAndroid) return;
    _away = isAway(WidgetsBinding.instance.lifecycleState);
    _life = AppLifecycleListener(onStateChange: _moved);
    // How a job ended before the app was closed: the app says it itself.
    if (!_away) unawaited(_tell('clear'));
    // Not through a provider: those wait for the next picture on the screen,
    // and there is none while the app is out of sight.
    _service.state.addListener(_look);
    JobNotice.channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      switch (call.method) {
        case 'stop':
          _service.stopPrinting();
        case 'open':
          widget.onOpen();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _l10n = context.l10n;
  }

  @override
  void dispose() {
    if (_life case final life?) {
      life.dispose();
      _quiet?.cancel();
      _waiting?.cancel();
      _service.state.removeListener(_look);
      JobNotice.channel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  void _moved(AppLifecycleState state) {
    final away = isAway(state);
    if (away == _away) return;
    _away = away;
    _waiting?.cancel();
    _saidWaits = false;
    if (away) {
      // Not at once: the last label may just be done.
      _waiting = Timer.periodic(const Duration(seconds: 1), (_) => _wait());
    } else {
      // The app itself says how it ended.
      ref.read(jobDrawingProvider).back();
      unawaited(_tell('clear'));
    }
  }

  /// Somebody tapped Print and left before the labels were ready: they come
  /// when the app is open again, but not for long, see [JobDrawing].
  void _wait() {
    // The one before is not over yet.
    if (_job != null) return;
    final drawing = ref.read(jobDrawingProvider);
    final waits = drawing.isRunning;
    if (!waits) _waiting?.cancel();
    if (!waits && !drawing.wasLeft ||
        waits && _saidWaits ||
        isPractice(_service.state.value.printer)) {
      return;
    }
    _saidWaits = waits;
    unawaited(
      _tell('end', {
        'channel': _l10n.noticeChannel,
        'title': waits ? _l10n.noticeWaits : _l10n.noticeLeft,
        'text': waits ? _l10n.noticeWaitsHint : _l10n.noticeLeftHint,
      }),
    );
  }

  void _look() {
    final state = _service.state.value;
    final job = state.job;
    if (job != null && !identical(job, _job)) {
      if (isPractice(state.printer)) return;
      // The last look after the one before is not over yet.
      if (_job case final before?) _end(before, state);
      _job = job;
      _shown = null;
      _quiet?.cancel();
      _show(state);
      if (_isLong(job)) unawaited(_ask());
      return;
    }
    final mine = _job;
    if (mine == null) return;
    if (state.printing || state.settling) return _show(state);
    _job = null;
    _quiet?.cancel();
    _end(mine, state);
  }

  /// A single label is out before Android minds.
  static bool _isLong(PrintJob job) => job.copies - job.start > 1;

  void _show(PrinterState state) {
    final job = _job!;
    if (!_isLong(job)) return;
    // Without one the job is over, and only the last look is to come.
    final progress =
        state.progress ??
        PrintProgress(state.outcome?.done ?? job.copies, job.copies);
    final canStop =
        state.printing &&
        !progress.stopping &&
        progress.current < progress.total;
    final now = (progress.done, progress.stopping, canStop);
    if (now == _shown) return;
    final words = (progress.stopping, canStop);
    if (words == _words && (_quiet?.isActive ?? false)) return;
    _shown = now;
    _words = words;
    _quiet?.cancel();
    _quiet = Timer(_calm, _look);
    unawaited(
      _tell('show', {
        'channel': _l10n.noticeChannel,
        'title': _l10n.printProgress(progress.current, progress.total),
        'text': progress.stopping ? _l10n.printStopping : null,
        'done': progress.done,
        'total': progress.total,
        'stop': canStop ? _l10n.noticeStop : null,
      }),
    );
  }

  /// Says how it ended when nobody is looking. Not which label it was: a
  /// locked screen shows this too.
  void _end(PrintJob job, PrinterState state) {
    // Not of a job that ended before this one.
    final outcome = identical(state.outcome?.job, job) ? state.outcome : null;
    final long = _isLong(job);
    final tells = _away && outcome != null && (long || outcome.problem != null);
    if (!long && !tells) return;
    final (title, text) = tells
        ? outcomeWords(_l10n, outcome, state.media)
        : (null, null);
    unawaited(
      _tell('end', {
        'channel': _l10n.noticeChannel,
        'title': title,
        'text':
            text ??
            (tells && long
                ? _l10n.printPartly(outcome.done, outcome.total)
                : null),
      }),
    );
  }

  /// At the first job that needs it, and again as long as nobody answered: the
  /// question may be closed without. The job does not wait for it.
  Future<void> _ask() async {
    if (_away || ref.read(settingsProvider).noticeAsked) return;
    final answered = await _tell<bool>('ask') ?? false;
    if (!answered || !mounted) return;
    await ref
        .read(settingsProvider.notifier)
        .change((settings) => settings.copyWith(noticeAsked: true));
  }

  /// Printing never depends on it.
  Future<T?> _tell<T>(String what, [Map<String, Object?>? words]) async {
    try {
      return await JobNotice.channel.invokeMethod<T>(what, words);
    } on Object catch (error) {
      debugPrint('Notification: $error');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
