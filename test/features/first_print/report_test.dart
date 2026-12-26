import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/features/first_print/first_print_report.dart';
import 'package:labelfink/features/first_print/first_print_session.dart';
import 'package:labelfink/features/first_print/test_pattern.dart';
import 'package:labelfink/printer/bluetooth/ble_transport.dart';
import 'package:labelfink/printer/printer_transport.dart';

import '../../printer/bluetooth/fake_radio.dart';

/// Anything that looks like a Bluetooth address, a clock time or a date.
final suspicious = RegExp(
  r'([0-9a-f]{2}[:-]){5}[0-9a-f]{2}'
  r'|\b\d{1,2}:\d{2}(:\d{2})?\b'
  r'|\b20\d{2}-\d{2}-\d{2}\b',
  caseSensitive: false,
);

const phone = PhoneFacts(
  app: '0.1.0+1',
  system: 'Android: 15 (API 35)',
  model: 'Test',
);

void main() {
  test('the check itself finds what it should', () {
    expect('x AA:BB:CC:DD:EE:0F', matches(suspicious));
    expect('x aa-bb-cc-dd-ee-0f', matches(suspicious));
    expect('at 12:45', matches(suspicious));
    expect('+  1.234  < 00 0c 01 12', isNot(matches(suspicious)));
  });

  test('the name loses its ending', () {
    expect(FirstPrintReport.printerName('P21'), 'P21');
    expect(FirstPrintReport.printerName('P21_0F3A'), 'P21 + 5 more characters');
    expect(FirstPrintReport.printerName('Kitchen of Ada'), 'another name');
  });

  test('addresses go, in whatever form they came', () {
    const id = 'AA:BB:CC:DD:EE:0F';
    for (final text in [
      id,
      id.toLowerCase(),
      '11-22-33-44-55-66',
      'aabbccddee0f',
      'aa bb cc dd ee 0f',
      '0f ee dd cc bb aa',
      FirstPrintReport.hex('AABBCCDDEE0F'.codeUnits),
      FirstPrintReport.hex(id.codeUnits),
      'P21_EE0F',
      FirstPrintReport.hex('EE0F'.codeUnits),
    ]) {
      expect(
        FirstPrintReport.clean(
          'a $text b',
          deviceId: id,
          printerName: 'P21_EE0F',
        ),
        'a [hidden] b',
        reason: text,
      );
    }
  });

  test('a report of a whole visit over Bluetooth', () async {
    final radio = FakeRadio();
    // This printer puts its address and name into every answer.
    radio.onPacket = (_) => radio.answer([
      0x00,
      ...[0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0x0f],
      ...'P21_EE0F'.codeUnits,
    ]);
    final session = FirstPrintSession(
      BleTransport(radio),
      replyTimeout: const Duration(milliseconds: 60),
      quietTime: Duration.zero,
      pollInterval: const Duration(milliseconds: 10),
      watchTime: const Duration(milliseconds: 50),
    );
    const printer = FoundPrinter(id: FakeRadio.id, name: 'P21_EE0F');
    await session.connect(printer);
    radio.credit([1, 200]);
    await session.printText(TestPattern.draw());
    expect(session.textPrinted, isTrue);
    session.answer(FirstPrintQuestion.lastNumber, 1);
    radio.lose();
    // What Bluetooth itself says about a failure can hold the address too.
    radio.failingConnects = 2;
    await session.connect(printer);
    expect(session.problem, FirstPrintProblem.unreachable);

    final report = session.report(phone);
    expect(report, isNot(matches(suspicious)));
    expect(report.toLowerCase(), isNot(contains('ee0f')));
    expect(report, isNot(contains('ee 0f')));
    expect(report, isNot(contains(FirstPrintSession.greeting)));
    for (final part in [
      'App: 0.1.0+1',
      'Android: 15 (API 35)',
      'Printer: P21 + 5 more characters',
      'MTU: 517',
      'ff02 (writeWithoutResponse)',
      'ff03: 01 c8 (200 credits)',
      '> status (ESC ! ?)',
      '> roll (ESC ! o)',
      '> BATTERY?',
      '> CONFIG?',
      'DENSITY 12, CLS, BITMAP 12 x 320, PRINT 1',
      'Last number to be read: 35',
      'Darkness: not answered',
      'connection lost',
      'could not connect: could not connect',
      '< 00 [hidden]',
    ]) {
      expect(report, contains(part));
    }
    session.dispose();
  });
}
