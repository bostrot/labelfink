import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/printer/bluetooth/ble_transport.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/p21_printer_service.dart';
import 'package:labelfink/printer/printer_service.dart';

import 'bluetooth/fake_radio.dart';

/// What a real P21 answered on 2026-12-25: firmware 4.2.14, a stock roll of
/// 14 x 40 mm, 75 % battery, not plugged in. See docs/protocol.md.
const _recorded = {
  '\x1b!?\r\n': '00',
  '\x1b!o\r\n': '00 0c 01 12 03 00 03 01 12 12 15 28 0f 0e ed 03',
  'BATTERY?\r\n': '42 41 54 54 45 52 59 20 75 00 0d 0a',
  'CONFIG?\r\n': '43 4f 4e 46 49 47 20 00 cb 00 02 02 04 02 0e 02 01 0d 0a',
};

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (final byte in hex.split(' ')) int.parse(byte, radix: 16),
]);

void main() {
  test('the fake printer answers byte for byte like the real one', () async {
    final printer = FakeTransport(answerDelay: Duration.zero);
    final link = await printer.open(printer.printers.first.id);
    for (final MapEntry(key: question, value: answer) in _recorded.entries) {
      final next = link.incoming.first;
      await link.write(Uint8List.fromList(question.codeUnits));
      expect(await next, _bytes(answer), reason: question.trim());
    }
    await link.close();
  });

  testWidgets('a print with the times of the real one', (tester) async {
    final radio = FakeRadio()..mtu = 517;
    final service = P21PrinterService(BleTransport(radio));
    final clock = tester.binding.clock;
    // Sent at 20.1 s, still busy at 23.8, ready at 24.6.
    const busyFor = Duration(seconds: 4);
    DateTime? sent;
    radio.onPacket = (_) {
      final text = String.fromCharCodes(radio.packets.last);
      if (text.endsWith('PRINT 1\r\n')) sent = clock.now();
      final answer = _recorded[text];
      if (answer == null) return;
      final at = sent;
      final busy =
          text == '\x1b!?\r\n' &&
          at != null &&
          clock.now().difference(at) < busyFor;
      Timer(
        Duration(milliseconds: at == null ? 50 : 250),
        () => radio.answer(busy ? [0x20] : _bytes(answer)),
      );
    };

    Future<Duration> time(Future<Object?> work) async {
      final start = clock.now();
      var over = false;
      unawaited(work.whenComplete(() => over = true));
      while (!over && clock.now().difference(start).inSeconds < 60) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(over, isTrue);
      return clock.now().difference(start);
    }

    await time(
      service.connect(const FoundPrinter(id: FakeRadio.id, name: 'P21')),
    );
    final state = service.state.value;
    expect(state.canPrint, isTrue);
    expect(state.media, LabelMedia.standard);
    expect((state.battery!.percent, state.battery!.charging), (75, false));
    final config = state.config!;
    expect((config.firmware, config.hardware), ('4.2.14', '0.2.2'));
    expect(
      (config.dpi, config.autoOff, config.beep),
      (203, AutoOff.minutes30, true),
    );

    radio.packets.clear();
    final job = PrintJob(
      bitmap: MonoBitmap(320, 96),
      media: LabelMedia.standard,
    );
    final took = await time(service.print(job));
    // 1.3 s of sending, 4 s of printing, and no long wait behind them.
    expect(took.inMilliseconds, inInclusiveRange(5000, 6800));
    final sentPackets = radio.packets.where((p) => p.length > 20).toList();
    expect(sentPackets, hasLength(22));
    expect(
      sentPackets.map((p) => p.length).reduce((a, b) => a + b),
      3942,
      reason: 'as long as the recorded job',
    );
    service.dispose();
    await tester.pump(const Duration(minutes: 1));
  });
}
