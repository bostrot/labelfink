import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/features/first_print/first_print_session.dart';
import 'package:labelfink/features/first_print/test_pattern.dart';
import 'package:labelfink/printer/bluetooth/ble_transport.dart';
import 'package:labelfink/printer/bluetooth/link_details.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:labelfink/printer/printer_transport.dart';

import '../../printer/bluetooth/fake_radio.dart';
import 'report_test.dart' show phone;

void main() {
  late FakeTransport printer;
  late FirstPrintSession session;
  final picture = TestPattern.draw();

  FirstPrintSession over(PrinterTransport transport) => FirstPrintSession(
    transport,
    replyTimeout: const Duration(milliseconds: 100),
    quietTime: const Duration(milliseconds: 5),
    pollInterval: const Duration(milliseconds: 10),
    watchTime: const Duration(milliseconds: 60),
  );

  setUp(() {
    printer = FakeTransport(
      answerDelay: const Duration(milliseconds: 1),
      printTime: const Duration(milliseconds: 20),
    );
    session = over(printer);
  });
  tearDown(() => session.dispose());

  Future<void> connect() => session.connect(printer.printers.first);

  test('connecting asks for everything and prints nothing', () async {
    await connect();
    expect(session.status, PrinterStatus.ready);
    expect(session.battery!.percent, 75);
    expect(session.config!.firmware, '4.2.14');
    expect(session.roll!.media, FirstPrintSession.media);
    expect(session.isBusy, isFalse);
    expect(printer.prints, isEmpty);
  });

  test('each button prints exactly one label', () async {
    await connect();
    await session.printText(picture);
    await session.printPattern();
    await session.printPattern(density: 8);
    await session.printPattern(density: 15);
    await session.printPattern(pacing: BlePacing.small);
    expect(printer.prints.map((p) => p.copies), everyElement(1));
    expect(printer.prints.map((p) => p.density), [12, 12, 8, 15, 12]);
    expect(printer.prints.last.bitmap.dots, picture.dots);
    expect(printer.prints.last.size, '14.0 mm,40.0 mm');
    // Nothing was set on the printer.
    expect((printer.beep, printer.autoOff), (true, AutoOff.minutes30));
    expect(session.report(phone), contains('test pattern in small packets'));
  });

  test('two quick taps are one label', () async {
    await connect();
    await Future.wait([session.printText(picture), session.printPattern()]);
    expect(printer.prints, hasLength(1));
  });

  test('an open lid stops the print and is written down', () async {
    await connect();
    printer.status = PrinterStatus.lidOpen;
    await session.printText(picture);
    expect(printer.prints, isEmpty);
    expect(session.problem, FirstPrintProblem.notReady);
    expect(session.textPrinted, isFalse);
    expect(session.report(phone), contains('< 01'));
  });

  test('another roll: no wrong size or gap is sent', () async {
    printer.tag = const [1, 0x12, 3, 0, 3, 1, 0x12, 0x12, 0x15, 30, 15, 14];
    await connect();
    await session.printPattern();
    expect(printer.prints, isEmpty);
    expect(session.problem, FirstPrintProblem.wrongRoll);
  });

  test('a roll without a tag prints', () async {
    printer.tag = null;
    await connect();
    await session.printPattern();
    expect(printer.prints, hasLength(1));
  });

  test('the empty roll shows up while watching', () async {
    printer.labelsLeft = 1;
    await connect();
    await session.printPattern();
    expect(session.status, PrinterStatus.noPaper);
    expect(session.report(phone), contains('< 04'));
  });

  test('a printer that is away', () async {
    printer.printers = const [];
    await session.connect(const FoundPrinter(id: 'gone', name: 'P21'));
    expect(session.problem, FirstPrintProblem.unreachable);
    expect(session.isBusy, isFalse);
  });

  test('lost while idle', () async {
    await connect();
    await printer.link!.close();
    await Future<void>.delayed(Duration.zero);
    expect(session.isConnected, isFalse);
    expect(session.problem, FirstPrintProblem.lost);
  });

  test('lost while watching: says so, sends nothing again', () async {
    await connect();
    final printing = session.printText(picture);
    while (session.work != FirstPrintWork.watching) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await printer.link!.close();
    await printing;
    expect(session.problem, FirstPrintProblem.lostWhilePrinting);
    expect(session.isBusy, isFalse);
    expect(printer.prints, hasLength(1));
    await connect();
    expect(printer.prints, hasLength(1));
  });

  test('lost in the middle of the job over Bluetooth', () async {
    final radio = FakeRadio();
    final session = over(
      BleTransport(
        radio,
        pacing: const BlePacing(180, Duration(milliseconds: 1)),
      ),
    );
    await session.connect(const FoundPrinter(id: FakeRadio.id, name: 'P21'));
    final before = radio.packets.length;
    radio.onPacket = (count) {
      if (count == before + 5) radio.lose();
    };
    await session.printText(picture);
    expect(session.problem, FirstPrintProblem.lostWhilePrinting);
    expect(session.textPrinted, isFalse);
    expect(radio.packets, hasLength(before + 5));
    expect(session.report(phone), contains('only partly sent; not sent again'));
    session.dispose();
  });
}
