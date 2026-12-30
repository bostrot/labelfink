import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../core/model/label_media.dart';
import 'p21_protocol.dart';
import 'practice_printer.dart';
import 'printer_service.dart';
import 'printer_transport.dart';

/// Speaks the P21 protocol over any [PrinterTransport]. Real and fake
/// printers share all of this code.
class P21PrinterService implements PrinterService {
  P21PrinterService(
    this._transport, {
    this.openTimeout = const Duration(seconds: 30),
    this.replyTimeout = const Duration(seconds: 3),
    this.pollInterval = const Duration(milliseconds: 300),
    this.settleTime = const Duration(seconds: 2),
    this.emptyReport = const Duration(seconds: 4),
    this.lookLimit = const Duration(seconds: 8),
    this.labelPatience = const Duration(seconds: 20),
    this.idleRefresh = const Duration(seconds: 30),
    this.troubleRefresh = const Duration(seconds: 2),
    this.retryDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 10),
      Duration(seconds: 20),
      Duration(seconds: 30),
    ],
    this.retryLimit = 20,
    this.store,
  }) : _state = ValueNotifier(PrinterState(rests: store?.rests ?? const []));

  final PrinterTransport _transport;
  final Duration openTimeout;
  final Duration replyTimeout;
  final Duration pollInterval;

  /// An empty roll shows only a moment after the job, so look once more. A
  /// printer that was never seen busy may also just not have started.
  final Duration settleTime;

  /// How long after a label the printer may take to notice that the roll ran
  /// out before it. Seen up to 3 seconds; more would put labels in doubt that
  /// came out for sure.
  final Duration emptyReport;

  /// Without a look at the printer until this long after a job, its last
  /// labels are in question: later on, a new roll may be in.
  final Duration lookLimit;

  /// How long sending or printing a label of 75 mm may take before the app
  /// gives up on it; longer ones get more. 40 mm take 1.4 s and 4 s.
  final Duration labelPatience;
  final Duration idleRefresh;

  /// Shorter, so a closed lid is noticed soon.
  final Duration troubleRefresh;

  /// Pauses between attempts to reach the known printer; the last one
  /// repeats until [retryLimit] attempts are used up.
  final List<Duration> retryDelays;
  final int retryLimit;

  /// For rests that outlive the app; without one they do not.
  final RestStore? store;

  final ValueNotifier<PrinterState> _state;
  PrinterLink? _link;
  // ignore: cancel_subscriptions, _drop does.
  StreamSubscription<Uint8List>? _incoming;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  Completer<void>? _arrived;
  Future<void> _queue = Future.value();
  Timer? _timer;
  Timer? _retry;

  /// Labels that seemed to come out, until the printer is still ready
  /// [emptyReport] later.
  final List<_Fresh> _fresh = [];

  /// The job that ended last, while some of its labels are in [_fresh].
  PrintOutcome? _ended;
  Timer? _lookLimit;

  FoundPrinter? _known;
  int _attempts = 0;
  int _silences = 0;
  int _scans = 0;
  bool _resting = false;
  bool _stop = false;
  bool _disposed = false;

  /// Counts connections, so a late answer to an old attempt is not taken for
  /// the new one.
  int _round = 0;

  /// The round of a quiet attempt that is still under way.
  int? _quietRound;

  @override
  ValueListenable<PrinterState> get state => _state;

  void _change(PrinterState Function(PrinterState) update) {
    if (!_disposed) _state.value = update(_state.value);
  }

  @override
  Future<TransportReadiness> readiness({bool ask = false}) =>
      _transport.readiness(ask: ask);

  @override
  Stream<List<FoundPrinter>> scan() async* {
    // Searching and connecting at once confuses many phones.
    _scans++;
    try {
      yield* _transport.scan(timeout: const Duration(seconds: 12));
    } finally {
      _scans--;
    }
  }

  // Connection

  @override
  Future<void> connect(FoundPrinter printer) => _connect(printer);

  Future<void> _connect(FoundPrinter printer, {bool quiet = false}) async {
    final round = ++_round;
    _retry?.cancel();
    if (quiet) {
      _quietRound = round;
    } else {
      _attempts = 0;
    }
    bool current() => round == _round && !_disposed;
    void check() {
      if (!current()) throw const TransportException('another attempt began');
    }

    await _drop();
    check();
    // Quiet attempts show nothing until they work.
    _change(
      (state) => quiet
          ? state
          : state.printer == printer
          ? state.copyWith(connection: PrinterConnection.connecting)
          : PrinterState(
              connection: PrinterConnection.connecting,
              printer: printer,
              last: state.last,
              outcome: state.outcome,
              rests: state.rests,
              settling: state.settling,
            ),
    );
    try {
      final link = await _open(printer.id);
      if (!current()) await _closeQuietly(link);
      check();
      _link = link;
      _silences = 0;
      _incoming = link.incoming.listen((bytes) {
        _buffer.add(bytes);
        _wake();
      }, onError: (_) {});
      unawaited(
        link.closed.then((_) => _lost(link), onError: (_) => _lost(link)),
      );
      await _locked((_) => _readEverything());
      check();
      _known = printer;
      _attempts = 0;
      _quietRound = null;
      _change(
        (state) => state.copyWith(
          connection: PrinterConnection.connected,
          seeking: false,
        ),
      );
      _schedule();
    } on Object {
      if (current()) {
        await _drop();
        if (current()) {
          _quietRound = null;
          _change(
            (state) => state.copyWith(connection: PrinterConnection.lost),
          );
          _seek();
        }
      }
      rethrow;
    }
  }

  Future<PrinterLink> _open(String id) {
    final opening = _transport.open(id);
    return opening.timeout(
      openTimeout,
      onTimeout: () {
        // Should it work out after all, nobody is waiting any more.
        opening.then(_closeQuietly, onError: (_) {}).ignore();
        throw const TransportException('connecting took too long');
      },
    );
  }

  @override
  void keep(FoundPrinter printer) {
    if (_disposed) return;
    _known = printer;
    _resting = false;
    _attempts = 0;
    switch (_state.value.connection) {
      case PrinterConnection.connecting:
        break;
      case PrinterConnection.connected:
        unawaited(refresh().catchError((_) {}));
        _schedule();
      case PrinterConnection.none || PrinterConnection.lost:
        _change(
          (state) => state.copyWith(
            printer: printer,
            connection: PrinterConnection.lost,
          ),
        );
        _seek();
    }
  }

  @override
  void rest() {
    _resting = true;
    if (!_state.value.settling) _timer?.cancel();
    _retry?.cancel();
  }

  /// Plans the next quiet attempt.
  void _seek() {
    if (_quietRound == _round) return;
    _retry?.cancel();
    final known = _known;
    final going =
        known != null && !_disposed && !_resting && _attempts < retryLimit;
    _change((state) => state.copyWith(seeking: going));
    if (!going) return;
    final step = _attempts < retryDelays.length
        ? _attempts
        : retryDelays.length - 1;
    final round = _round;
    _retry = Timer(retryDelays[step], () async {
      if (_scans == 0) {
        _attempts++;
        try {
          // The practice printer needs no Bluetooth.
          final ready = isPractice(known)
              ? TransportReadiness.ready
              : await _transport.readiness();
          if (round != _round || _disposed || _resting) return;
          if (ready == TransportReadiness.ready) {
            return await _connect(known, quiet: true);
          }
          // Will not get better by waiting.
          if (ready == TransportReadiness.unsupported) _attempts = retryLimit;
        } on Object catch (error) {
          debugPrint('Printer not reached: $error');
          if (round != _round) return;
        }
      }
      if (round == _round && !_resting) _seek();
    });
  }

  @override
  Future<void> disconnect() async {
    _round++;
    _known = null;
    _retry?.cancel();
    await _drop();
    _change(
      (state) => PrinterState(
        last: state.last,
        outcome: state.outcome,
        rests: state.rests,
        settling: state.settling,
      ),
    );
  }

  void _lost(PrinterLink link) {
    if (!identical(_link, link)) return;
    unawaited(_drop());
    // While connecting, the attempt itself notices and says so.
    if (_state.value.connection == PrinterConnection.connecting) return;
    _change((state) => state.copyWith(connection: PrinterConnection.lost));
    _seek();
  }

  Future<void> _drop() async {
    _timer?.cancel();
    final link = _link;
    final incoming = _incoming;
    _link = null;
    _incoming = null;
    _wake();
    // Nobody listens from here on; no need to wait for the other end.
    unawaited(incoming?.cancel());
    if (link != null) await _closeQuietly(link);
  }

  static Future<void> _closeQuietly(PrinterLink link) async {
    try {
      await link.close();
    } on Object catch (error) {
      debugPrint('Connection did not close: $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _round++;
    _retry?.cancel();
    _lookLimit?.cancel();
    for (final label in _fresh) {
      label.wait.cancel();
    }
    unawaited(_drop());
    _state.dispose();
  }

  // Asking

  @override
  Future<void> refresh() => _locked((_) => _readEverything());

  /// Without a status there is nobody there. The rest is nice to have: some
  /// units leave a question open.
  Future<void> _readEverything() async {
    _saw(await _askStatus());
    await _readRoll();
    final battery = await _maybe(
      P21Protocol.batteryQuery,
      _named('BATTERY ', const [2]),
      P21Protocol.parseBattery,
    );
    _change((state) => state.copyWith(battery: battery));
    await _readConfig();
  }

  Future<void> _readRoll() async {
    final roll = await _maybe(
      P21Protocol.rollQuery,
      _fixed(16),
      P21Protocol.parseRoll,
    );
    // No answer changes nothing; an answer without a size does.
    if (roll != null) {
      _change((state) => state.copyWith(media: () => roll.media));
    }
  }

  Future<PrinterConfig?> _readConfig() async {
    final config = await _maybe(
      P21Protocol.configQuery,
      _named('CONFIG ', const [10, 20]),
      P21Protocol.parseConfig,
    );
    _change((state) => state.copyWith(config: config));
    return config;
  }

  /// Null when the printer stays silent; throws when the connection is gone.
  Future<T?> _maybe<T>(
    Uint8List question,
    Uint8List? Function(Uint8List) take,
    T? Function(Uint8List) parse,
  ) async {
    final link = _link;
    try {
      return parse(await _ask(question, take));
    } on TransportException {
      if (link == null || !identical(_link, link)) rethrow;
      return null;
    }
  }

  /// Looks again by itself: seldom when all is fine, often when a hand is
  /// needed. [after] sets another time for the first look.
  void _schedule([Duration? after]) {
    _timer?.cancel();
    if (_disposed || _link == null) return;
    if (_resting && !_state.value.settling) return;
    final trouble = _state.value.status != PrinterStatus.ready;
    final soon = trouble || _fresh.isNotEmpty;
    _timer = Timer(after ?? (soon ? troubleRefresh : idleRefresh), () async {
      final link = _link;
      if (link == null) return;
      try {
        if (!_state.value.printing) {
          await _locked((_) async {
            final status = await _askStatus();
            final changed = status != _state.value.status;
            _saw(status);
            // Someone was at the printer: the roll may be another one.
            if (changed || !trouble) await _readEverything();
          });
        }
        _silences = 0;
      } on Object {
        // Some radios never tell that the other side is gone.
        if (identical(_link, link) && ++_silences >= 2) return _lost(link);
      }
      if (identical(_link, link)) _schedule();
    });
  }

  @override
  Future<void> setBeep({required bool on}) =>
      _set(P21Protocol.setBeep(on: on), (config) => config.beep == on);

  @override
  Future<void> setAutoOff(AutoOff value) =>
      _set(P21Protocol.setAutoOff(value), (config) => config.autoOff == value);

  Future<void> _set(Uint8List command, bool Function(PrinterConfig) taken) =>
      _locked((link) async {
        await link.write(command);
        final config = await _readConfig();
        if (config == null || !taken(config)) {
          throw const TransportException('setting not taken');
        }
      });

  // Printing

  @override
  Future<int> print(PrintJob job) async {
    if (!_state.value.isConnected) {
      throw PrintException(
        PrintFailure.notConnected,
        PrinterStatus.unknown,
        job.start,
        job.copies,
      );
    }
    // A second tap must never become a second job in the queue.
    if (_state.value.printing) {
      throw PrintException(
        PrintFailure.printer,
        PrinterStatus.busy,
        job.start,
        job.copies,
      );
    }
    _stop = false;
    final practice = isPractice(_state.value.printer);
    PrintOutcome? outcome;
    void ended(int done, [PrintException? problem]) =>
        outcome = PrintOutcome(job, done, problem);
    // Whoever says where to go on has looked.
    _forgetFresh((label) => label.isOf(job) && label.index >= job.start);
    // Goes on with the labels of before; [_printAll] looks after them.
    if (identical(_ended?.job.origin, job.origin)) _settle(null);

    _change(
      (state) => state.copyWith(
        printing: true,
        progress: () => PrintProgress(job.start, job.copies),
        job: () => job,
        last: practice ? null : () => null,
        outcome: () => null,
        rests: [
          for (final rest in state.rests)
            if (!identical(rest.job.origin, job.origin)) rest,
        ],
      ),
    );
    try {
      final done = await _locked((link) => _printAll(link, job));
      ended(done);
      return done;
    } on PrintException catch (problem) {
      ended(problem.done, problem);
      rethrow;
    } on TransportException {
      // Only the lock throws this, before anything was sent.
      final problem = PrintException(
        PrintFailure.notConnected,
        PrinterStatus.unknown,
        job.start,
        job.copies,
      );
      ended(job.start, problem);
      throw problem;
    } finally {
      if (!practice && outcome != null) _keepOutcome(outcome!);
      if (outcome != null && _fresh.any((label) => label.isOf(job))) {
        _settle(outcome);
      } else {
        _forgetNote(job);
      }
      _change(
        (state) => state.copyWith(
          printing: false,
          progress: () => null,
          job: () => null,
        ),
      );
      if (_link != null) _schedule(settleTime);
    }
  }

  void _keepOutcome(PrintOutcome outcome) {
    if (outcome.hasRest) store?.keep(outcome);
    final origin = outcome.job.origin;
    _change(
      (state) => outcome.hasRest
          ? state.copyWith(
              outcome: () => outcome,
              last: identical(state.last?.job.origin, origin)
                  ? () => null
                  : null,
              rests: [
                outcome,
                for (final rest in state.rests)
                  if (!identical(rest.job.origin, origin)) rest,
              ],
            )
          : state.copyWith(outcome: () => outcome, last: () => outcome),
    );
  }

  /// Before label [done] is sent: what to ask should the app be closed.
  void _note(PrintJob job, int done) {
    if (job.copies == 1 || isPractice(_state.value.printer)) return;
    final sure = _oldestFresh(job, done);
    store?.keep(
      PrintOutcome(
        job,
        sure,
        PrintException(
          PrintFailure.closed,
          PrinterStatus.unknown,
          sure,
          job.copies,
          done - sure + 1,
        ),
      ),
    );
  }

  /// [job] is over; what is left of it stays noted.
  void _forgetNote(PrintJob job) {
    final left = _state.value.rests.any(
      (rest) => identical(rest.job.origin, job.origin),
    );
    if (!left) store?.drop(job);
  }

  /// Empty, or someone is at the printer: the roll may be another one the
  /// next time it is ready.
  static bool _isTrouble(PrinterStatus status) =>
      status != PrinterStatus.ready && !status.isWorking;

  void _saw(PrinterStatus status) {
    _change((state) => state.copyWith(status: status));
    final printer = _state.value.printer;
    if (status == PrinterStatus.ready) {
      _forgetFresh((label) => label.printer == printer && !label.wait.isActive);
    }
    final ended = _ended;
    if (ended == null) return;
    final open = _fresh.where((label) => label.isOf(ended.job));
    if (open.isEmpty) {
      _settle(null);
    } else if (_isTrouble(status) && open.first.printer == printer) {
      _question(PrintFailure.printer, status);
    }
  }

  /// Waits for the last look after [ended]; null when there is none to wait
  /// for.
  void _settle(PrintOutcome? ended) {
    // Two jobs in a row: what is still open of the first stays in question.
    if (ended != null && _ended != null) _tooLate();
    _lookLimit?.cancel();
    final before = _ended;
    _ended = ended;
    if (before != null) _forgetNote(before.job);
    if (ended != null) _lookLimit = Timer(lookLimit, _tooLate);
    _change((state) => state.copyWith(settling: ended != null));
  }

  /// Nobody could look in time.
  void _tooLate() {
    _question(PrintFailure.uncertain, PrinterStatus.unknown);
  }

  /// The labels of [_ended] that are not sure yet may be missing.
  void _question(PrintFailure why, PrinterStatus status) {
    final ended = _ended;
    if (ended == null) return;
    final sure = _sureOf(ended.job, ended.done);
    if (sure < ended.done && ended.total > 1) {
      _keepOutcome(
        PrintOutcome(
          ended.job,
          sure,
          PrintException(
            why,
            status,
            sure,
            ended.total,
            ended.done - sure + ended.maybe,
          ),
        ),
      );
    }
    // Last: whoever waits for the end gets the right one.
    _settle(null);
  }

  /// How many of [done] labels came out for sure; the others are no longer
  /// waited for.
  int _sureOf(PrintJob job, int done) {
    final sure = _oldestFresh(job, done);
    _forgetFresh((label) => label.isOf(job));
    return sure;
  }

  int _oldestFresh(PrintJob job, int done) => _fresh
      .where((label) => label.isOf(job))
      .fold(done, (sure, label) => math.min(sure, label.index));

  void _forgetFresh(bool Function(_Fresh label) which) =>
      _fresh.removeWhere((label) {
        if (!which(label)) return false;
        label.wait.cancel();
        return true;
      });

  @override
  void dropRest(PrintOutcome rest) {
    if (identical(_ended?.job.origin, rest.job.origin)) {
      _forgetFresh((label) => label.isOf(rest.job));
      _settle(null);
    }
    store?.drop(rest.job);
    _change(
      (state) => state.copyWith(
        rests: [
          for (final other in state.rests)
            if (!identical(other.job.origin, rest.job.origin)) other,
        ],
      ),
    );
  }

  @override
  void forgetLast() {
    if (_state.value.last == null) return;
    _change((state) => state.copyWith(last: () => null));
  }

  @override
  void stopPrinting() {
    final progress = _state.value.progress;
    if (progress == null) return;
    _stop = true;
    _change(
      (state) => state.copyWith(
        progress: () =>
            PrintProgress(progress.done, progress.total, stopping: true),
      ),
    );
  }

  Future<int> _printAll(PrinterLink link, PrintJob job) async {
    var done = job.start;
    var sent = false;
    // Labels after [done] that may have come out.
    var maybe = 0;
    PrintException failure(PrintFailure kind, [PrinterStatus? status]) =>
        PrintException(
          kind,
          status ?? PrinterStatus.unknown,
          done,
          job.copies,
          maybe,
        );
    // An empty roll shows late: labels that seemed fine may be missing.
    void stepBack(PrinterStatus status) {
      if (!_isTrouble(status)) return;
      final sure = _sureOf(job, done);
      maybe += done - sure;
      done = sure;
    }

    try {
      await _readRoll();
      final roll = _state.value.media;
      if (roll != null && !job.anyRoll && !rollFits(roll, job.media)) {
        throw failure(PrintFailure.wrongRoll);
      }
      // The printer must never hear of a gap its roll does not have.
      final media = roll == null
          ? job.media
          : job.media.copyWith(gapMm: roll.gapMm);
      final patience = _patienceFor(media);
      for (var i = job.start; i < job.copies; i++) {
        final before = await _whenIdle(link, patience);
        if (before != PrinterStatus.ready) {
          stepBack(before);
          throw failure(PrintFailure.printer, before);
        }
        if (_stop) break;
        _note(job, done);
        _buffer.clear();
        sent = true;
        maybe = 1;
        await link
            .write(
              P21Protocol.printJob(job.page(i), media, density: job.density),
            )
            .timeout(patience, onTimeout: () => _giveUp(link));
        final (after, isOut) = await _whenDone(link, patience);
        if (isOut) {
          final printer = _state.value.printer;
          if (!isPractice(printer)) {
            _fresh.add(
              _Fresh(job.origin, done, printer, Timer(emptyReport, () {})),
            );
          }
          done++;
          maybe = 0;
        }
        if (after.isWorking) throw failure(PrintFailure.uncertain);
        if (after != PrinterStatus.ready) {
          stepBack(after);
          throw failure(PrintFailure.printer, after);
        }
        _change(
          (state) => state.copyWith(
            progress: () => PrintProgress(done, job.copies, stopping: _stop),
          ),
        );
      }
      return done;
    } on PrintException {
      rethrow;
    } on Object {
      throw failure(sent ? PrintFailure.uncertain : PrintFailure.notConnected);
    }
  }

  Duration _patienceFor(LabelMedia media) =>
      labelPatience * math.max(1, media.lengthMm / 75);

  /// Half a picture may be on its way: this connection is of no more use.
  Never _giveUp(PrinterLink link) {
    _lost(link);
    throw const TransportException('writing took too long');
  }

  Future<PrinterStatus> _look(PrinterLink link) async {
    if (!identical(_link, link)) {
      throw const TransportException('connection lost');
    }
    final status = await _askStatus();
    _saw(status);
    return status;
  }

  /// The status once the printer has finished what it was doing.
  Future<PrinterStatus> _whenIdle(PrinterLink link, Duration patience) =>
      _patiently(patience, (over) async {
        while (true) {
          final status = await _look(link);
          if (!status.isWorking || over()) return status;
          await Future<void>.delayed(pollInterval);
        }
      });

  /// The status after a label was sent, and whether the label came out for
  /// sure.
  ///
  /// A real P21 is busy from the end of sending until the label is out, then
  /// ready: that is enough. One that was never seen busy may not have started
  /// yet, so ready then only counts when it still is after [settleTime].
  Future<(PrinterStatus, bool)> _whenDone(
    PrinterLink link,
    Duration patience,
  ) => _patiently(patience, (over) async {
    var worked = false;
    var settled = false;
    while (true) {
      await Future<void>.delayed(settled ? settleTime : pollInterval);
      final PrinterStatus status;
      try {
        status = await _look(link);
      } on TransportException {
        if (!identical(_link, link) || over()) rethrow;
        // Some units may stay silent while the motor runs.
        settled = false;
        continue;
      }
      if (status == PrinterStatus.ready) {
        if (settled || worked) return (status, true);
        settled = true;
      } else if (status.isWorking && !over()) {
        worked = true;
        settled = false;
      } else {
        return (status, false);
      }
    }
  });

  /// Runs [action], which can ask whether [patience] is over.
  Future<T> _patiently<T>(
    Duration patience,
    Future<T> Function(bool Function() over) action,
  ) async {
    final limit = Timer(patience, () {});
    try {
      return await action(() => !limit.isActive);
    } finally {
      limit.cancel();
    }
  }

  // Wire

  Future<PrinterStatus> _askStatus() async => PrinterStatus.fromCode(
    (await _ask(P21Protocol.statusQuery, _fixed(1))).single,
  );

  /// One question at a time: the printer mixes answers up otherwise.
  /// [action] gets the connection of the moment its turn comes.
  Future<T> _locked<T>(Future<T> Function(PrinterLink link) action) {
    final result = _queue.then((_) {
      final link = _link;
      if (link == null) throw const TransportException('not connected');
      return action(link);
    });
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<Uint8List> _ask(
    Uint8List command,
    Uint8List? Function(Uint8List) take,
  ) async {
    final link = _link;
    if (link == null) throw const TransportException('not connected');
    _buffer.clear();
    _arrived = Completer<void>();
    await link.write(command);
    final limit = Timer(replyTimeout, _wake);
    try {
      while (true) {
        if (!identical(_link, link)) {
          throw const TransportException('connection lost');
        }
        final reply = take(_buffer.toBytes());
        if (reply != null) return reply;
        if (!limit.isActive) throw const TransportException('no answer');
        await _arrived!.future;
        _arrived = Completer<void>();
      }
    } finally {
      limit.cancel();
    }
  }

  void _wake() {
    final arrived = _arrived;
    if (arrived != null && !arrived.isCompleted) arrived.complete();
  }

  static Uint8List? Function(Uint8List) _fixed(int length) =>
      (bytes) => bytes.length < length ? null : bytes.sublist(0, length);

  /// The payload can contain line ends, so go by length.
  static Uint8List? Function(Uint8List) _named(
    String name,
    List<int> lengths,
  ) => (bytes) {
    final text = String.fromCharCodes(bytes);
    final at = text.indexOf(name);
    if (at < 0) return null;
    final start = at + name.length;
    for (final length in lengths.reversed) {
      final end = start + length;
      if (bytes.length >= end + 2 &&
          bytes[end] == 0x0d &&
          bytes[end + 1] == 0x0a) {
        return bytes.sublist(start, end);
      }
    }
    return null;
  };
}

/// A label that seemed to come out a moment ago.
class _Fresh {
  const _Fresh(this.origin, this.index, this.printer, this.wait);

  final PrintJob origin;
  final int index;
  final FoundPrinter? printer;
  final Timer wait;

  bool isOf(PrintJob job) => identical(origin, job.origin);
}
