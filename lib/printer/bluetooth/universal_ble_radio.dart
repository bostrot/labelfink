import 'dart:async';

import 'package:flutter/services.dart';
import 'package:universal_ble/universal_ble.dart';

import '../ios_device.dart';
import '../printer_transport.dart';
import 'ble_radio.dart';
import 'phone.dart';

/// The phone's Bluetooth through `universal_ble`; the device picker of older
/// Android versions through our own DevicePicker.kt.
///
/// iOS hides the address of a device and gives it an id that only this phone
/// knows. A printer kept from another phone has to be found again.
class UniversalBleRadio implements BleRadio {
  UniversalBleRadio();

  static const _picker = MethodChannel('labelfink/device_picker');
  static const _base = '-0000-1000-8000-00805f9b34fb';

  bool? _usesPicker;

  /// The user has seen the question of iOS, now or in the past.
  bool _asked = false;

  @override
  Future<bool> usesPicker() async =>
      _usesPicker ??= (await androidLevel() ?? 31) < 31;

  @override
  Future<RadioState> state() async {
    try {
      // On iOS the first look at Bluetooth asks for the permission. That has to
      // wait until the user wants to print.
      if (onIos && !_asked && !await UniversalBle.hasPermissions()) {
        return RadioState.on;
      }
      return switch (await UniversalBle.getBluetoothAvailabilityState()) {
        AvailabilityState.poweredOn ||
        AvailabilityState.unauthorized => RadioState.on,
        AvailabilityState.poweredOff ||
        AvailabilityState.resetting => RadioState.off,
        // What the package says when the phone has no Bluetooth.
        AvailabilityState.unknown ||
        AvailabilityState.unsupported => RadioState.missing,
      };
    } on Object {
      return RadioState.missing;
    }
  }

  @override
  Future<bool> allowed({required bool ask}) async {
    // Older versions grant Bluetooth at install time, and the package would
    // insist on the location there.
    if (await usesPicker()) return true;
    try {
      if (await UniversalBle.hasPermissions()) return true;
      if (!ask) return false;
      _asked = true;
      try {
        await UniversalBle.requestPermissions();
      } on Object {
        // iOS: refused, or there is no Bluetooth at all. That is no question
        // of permission.
        if (onIos && await state() == RadioState.missing) return true;
        rethrow;
      }
      return await UniversalBle.hasPermissions();
    } on Object {
      return false;
    }
  }

  @override
  Future<void> switchOn() async {
    await UniversalBle.enableBluetooth(timeout: const Duration(minutes: 2));
  }

  @override
  Future<FoundPrinter?> pick() async {
    final found = await _picker.invokeMapMethod<String, String>('pick');
    final id = found?['id'];
    if (id == null) return null;
    return FoundPrinter(id: id, name: found!['name'] ?? '');
  }

  @override
  Stream<FoundPrinter> nearby() {
    StreamSubscription<BleDevice>? results;
    // Ends with its listener.
    // ignore: close_sinks
    late final StreamController<FoundPrinter> out;
    out = StreamController(
      onListen: () async {
        results = UniversalBle.scanStream.listen((device) {
          final name = device.name ?? device.rawName ?? '';
          if (name.isEmpty || out.isClosed) return;
          out.add(
            FoundPrinter(id: device.deviceId, name: name, signal: device.rssi),
          );
        });
        try {
          await UniversalBle.startScan();
        } on Object catch (error, stack) {
          if (!out.isClosed) out.addError(error, stack);
        }
      },
      onCancel: () async {
        await results?.cancel();
        try {
          await UniversalBle.stopScan();
        } on Object {
          // Bluetooth went off: the scan is over anyway.
        }
      },
    );
    return out.stream;
  }

  @override
  Future<void> connect(String id, Duration timeout) =>
      UniversalBle.connect(id, timeout: timeout);

  @override
  Future<void> disconnect(String id) =>
      UniversalBle.disconnect(id, timeout: const Duration(seconds: 5));

  @override
  Stream<void> lost(String id) =>
      UniversalBle.connectionStream(id).where((connected) => !connected);

  @override
  Future<int> requestMtu(String id, int wanted) => UniversalBle.requestMtu(
    id,
    wanted,
    // iOS decides on its own and only knows the size after a look at the
    // services, which this includes there.
    timeout: Duration(seconds: onIos ? 12 : 5),
  );

  @override
  Future<List<RadioService>> services(String id) async => [
    for (final service in await UniversalBle.discoverServices(id))
      RadioService(_short(service.uuid), [
        for (final characteristic in service.characteristics)
          RadioCharacteristic(_short(characteristic.uuid), {
            for (final property in characteristic.properties) property.name,
          }),
      ]),
  ];

  static String _short(String uuid) =>
      uuid.length == 36 && uuid.startsWith('0000') && uuid.endsWith(_base)
      ? uuid.substring(4, 8)
      : uuid;

  @override
  Stream<Uint8List> values(String id, String service, String characteristic) =>
      UniversalBle.characteristicValueStream(
        id,
        characteristic,
        serviceId: service,
      );

  @override
  Future<void> subscribe(
    String id,
    String service,
    String characteristic, {
    required bool indicate,
  }) => indicate
      ? UniversalBle.subscribeIndications(id, service, characteristic)
      : UniversalBle.subscribeNotifications(id, service, characteristic);

  @override
  Future<void> write(
    String id,
    String service,
    String characteristic,
    Uint8List packet,
  ) => UniversalBle.write(
    id,
    service,
    characteristic,
    packet,
    withoutResponse: true,
  );
}
