import 'dart:async';
import 'dart:typed_data';

import 'package:labelfink/printer/bluetooth/ble_radio.dart';
import 'package:labelfink/printer/printer_transport.dart';

// The streams live as long as the test.
// ignore_for_file: close_sinks

/// A phone's Bluetooth with one printer next to it, for the tests.
class FakeRadio implements BleRadio {
  static const id = 'aa:bb:cc:dd:ee:0f';

  RadioState radio = RadioState.on;
  bool permission = true;
  bool grants = true;
  bool switchesOn = true;
  bool oldAndroid = false;

  /// iOS: what [radio] is once the permission is there; before, it says on.
  RadioState? afterAsking;
  FoundPrinter? picked;
  int asked = 0;

  int mtu = 517;
  bool mtuFails = false;
  int failingConnects = 0;
  int connects = 0;
  int disconnects = 0;

  /// Throws at this packet, counted from 1.
  int? refuseAt;

  /// Called after each packet the printer got.
  void Function(int count)? onPacket;

  final List<Uint8List> packets = [];
  final List<String> subscribed = [];
  final StreamController<FoundPrinter> air = StreamController.broadcast();
  final StreamController<void> _lost = StreamController.broadcast(sync: true);
  final Map<String, StreamController<Uint8List>> _values = {
    'ff01': StreamController.broadcast(sync: true),
    'ff03': StreamController.broadcast(sync: true),
  };

  /// As a real P21 with firmware 4.2.14 lists them.
  List<RadioService> offered = const [
    RadioService('1800', [
      RadioCharacteristic('2a00', {'read', 'write'}),
    ]),
    RadioService('ff00', [
      RadioCharacteristic('ff02', {'writeWithoutResponse'}),
      RadioCharacteristic('ff01', {'notify'}),
      RadioCharacteristic('ff04', {'writeWithoutResponse'}),
      RadioCharacteristic('ff03', {'notify'}),
      RadioCharacteristic('ff05', {'indicate'}),
      RadioCharacteristic('ff10', {'read', 'write'}),
    ]),
    RadioService('ae3a', [
      RadioCharacteristic('ae3b', {'writeWithoutResponse'}),
      RadioCharacteristic('ae3c', {'notify'}),
    ]),
    RadioService('ae00', [
      RadioCharacteristic('ae01', {'writeWithoutResponse'}),
      RadioCharacteristic('ae02', {'notify'}),
    ]),
  ];

  List<int> get received => [for (final packet in packets) ...packet];

  void answer(List<int> bytes) =>
      _values['ff01']!.add(Uint8List.fromList(bytes));

  void credit(List<int> bytes) =>
      _values['ff03']!.add(Uint8List.fromList(bytes));

  void lose() => _lost.add(null);

  @override
  Future<RadioState> state() async => radio;

  @override
  Future<bool> allowed({required bool ask}) async {
    if (ask && !permission) {
      asked++;
      permission = grants;
      radio = afterAsking ?? radio;
    }
    return permission;
  }

  @override
  Future<void> switchOn() async {
    if (!switchesOn) throw StateError('user said no');
    radio = RadioState.on;
  }

  @override
  Future<bool> usesPicker() async => oldAndroid;

  @override
  Future<FoundPrinter?> pick() async => picked;

  @override
  Stream<FoundPrinter> nearby() => air.stream;

  @override
  Future<void> connect(String id, Duration timeout) async {
    connects++;
    if (failingConnects-- > 0) throw StateError('no link to $id');
  }

  @override
  Future<void> disconnect(String id) async {
    disconnects++;
  }

  @override
  Stream<void> lost(String id) => _lost.stream;

  @override
  Future<int> requestMtu(String id, int wanted) async {
    if (mtuFails) throw StateError('no MTU for $id');
    return mtu;
  }

  @override
  Future<List<RadioService>> services(String id) async => offered;

  @override
  Stream<Uint8List> values(String id, String service, String characteristic) =>
      _values[characteristic]!.stream;

  @override
  Future<void> subscribe(
    String id,
    String service,
    String characteristic, {
    required bool indicate,
  }) async => subscribed.add(characteristic);

  @override
  Future<void> write(
    String id,
    String service,
    String characteristic,
    Uint8List packet,
  ) async {
    if (packets.length + 1 == refuseAt) throw StateError('refused by $id');
    packets.add(Uint8List.fromList(packet));
    onPacket?.call(packets.length);
  }
}
