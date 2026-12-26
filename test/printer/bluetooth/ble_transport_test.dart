import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/printer/bluetooth/ble_radio.dart';
import 'package:labelfink/printer/bluetooth/ble_transport.dart';
import 'package:labelfink/printer/bluetooth/link_details.dart';
import 'package:labelfink/printer/p21_printer_service.dart';
import 'package:labelfink/printer/printer_transport.dart';

import 'fake_radio.dart';

void main() {
  late FakeRadio radio;
  late BleTransport transport;

  setUp(() {
    radio = FakeRadio();
    transport = BleTransport(
      radio,
      pacing: const BlePacing(180, Duration(milliseconds: 1)),
      creditTimeout: const Duration(milliseconds: 40),
    );
  });

  final data = Uint8List.fromList([for (var i = 0; i < 1000; i++) i & 0xff]);
  Future<BleLink> open() async => await transport.open(FakeRadio.id) as BleLink;
  Matcher failsWith(Object message) => throwsA(
    isA<TransportException>().having((e) => e.message, 'message', message),
  );

  group('readiness', () {
    test('all fine', () async {
      expect(await transport.readiness(), TransportReadiness.ready);
    });

    test('a phone without Bluetooth is not asked anything', () async {
      radio
        ..radio = RadioState.missing
        ..permission = false;
      expect(
        await transport.readiness(ask: true),
        TransportReadiness.unsupported,
      );
      expect(radio.asked, 0);
    });

    test('asks for the permission only when told to', () async {
      radio.permission = false;
      expect(await transport.readiness(), TransportReadiness.noPermission);
      expect(radio.asked, 0);
      expect(await transport.readiness(ask: true), TransportReadiness.ready);
      radio
        ..permission = false
        ..grants = false;
      expect(
        await transport.readiness(ask: true),
        TransportReadiness.noPermission,
      );
    });

    test('iOS says how Bluetooth is only after the permission', () async {
      radio
        ..permission = false
        ..switchesOn = false
        ..afterAsking = RadioState.off;
      expect(
        await transport.readiness(ask: true),
        TransportReadiness.bluetoothOff,
      );
      radio
        ..permission = false
        ..radio = RadioState.on
        ..afterAsking = RadioState.missing;
      expect(
        await transport.readiness(ask: true),
        TransportReadiness.unsupported,
      );
    });

    test('Bluetooth off', () async {
      radio
        ..radio = RadioState.off
        ..switchesOn = false;
      expect(await transport.readiness(), TransportReadiness.bluetoothOff);
      expect(
        await transport.readiness(ask: true),
        TransportReadiness.bluetoothOff,
      );
      radio.switchesOn = true;
      expect(await transport.readiness(ask: true), TransportReadiness.ready);
    });
  });

  group('scan', () {
    test('only P21 and P22, the closest first', () async {
      final lists = <List<FoundPrinter>>[];
      final done = transport
          .scan(timeout: const Duration(milliseconds: 60))
          .forEach(lists.add);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      radio.air
        ..add(const FoundPrinter(id: '1', name: 'TV P21', signal: -20))
        ..add(const FoundPrinter(id: '2', name: 'P22_0815', signal: -70))
        ..add(const FoundPrinter(id: '3', name: 'P21', signal: -50))
        ..add(const FoundPrinter(id: '2', name: 'P22_0815', signal: -40));
      await done;
      expect(
        [for (final list in lists) list.map((p) => p.id).join()],
        ['2', '32', '23'],
      );
      expect(radio.air.hasListener, isFalse);
    });

    test('stops when nobody listens any more', () async {
      final scan = transport.scan().listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(radio.air.hasListener, isTrue);
      await scan.cancel();
      expect(radio.air.hasListener, isFalse);
    });

    test('before Android 12 the system picker finds the printer', () async {
      radio.oldAndroid = true;
      expect(await transport.scan().toList(), isEmpty);
      radio.picked = const FoundPrinter(id: FakeRadio.id, name: 'P21');
      expect((await transport.scan().toList()).single.single, radio.picked);
      expect(radio.air.hasListener, isFalse);
    });
  });

  test('opening listens to answers and credits', () async {
    final link = await open();
    expect(radio.subscribed, ['ff03', 'ff01']);
    expect(link.mtu, 517);
    expect(link.services[1], contains('ff02 (writeWithoutResponse)'));
  });

  test('answers arrive in the pieces they came in', () async {
    final link = await open();
    final got = <List<int>>[];
    link.incoming.listen(got.add);
    radio
      ..answer([0x42, 0x41])
      ..answer([0x54]);
    await Future<void>.delayed(Duration.zero);
    expect(got, [
      [0x42, 0x41],
      [0x54],
    ]);
  });

  test('the service understands split answers over this link', () async {
    final service = P21PrinterService(
      transport,
      replyTimeout: const Duration(milliseconds: 100),
    );
    const answers = {
      '\x1b!?\r\n': '00',
      '\x1b!o\r\n': '000c0112030003 01121215280f0eed03',
      'BATTERY?\r\n': '42415454455259 2075000d0a',
      'CONFIG?\r\n': '434f4e46494720 00cb00020204020e02010d0a',
    };
    radio.onPacket = (_) {
      final text = String.fromCharCodes(radio.packets.last);
      for (final part in answers[text]!.split(' ')) {
        scheduleMicrotask(
          () => radio.answer([
            for (var i = 0; i < part.length; i += 2)
              int.parse(part.substring(i, i + 2), radix: 16),
          ]),
        );
      }
    };
    await service.connect(const FoundPrinter(id: FakeRadio.id, name: 'P21'));
    final state = service.state.value;
    expect(state.canPrint, isTrue);
    expect(state.battery!.percent, 75);
    expect(state.config!.firmware, '4.2.14');
    service.dispose();
  });

  group('packets', () {
    test('follow the setting', () async {
      final link = await open();
      await link.write(data);
      expect(radio.packets.map((p) => p.length), [
        180,
        180,
        180,
        180,
        180,
        100,
      ]);
      expect(radio.received, data);
      radio.packets.clear();
      link.pacing = const BlePacing(20, Duration.zero);
      await link.write(data);
      expect(radio.packets, hasLength(50));
      expect(radio.received, data);
    });

    test('fit into a small MTU', () async {
      radio.mtu = 23;
      final link = await open();
      await link.write(data);
      expect(radio.packets.first, hasLength(20));
      expect(radio.received, data);
    });

    test('small ones get the short pause', () async {
      Future<int> time(int mtu) async {
        radio.mtu = mtu;
        final link = await BleTransport(radio).open(FakeRadio.id);
        final clock = Stopwatch()..start();
        await link.write(data.sublist(0, 200));
        return clock.elapsedMilliseconds;
      }

      // Ten packets; with the usual 60 ms it would be 540.
      expect(await time(23), inInclusiveRange(9 * 12, 500));
      // Two packets.
      expect(await time(517), greaterThanOrEqualTo(60));
    });

    test('fit into the smallest MTU when nobody answers', () async {
      radio.mtuFails = true;
      final link = await open();
      expect(link.mtu, 23);
      await link.write(data);
      expect(radio.packets.first, hasLength(20));
    });

    test('two writes do not mix', () async {
      final link = await open();
      await Future.wait([link.write(data), link.write(data)]);
      expect(radio.received, [...data, ...data]);
    });
  });

  group('credits', () {
    test('are obeyed, and so is the packet size', () async {
      final link = await open();
      radio
        ..credit([2, 127, 0])
        ..credit([1, 3]);
      final writing = link.write(data);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(radio.packets.map((p) => p.length), [127, 127, 127]);
      radio.credit([1, 7]);
      await writing;
      expect(radio.received, data);
      expect(
        link.notes.map((n) => n.text),
        contains('ff03: 01 03 (3 credits)'),
      );
    });

    test('that stop coming do not hold up the job for ever', () async {
      final link = await open();
      radio.credit([1, 2]);
      await link.write(data);
      expect(radio.received, data);
      expect(
        link.notes.map((n) => n.text),
        contains('no new credits, going on without them'),
      );
    });
  });

  group('trouble', () {
    test('a second try to connect', () async {
      radio.failingConnects = 1;
      await open();
      expect(radio.connects, 2);
    });

    test('no printer: the message holds no address', () async {
      radio.failingConnects = 2;
      await expectLater(open(), failsWith('could not connect'));
      expect(radio.connects, 2);
    });

    test('something else called P21', () async {
      radio.offered = radio.offered.sublist(0, 1);
      await expectLater(
        open(),
        failsWith(contains('1800: 2a00 (read, write)')),
      );
      expect(radio.disconnects, 1);
    });

    test('connection lost between two packets', () async {
      final link = await open();
      radio.onPacket = (count) {
        if (count == 2) radio.lose();
      };
      await expectLater(link.write(data), failsWith('connection lost'));
      expect(radio.packets, hasLength(2));
      await link.closed;
      await expectLater(link.write(data), failsWith('connection lost'));
      expect(radio.packets, hasLength(2));
    });

    test('connection lost while waiting for credits', () async {
      final link = await open();
      radio
        ..credit([1, 1])
        ..onPacket = (_) => Timer(const Duration(milliseconds: 5), radio.lose);
      await expectLater(link.write(data), failsWith('connection lost'));
      expect(radio.packets, hasLength(1));
    });

    test('a refused packet ends the job and is not sent again', () async {
      final link = await open();
      radio.refuseAt = 3;
      await expectLater(link.write(data), failsWith('write failed'));
      expect(radio.packets, hasLength(2));
    });

    test('a new connection ends the old one, not the other way', () async {
      final old = await open();
      final link = await open();
      await old.closed;
      expect(radio.disconnects, 1);
      await old.close();
      expect(radio.disconnects, 1);
      await link.write(data);
      expect(radio.received, data);
    });

    test('closing', () async {
      final link = await open();
      await link.close();
      await link.closed;
      expect(radio.disconnects, 1);
    });
  });
}
