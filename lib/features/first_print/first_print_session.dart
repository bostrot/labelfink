import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../core/model/label_document.dart';
import '../../core/model/label_media.dart';
import '../../core/render/mono_bitmap.dart';
import '../../printer/bluetooth/link_details.dart';
import '../../printer/p21_protocol.dart';
import '../../printer/printer_transport.dart';
import 'first_print_report.dart';
import 'test_pattern.dart';

enum FirstPrintWork { none, connecting, asking, sending, watching }

/// Why nothing (more) happens. The screen has the words.
enum FirstPrintProblem {
  unreachable,
  lost,
  lostWhilePrinting,

  /// The printer said why; see [FirstPrintSession.status].
  notReady,
  wrongRoll,
}

/// The questions of step four, with the answers as they go into the report.
enum FirstPrintQuestion {
  cameOut('Both labels came out', ['both', 'only one', 'none']),
  firstNumber('First number to be read', ['0', '5', '10', 'another or none']),
  lastNumber('Last number to be read', ['40', '35', '30', 'another or none']),
  wayRound('TOP can be read with the arrow up', ['yes', 'mirrored', 'unclear']),
  darkness('Darkness', ['too light', 'good', 'too dark']);

  const FirstPrintQuestion(this.report, this.answers);

  final String report;
  final List<String> answers;
}

@immutable
class _Entry {
  const _Entry(this.at, this.text);

  final Duration at;
  final String text;
}

/// One visit to the "First print" screen. Talks to the printer directly
/// instead of through `PrinterService`, because it wants to write down every
/// byte. Sends a label only when asked to, and never a second time.
class FirstPrintSession extends ChangeNotifier {
  FirstPrintSession(
    this._transport, {
    this.replyTimeout = const Duration(seconds: 3),
    this.quietTime = const Duration(milliseconds: 150),
    this.pollInterval = const Duration(milliseconds: 500),
    this.watchTime = const Duration(seconds: 10),
  });

  static const greeting = 'Hello!';
  static const media = LabelMedia.standard;
  static const usualDensity = 12;

  static LabelDocument get textLabel => LabelDocument.text('hello', greeting);

  final PrinterTransport _transport;
  final Duration replyTimeout;

  /// Waited after an answer, in case more follows.
  final Duration quietTime;
  final Duration pollInterval;
  final Duration watchTime;

  final Stopwatch _clock = Stopwatch()..start();
  final List<_Entry> _log = [];
  final List<({LinkDetails details, Duration opened})> _links = [];
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  final Set<FoundPrinter> _seen = {};
  StreamSubscription<Uint8List>? _incoming;
  PrinterLink? _link;
  bool _disposed = false;

  /// From the first byte of a job until the watching is over.
  bool _jobUnderWay = false;

  FirstPrintWork work = FirstPrintWork.none;
  FirstPrintProblem? problem;
  FoundPrinter? printer;
  PrinterStatus? status;
  RollReport? roll;
  BatteryLevel? battery;
  PrinterConfig? config;
  bool textPrinted = false;
  bool patternPrinted = false;
  int secondsLeft = 0;

  /// Question to the place of the chosen answer.
  final Map<FirstPrintQuestion, int> answers = {};

  bool get isConnected => _link != null;
  bool get isBusy => work != FirstPrintWork.none;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _write(String text) => _log.add(_Entry(_clock.elapsed, text));

  /// What came of a search; without a printer it is all there is to report.
  void noteSearch(TransportReadiness readiness) =>
      _write('search: Bluetooth ${readiness.name}');

  void noteFound(int printers) => _write('search over: $printers found');

  void answer(FirstPrintQuestion question, int choice) {
    answers[question] = choice;
    _changed();
  }

  /// Step one. Prints nothing.
  Future<void> connect(FoundPrinter found) async {
    if (isBusy) return;
    await _drop();
    work = FirstPrintWork.connecting;
    problem = null;
    printer = found;
    _seen.add(found);
    status = null;
    roll = null;
    battery = null;
    config = null;
    _changed();
    final opened = _clock.elapsed;
    _write('connect');
    try {
      final link = await _transport.open(found.id);
      if (_disposed) {
        await link.close();
        return;
      }
      _link = link;
      if (link case final LinkDetails details) {
        _links.add((details: details, opened: opened));
      }
      _incoming = link.incoming.listen(_onBytes);
      unawaited(
        link.closed.then((_) {
          if (identical(_link, link)) _onLost();
        }),
      );
      _write('connected');
    } on TransportException catch (error) {
      _write('could not connect: ${error.message}');
      problem = FirstPrintProblem.unreachable;
      work = FirstPrintWork.none;
      _changed();
      return;
    }
    work = FirstPrintWork.none;
    await ask();
  }

  /// Status, roll, battery and settings.
  Future<void> ask() async {
    if (isBusy || !isConnected) return;
    work = FirstPrintWork.asking;
    problem = null;
    _changed();
    try {
      await _askStatus();
      final block = await _ask(
        'roll (ESC ! o)',
        P21Protocol.rollQuery,
        (bytes) => bytes.length >= 16 ? bytes.sublist(0, 16) : null,
      );
      if (block != null) {
        roll = P21Protocol.parseRoll(block);
        if (roll == null) _write('roll answer has a wrong checksum');
      }
      final level = await _ask(
        'BATTERY?',
        P21Protocol.batteryQuery,
        (bytes) => _after(bytes, 'BATTERY ', 2),
      );
      if (level != null) battery = P21Protocol.parseBattery(level);
      final settings = await _ask(
        'CONFIG?',
        P21Protocol.configQuery,
        (bytes) => _after(bytes, 'CONFIG ', 10),
      );
      if (settings != null) config = P21Protocol.parseConfig(settings);
    } on TransportException {
      _onLost();
    }
    if (work == FirstPrintWork.asking) work = FirstPrintWork.none;
    _changed();
  }

  Future<void> _askStatus() async {
    final code = await _ask(
      'status (ESC ! ?)',
      P21Protocol.statusQuery,
      (bytes) => bytes.isEmpty ? null : bytes,
    );
    if (code != null) status = PrinterStatus.fromCode(code.first);
    _changed();
  }

  Future<void> printText(MonoBitmap bitmap) async {
    if (await _print('text label', bitmap)) textPrinted = true;
    _changed();
  }

  Future<void> printPattern({
    int density = usualDensity,
    BlePacing pacing = BlePacing.large,
  }) async {
    final name = pacing == BlePacing.large
        ? 'test pattern'
        : 'test pattern in small packets';
    if (await _print(name, TestPattern.draw(), density, pacing)) {
      patternPrinted = true;
    }
    _changed();
  }

  /// Sends exactly one job for one label. True when all of it was sent.
  Future<bool> _print(
    String name,
    MonoBitmap bitmap, [
    int density = usualDensity,
    BlePacing pacing = BlePacing.large,
  ]) async {
    if (isBusy || !isConnected) return false;
    problem = null;
    // The size and gap sent have to match the roll.
    final loaded = roll?.media;
    if (loaded != null &&
        (!loaded.fits(media) || loaded.gapMm != media.gapMm)) {
      _write('$name not sent: another roll is loaded');
      problem = FirstPrintProblem.wrongRoll;
      _changed();
      return false;
    }
    work = FirstPrintWork.sending;
    status = null;
    _changed();
    var sent = false;
    try {
      await _askStatus();
      // No answer at all is worth a try; a clear "no" is not.
      final now = status;
      if (now != null &&
          now != PrinterStatus.ready &&
          now != PrinterStatus.unknown) {
        _write('$name not sent: status ${now.name}');
        problem = FirstPrintProblem.notReady;
        work = FirstPrintWork.none;
        _changed();
        return false;
      }
      final link = _link;
      if (link == null) throw const TransportException('connection lost');
      if (link case final LinkDetails details) details.pacing = pacing;
      final job = P21Protocol.printJob(bitmap, media, density: density);
      _write(
        '> $name: SIZE, GAP, DIRECTION, DENSITY $density, CLS, '
        'BITMAP ${bitmap.height ~/ 8} x ${bitmap.width}, PRINT 1 '
        '(${job.length} bytes)',
      );
      _jobUnderWay = true;
      await link.write(job);
      sent = true;
      _write('$name sent');
      await _watch(link);
    } on TransportException {
      if (_jobUnderWay && !sent) {
        _write('$name only partly sent; not sent again');
      }
      // Also hangs up when only a packet was refused: half a job would
      // swallow the next command as dots.
      _onLost();
    }
    _jobUnderWay = false;
    if (work != FirstPrintWork.none) work = FirstPrintWork.none;
    _changed();
    return sent;
  }

  /// Keeps asking how the printer is and writes down whatever comes.
  Future<void> _watch(PrinterLink link) async {
    work = FirstPrintWork.watching;
    _write(
      '> status (ESC ! ?) every ${pollInterval.inMilliseconds} ms '
      'for ${watchTime.inSeconds} s',
    );
    final rounds = watchTime.inMilliseconds ~/ pollInterval.inMilliseconds;
    for (var round = 0; round < rounds; round++) {
      secondsLeft = ((rounds - round) * pollInterval.inMilliseconds / 1000)
          .ceil();
      _buffer.clear();
      _changed();
      if (_disposed || !identical(_link, link)) break;
      await link.write(P21Protocol.statusQuery);
      await Future<void>.delayed(pollInterval);
      final bytes = _buffer.toBytes();
      if (bytes.isNotEmpty) status = PrinterStatus.fromCode(bytes.first);
    }
    if (!_disposed && !identical(_link, link)) {
      throw const TransportException('connection lost');
    }
    _write('end of watching');
  }

  Future<Uint8List?> _ask(
    String name,
    Uint8List command,
    Uint8List? Function(Uint8List bytes) take,
  ) async {
    final link = _link;
    if (link == null) throw const TransportException('connection lost');
    _buffer.clear();
    _write('> $name');
    await link.write(command);
    const step = Duration(milliseconds: 20);
    for (var waited = Duration.zero; waited < replyTimeout; waited += step) {
      await Future<void>.delayed(step);
      if (!identical(_link, link)) {
        throw const TransportException('connection lost');
      }
      if (take(_buffer.toBytes()) == null) continue;
      await Future<void>.delayed(quietTime);
      return take(_buffer.toBytes());
    }
    _write(_buffer.isEmpty ? 'no answer' : 'answer not understood');
    return null;
  }

  static Uint8List? _after(Uint8List bytes, String name, int length) {
    final at = latin1.decode(bytes).indexOf(name);
    if (at < 0 || bytes.length < at + name.length + length) return null;
    return bytes.sublist(at + name.length, at + name.length + length);
  }

  void _onBytes(Uint8List bytes) {
    _write('< ${FirstPrintReport.hex(bytes)}');
    _buffer.add(bytes);
  }

  void _onLost() {
    if (_link == null) return;
    _write('connection lost');
    problem = _jobUnderWay
        ? FirstPrintProblem.lostWhilePrinting
        : FirstPrintProblem.lost;
    unawaited(_drop());
    _changed();
  }

  Future<void> _drop() async {
    final link = _link;
    _link = null;
    await _incoming?.cancel();
    _incoming = null;
    await link?.close();
  }

  /// Everything in one text, ready to be shown.
  String report(PhoneFacts phone) {
    final entries = [
      ..._log,
      for (final (:details, :opened) in _links)
        for (final note in details.notes)
          _Entry(opened + note.at, 'Bluetooth: ${note.text}'),
    ];
    // List.sort may swap equal times.
    final order = [for (var i = 0; i < entries.length; i++) i]
      ..sort((a, b) {
        final byTime = entries[a].at.compareTo(entries[b].at);
        return byTime != 0 ? byTime : a - b;
      });
    final details = _links.lastOrNull?.details;
    final lines = [
      'Labelfink first print',
      'App: ${phone.app}',
      phone.system,
      'Phone: ${phone.model}',
      if (printer != null)
        'Printer: ${FirstPrintReport.printerName(printer!.name)}',
      if (config != null)
        'Firmware: ${config!.firmware}, hardware: ${config!.hardware}, '
            '${config!.dpi} dpi',
      if (battery != null)
        'Battery: ${battery!.percent}%${battery!.charging ? ', charging' : ''}',
      if (roll != null) 'Roll: ${_rollWords(roll!.media)}',
      if (details == null)
        printer == null
            ? 'Connection: none'
            : 'Connection: not over Bluetooth LE, or never opened'
      else ...[
        'MTU: ${details.mtu}',
        for (final pacing in const [BlePacing.large, BlePacing.small])
          'Packets, ${pacing == BlePacing.large ? 'usual' : 'other'}: up to '
              '${pacing.packetBytes} bytes, ${pacing.pause.inMilliseconds} ms '
              'apart without credits',
        'Services:',
        for (final service in details.services) '  $service',
      ],
      '',
      'Answers',
      for (final question in FirstPrintQuestion.values)
        '${question.report}: ${answers.containsKey(question) ? question.answers[answers[question]!] : 'not answered'}',
      '',
      'Log, seconds since the start (> to the printer, < from it)',
      for (final index in order)
        '${FirstPrintReport.time(entries[index].at)}  ${entries[index].text}',
    ];
    var text = lines.join('\n');
    for (final printer in _seen) {
      text = FirstPrintReport.clean(
        text,
        deviceId: printer.id,
        printerName: printer.name,
      );
    }
    return text;
  }

  static String _rollWords(LabelMedia? media) => media == null
      ? 'no tag'
      : '${media.widthMm.round()} x ${media.lengthMm.round()} mm, '
            '${media.kind.name}, ${media.color.name}';

  /// Hangs up; the printer is free for others when this completes.
  Future<void> close() {
    _disposed = true;
    return _drop();
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}
