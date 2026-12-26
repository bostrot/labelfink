import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/render/mono_bitmap.dart';
import 'p21_protocol.dart';
import 'printer_transport.dart';

/// A label the fake printer "printed", read back from the raw bytes.
class FakePrint {
  const FakePrint(
    this.bitmap,
    this.copies,
    this.density,
    this.size, [
    this.gap = '',
  ]);

  final MonoBitmap bitmap;
  final int copies;
  final int density;

  /// The SIZE line as sent.
  final String size;

  /// The GAP line as sent.
  final String gap;
}

/// Behaves like a P21 on the wire: same questions, same answers. Status, roll,
/// battery and settings start out as a real one gave them, see
/// docs/protocol.md. Change the public fields to play through errors.
class FakeTransport implements PrinterTransport {
  FakeTransport({
    this.answerDelay = const Duration(milliseconds: 20),
    this.printTime = const Duration(seconds: 4),
    this.printers = const [
      FoundPrinter(id: 'fake-p21', name: 'P21', signal: -48),
      FoundPrinter(id: 'fake-p22', name: 'P22', signal: -71),
    ],
  });

  /// A real one takes up to half a second once it has been idle; the app
  /// would only seem slow with that.
  final Duration answerDelay;

  /// How long the status says busy for one label.
  final Duration printTime;
  List<FoundPrinter> printers;

  TransportReadiness ready = TransportReadiness.ready;
  PrinterStatus status = PrinterStatus.ready;
  int battery = 75;
  bool charging = false;
  bool beep = true;
  AutoOff autoOff = AutoOff.minutes30;

  /// The tag of the stock 14 x 40 mm roll; null for a roll without one.
  List<int>? tag = const [1, 0x12, 3, 0, 3, 1, 0x12, 0x12, 0x15, 40, 15, 14];

  /// Labels left on the roll.
  int labelsLeft = 130;

  /// Out of reach or switched off: connecting fails.
  bool away = false;

  /// Breaks the connection when a line starting with this arrives, such as
  /// `SIZE`, `BITMAP` or `PRINT`. Works once.
  String? dropAt;

  /// The line at [dropAt] is still obeyed before the connection breaks.
  bool dropAfter = false;

  /// Lines starting with one of these get no answer and change nothing.
  final Set<String> deaf = {};

  /// How long after the last label the printer notices the empty roll.
  Duration emptyDelay = Duration.zero;

  /// How often somebody tried to connect.
  int opened = 0;

  final List<FakePrint> prints = [];
  FakeLink? link;

  @override
  Future<TransportReadiness> readiness({bool ask = false}) async => ready;

  @override
  Stream<List<FoundPrinter>> scan({
    Duration timeout = const Duration(seconds: 12),
  }) async* {
    for (var i = 1; i <= printers.length; i++) {
      await Future<void>.delayed(answerDelay * 10);
      yield printers.sublist(0, i);
    }
  }

  @override
  Future<PrinterLink> open(String printerId) async {
    opened++;
    await Future<void>.delayed(answerDelay);
    if (away || !printers.any((printer) => printer.id == printerId)) {
      throw const TransportException('printer is away');
    }
    return link = FakeLink._(this);
  }
}

class FakeLink implements PrinterLink {
  FakeLink._(this._printer);

  final FakeTransport _printer;
  final StreamController<Uint8List> _out = StreamController.broadcast();
  final Completer<void> _closed = Completer();
  final BytesBuilder _in = BytesBuilder();
  String _size = '';
  String _gap = '';
  int _density = 0;
  MonoBitmap? _page;
  bool _busy = false;

  @override
  Stream<Uint8List> get incoming => _out.stream;

  @override
  Future<void> get closed => _closed.future;

  @override
  Future<void> close() async {
    if (_closed.isCompleted) return;
    _closed.complete();
    await _out.close();
  }

  @override
  Future<void> write(Uint8List bytes) async {
    if (_closed.isCompleted) throw const TransportException('closed');
    _in.add(bytes);
    _read();
    if (_closed.isCompleted) throw const TransportException('closed');
  }

  void _read() {
    var data = _in.takeBytes();
    while (!_closed.isCompleted) {
      final end = _lineEnd(data);
      final bitmap = _bitmapSize(data);
      if (bitmap != null) {
        if (_drops('BITMAP')) return;
        final (start, rowBytes, rows) = bitmap;
        final stop = start + rowBytes * rows;
        if (data.length < stop + 2) break;
        _page = MonoBitmap.fromHead(data.sublist(start, stop), rowBytes, rows);
        data = data.sublist(stop + 2);
        continue;
      }
      if (end < 0) break;
      final line = data.sublist(0, end);
      final text = latin1.decode(line);
      final drops = _drops(text);
      if (drops && !_printer.dropAfter) return;
      if (!_printer.deaf.any(text.startsWith)) _line(line);
      if (drops) return;
      data = data.sublist(end + 2);
    }
    _in.add(data);
  }

  bool _drops(String line) {
    final at = _printer.dropAt;
    if (at == null || !line.startsWith(at)) return false;
    _printer.dropAt = null;
    unawaited(close());
    return true;
  }

  static int _lineEnd(Uint8List data) {
    for (var i = 0; i + 1 < data.length; i++) {
      if (data[i] == 0x0d && data[i + 1] == 0x0a) return i;
    }
    return -1;
  }

  static (int, int, int)? _bitmapSize(Uint8List data) {
    final head = latin1.decode(
      data.sublist(0, data.length < 40 ? data.length : 40),
    );
    final match = RegExp(r'^BITMAP 0,0,(\d+),(\d+),1,').firstMatch(head);
    if (match == null) return null;
    return (match.end, int.parse(match[1]!), int.parse(match[2]!));
  }

  int get _status => _busy ? PrinterStatus.busy.code : _printer.status.code;

  void _line(Uint8List line) {
    final text = latin1.decode(line);
    if (text == '\x1b!?') {
      _answer([_status]);
    } else if (text == '\x1b!o') {
      final block = [_status, 12, ...?_printer.tag];
      while (block.length < 14) {
        block.add(0);
      }
      final crc = P21Protocol.crc16(block);
      _answer([...block, crc >> 8, crc & 0xff]);
    } else if (text == 'BATTERY?') {
      final level = _printer.charging ? 99 : _printer.battery;
      _answer([
        ...ascii.encode('BATTERY '),
        (level ~/ 10) << 4 | level % 10,
        _printer.charging ? 1 : 0,
        0x0d,
        0x0a,
      ]);
    } else if (text == 'CONFIG?') {
      _answer([
        ...ascii.encode('CONFIG '),
        ...[0, 203, 0, 2, 2, 4, 2, 14],
        _printer.autoOff.index,
        _printer.beep ? 1 : 0,
        0x0d,
        0x0a,
      ]);
    } else if (text.startsWith('BEEP ')) {
      _printer.beep = line.last != 0;
    } else if (text.startsWith('TIMER ')) {
      _printer.autoOff = AutoOff.values[line.last];
    } else if (text.startsWith('SIZE ')) {
      _size = text.substring(5);
    } else if (text.startsWith('GAP ')) {
      _gap = text.substring(4);
    } else if (text.startsWith('DENSITY ')) {
      _density = int.parse(text.substring(8));
    } else if (text == 'CLS') {
      _page = null;
    } else if (text.startsWith('PRINT ')) {
      _print(int.parse(text.substring(6)));
    }
  }

  void _print(int copies) {
    final page = _page;
    if (page == null || _printer.status != PrinterStatus.ready) return;
    _printer.prints.add(FakePrint(page, copies, _density, _size, _gap));
    _busy = true;
    Timer(_printer.printTime * copies, () {
      _busy = false;
      _printer.labelsLeft -= copies;
      if (_printer.labelsLeft > 0) return;
      Timer(_printer.emptyDelay, () => _printer.status = PrinterStatus.noPaper);
    });
  }

  void _answer(List<int> bytes) => Timer(_printer.answerDelay, () {
    if (!_out.isClosed) _out.add(Uint8List.fromList(bytes));
  });
}
