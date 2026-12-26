import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/printer/bluetooth/ble_radio.dart';
import 'package:labelfink/printer/bluetooth/ble_transport.dart';
import 'package:labelfink/printer/bluetooth/universal_ble_radio.dart';
import 'package:labelfink/printer/printer_transport.dart';
import 'package:universal_ble/universal_ble.dart';

/// Answers like the package does on iOS: the first look at the state makes
/// iOS ask the user.
class _IosBluetooth extends UniversalBlePlatform {
  bool allowed = false;
  bool grants = true;
  AvailabilityState hardware = AvailabilityState.poweredOn;
  int questions = 0;

  void _touch() {
    if (allowed || hardware == AvailabilityState.unsupported) return;
    questions++;
    allowed = grants;
  }

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async {
    _touch();
    return allowed || hardware == AvailabilityState.unsupported
        ? hardware
        : AvailabilityState.unauthorized;
  }

  @override
  Future<bool> hasPermissions({bool withAndroidFineLocation = false}) async =>
      allowed;

  @override
  Future<void> requestPermissions({
    bool withAndroidFineLocation = false,
  }) async {
    _touch();
    if (!allowed) throw StateError('unauthorized or unsupported');
  }

  @override
  Future<bool> enableBluetooth() async => throw StateError('not on iOS');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _IosBluetooth bluetooth;
  late BleTransport transport;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    UniversalBle.setInstance(bluetooth = _IosBluetooth());
    transport = BleTransport(UniversalBleRadio());
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('no question before the user looks for the printer', () async {
    expect(await transport.readiness(), TransportReadiness.noPermission);
    expect(bluetooth.questions, 0);
    expect(await transport.readiness(ask: true), TransportReadiness.ready);
    expect(bluetooth.questions, 1);
    expect(await transport.readiness(), TransportReadiness.ready);
  });

  test('refused', () async {
    bluetooth.grants = false;
    expect(
      await transport.readiness(ask: true),
      TransportReadiness.noPermission,
    );
  });

  test('off: iOS lets no app switch it on', () async {
    bluetooth.hardware = AvailabilityState.poweredOff;
    expect(
      await transport.readiness(ask: true),
      TransportReadiness.bluetoothOff,
    );
    bluetooth.hardware = AvailabilityState.poweredOn;
    expect(await transport.readiness(), TransportReadiness.ready);
  });

  test('no Bluetooth, as in the simulator', () async {
    bluetooth.hardware = AvailabilityState.unsupported;
    expect(
      await transport.readiness(ask: true),
      TransportReadiness.unsupported,
    );
  });

  test('an iPhone never gets the picker of old Android versions', () async {
    final BleRadio radio = UniversalBleRadio();
    expect(await radio.usesPicker(), isFalse);
  });
}
