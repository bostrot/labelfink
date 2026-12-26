import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../printer_transport.dart';
import 'ble_radio.dart';
import 'link_details.dart';

/// Reaches the printer over Bluetooth LE. See docs/protocol.md, "Connection".
class BleTransport implements PrinterTransport {
  BleTransport(
    this._radio, {
    this.pacing = BlePacing.large,
    this.connectTimeout = const Duration(seconds: 15),
    this.creditTimeout = const Duration(seconds: 3),
  });

  static const service = 'ff00';
  static const answers = 'ff01';
  static const commands = 'ff02';
  static const credits = 'ff03';

  static const _wantedMtu = 517;

  /// What every connection has before anybody asks for more.
  static const _smallestMtu = 23;

  final BleRadio _radio;
  final BlePacing pacing;
  final Duration connectTimeout;

  /// How long a write waits for credits before it goes on without them.
  final Duration creditTimeout;

  static bool isPrinterName(String name) {
    final start = name.trimLeft().toUpperCase();
    return start.startsWith('P21') || start.startsWith('P22');
  }

  @override
  Future<TransportReadiness> readiness({bool ask = false}) async {
    var state = await _radio.state();
    if (state == RadioState.missing) return TransportReadiness.unsupported;
    // First the permission: without it the app may not ask to switch on.
    if (!await _radio.allowed(ask: ask)) return TransportReadiness.noPermission;
    // iOS tells the state only now.
    if (ask) state = await _radio.state();
    if (state == RadioState.missing) return TransportReadiness.unsupported;
    if (state == RadioState.off && ask) {
      try {
        await _radio.switchOn();
      } on Object {
        // The next look tells.
      }
      state = await _radio.state();
    }
    return state == RadioState.on
        ? TransportReadiness.ready
        : TransportReadiness.bluetoothOff;
  }

  @override
  Stream<List<FoundPrinter>> scan({
    Duration timeout = const Duration(seconds: 12),
  }) {
    final found = <String, FoundPrinter>{};
    StreamSubscription<FoundPrinter>? results;
    Timer? limit;
    late final StreamController<List<FoundPrinter>> out;
    Future<void> stop() async {
      limit?.cancel();
      await results?.cancel();
      if (!out.isClosed) await out.close();
    }

    out = StreamController(
      onListen: () async {
        try {
          if (await _radio.usesPicker()) {
            final picked = await _radio.pick();
            if (picked != null && !out.isClosed) out.add([picked]);
            await stop();
            return;
          }
        } on Object {
          if (!out.isClosed) out.addError(const TransportException('picker'));
          await stop();
          return;
        }
        if (out.isClosed || !out.hasListener) return;
        results = _radio.nearby().listen(
          (printer) {
            if (!isPrinterName(printer.name)) return;
            found[printer.id] = printer;
            out.add(
              found.values.toList()..sort(
                (a, b) => (b.signal ?? -999).compareTo(a.signal ?? -999),
              ),
            );
          },
          onError: (Object _) {
            if (!out.isClosed) out.addError(const TransportException('scan'));
            unawaited(stop());
          },
        );
        limit = Timer(timeout, stop);
      },
      onCancel: () async {
        limit?.cancel();
        await results?.cancel();
      },
    );
    return out.stream;
  }

  Future<void> _turn = Future.value();
  BleLink? _last;

  /// One at a time, and the link before is closed first: to the phone both
  /// are the same connection, so an old one closing late would end the new.
  @override
  Future<PrinterLink> open(String printerId) {
    final result = _turn.then((_) => _openNext(printerId));
    _turn = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<PrinterLink> _openNext(String printerId) async {
    await _last?.close();
    final link = _last = BleLink._(_radio, printerId, pacing, creditTimeout);
    try {
      await link._open(connectTimeout);
      return link;
    } on Object catch (error) {
      await link.close();
      if (error is TransportException) rethrow;
      // The message of the package may hold the address.
      throw const TransportException('could not connect');
    }
  }
}

class BleLink implements PrinterLink, LinkDetails {
  BleLink._(this._radio, this._id, this.pacing, this._creditTimeout);

  final BleRadio _radio;
  final String _id;
  final Duration _creditTimeout;
  final Stopwatch _clock = Stopwatch()..start();
  final StreamController<Uint8List> _incoming = StreamController.broadcast();
  final Completer<void> _closed = Completer();
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Future<void> _writes = Future.value();

  /// Null until the printer sends its first credit.
  int? _credits;
  int? _creditPacketBytes;
  Completer<void>? _moreCredits;

  @override
  BlePacing pacing;

  @override
  int mtu = BleTransport._smallestMtu;

  @override
  final List<String> services = [];

  @override
  final List<LinkNote> notes = [];

  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  @override
  Future<void> get closed => _closed.future;

  void _note(String text) => notes.add(LinkNote(_clock.elapsed, text));

  Future<void> _open(Duration timeout) async {
    // Android's first try often fails for no reason. Nothing has been sent
    // yet, so a second one is safe.
    try {
      await _radio.connect(_id, timeout);
    } on Object {
      _note('first try to connect failed');
      await _radio.disconnect(_id).catchError((_) {});
      await _radio.connect(_id, timeout);
    }
    _note('connected');
    _subscriptions.add(_radio.lost(_id).listen((_) => _end('connection lost')));

    try {
      mtu = max(
        BleTransport._smallestMtu,
        await _radio.requestMtu(_id, BleTransport._wantedMtu),
      );
      _note('MTU $mtu');
    } on Object {
      _note('no answer about the MTU, using $mtu');
    }
    _checkOpen();

    final found = await _radio.services(_id);
    services.addAll([
      for (final service in found)
        '${service.uuid}: ${[for (final characteristic in service.characteristics) '${characteristic.uuid} (${characteristic.properties.join(', ')})'].join(', ')}',
    ]);
    final own = {
      for (final service in found)
        if (service.uuid == BleTransport.service)
          for (final characteristic in service.characteristics)
            characteristic.uuid: characteristic.properties,
    };
    if (!own.containsKey(BleTransport.commands) ||
        !own.containsKey(BleTransport.answers)) {
      throw TransportException('not a known printer: ${services.join('; ')}');
    }

    if (_canTell(own[BleTransport.credits])) {
      try {
        await _listen(
          BleTransport.credits,
          own[BleTransport.credits]!,
          _onCredits,
        );
      } on Object {
        _note('could not listen to ${BleTransport.credits}');
      }
    }
    await _listen(BleTransport.answers, own[BleTransport.answers]!, (bytes) {
      if (!_incoming.isClosed) _incoming.add(bytes);
    });
    _checkOpen();
    _note('listening');
  }

  static bool _canTell(Set<String>? properties) =>
      properties != null &&
      (properties.contains('notify') || properties.contains('indicate'));

  Future<void> _listen(
    String characteristic,
    Set<String> properties,
    void Function(Uint8List) onValue,
  ) async {
    _subscriptions.add(
      _radio.values(_id, BleTransport.service, characteristic).listen(onValue),
    );
    await _radio.subscribe(
      _id,
      BleTransport.service,
      characteristic,
      indicate: !properties.contains('notify'),
    );
  }

  void _onCredits(Uint8List bytes) {
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    if (bytes.length >= 2 && bytes[0] == 1) {
      _credits = (_credits ?? 0) + bytes[1];
      _note('${BleTransport.credits}: $hex (${bytes[1]} credits)');
      _wake();
    } else if (bytes.length >= 3 && bytes[0] == 2) {
      final size = bytes[1] | bytes[2] << 8;
      if (size > 0) _creditPacketBytes = size;
      _note('${BleTransport.credits}: $hex (packets of $size bytes)');
    } else {
      _note('${BleTransport.credits}: $hex');
    }
  }

  void _wake() {
    final waiting = _moreCredits;
    _moreCredits = null;
    waiting?.complete();
  }

  int get _packetBytes => [
    pacing.packetBytes,
    mtu - 3,
    ?_creditPacketBytes,
  ].reduce(min).clamp(1, 512);

  /// A phone that only lets small packets through gets the pause for those.
  Duration get _pause =>
      _packetBytes <= BlePacing.small.packetBytes &&
          pacing.pause > BlePacing.small.pause
      ? BlePacing.small.pause
      : pacing.pause;

  @override
  Future<void> write(Uint8List bytes) {
    final result = _writes.then((_) => _write(bytes));
    _writes = result.catchError((_) {});
    return result;
  }

  Future<void> _write(Uint8List bytes) async {
    final time = Stopwatch()..start();
    var packets = 0;
    var waits = 0;
    var size = 0;
    for (var at = 0; at < bytes.length; at += size, packets++) {
      if (packets > 0 && _credits == null) {
        await Future<void>.delayed(_pause);
      }
      if (_credits == 0) {
        waits++;
        await _waitForCredits();
      }
      _checkOpen();
      size = min(_packetBytes, bytes.length - at);
      if (_credits != null) _credits = _credits! - 1;
      try {
        await Future.any([
          _radio.write(
            _id,
            BleTransport.service,
            BleTransport.commands,
            Uint8List.sublistView(bytes, at, at + size),
          ),
          closed.then<void>(
            (_) => throw const TransportException('connection lost'),
          ),
        ]);
      } on TransportException {
        rethrow;
      } on Object {
        // The rest would be read as commands, so stop here.
        _note('packet ${packets + 1} was refused after $at bytes');
        throw const TransportException('write failed');
      }
    }
    if (packets > 1) {
      _note(
        'sent ${bytes.length} bytes in $packets packets of up to '
        '$_packetBytes, ${time.elapsedMilliseconds} ms, waited $waits times '
        'for credits',
      );
    }
  }

  /// Nobody knows whether every printer keeps sending credits. After a while
  /// the job goes on at its own pace: half a label is worse.
  Future<void> _waitForCredits() async {
    final more = _moreCredits = Completer<void>();
    await Future.any([
      more.future,
      closed,
      Future<void>.delayed(_creditTimeout),
    ]);
    if (_credits == 0 && !_closed.isCompleted) {
      _note('no new credits, going on without them');
      _credits = null;
    }
  }

  void _checkOpen() {
    if (_closed.isCompleted) throw const TransportException('connection lost');
  }

  void _end(String why) {
    if (_closed.isCompleted) return;
    _note(why);
    _closed.complete();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_incoming.close());
  }

  Future<void>? _closing;

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _end('closed');
    try {
      await _radio.disconnect(_id);
    } on Object {
      // It was gone already.
    }
  }
}
