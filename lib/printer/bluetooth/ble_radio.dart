import 'dart:typed_data';

import '../printer_transport.dart';

enum RadioState { on, off, missing }

class RadioCharacteristic {
  const RadioCharacteristic(this.uuid, this.properties);

  /// Short form (`ff02`) where there is one.
  final String uuid;

  /// `notify`, `writeWithoutResponse` and so on.
  final Set<String> properties;
}

class RadioService {
  const RadioService(this.uuid, this.characteristics);

  final String uuid;
  final List<RadioCharacteristic> characteristics;
}

/// The few things the transport wants from the phone's Bluetooth. Thin on
/// purpose: everything worth testing is in `BleTransport`.
///
/// Every call may throw; the message can hold an address, so it never goes
/// into a log.
abstract interface class BleRadio {
  Future<RadioState> state();

  /// Whether the app may look for and talk to devices. With [ask], shows the
  /// system's question.
  Future<bool> allowed({required bool ask});

  /// Asks the user to switch Bluetooth on; returns when they decided.
  Future<void> switchOn();

  /// True before Android 12, where scanning would need the location.
  Future<bool> usesPicker();

  /// The system's own device picker. Null when the user closed it.
  Future<FoundPrinter?> pick();

  /// Everything nearby with a name, for as long as somebody listens.
  Stream<FoundPrinter> nearby();

  Future<void> connect(String id, Duration timeout);

  Future<void> disconnect(String id);

  /// One event for each time the connection ends.
  Stream<void> lost(String id);

  /// Returns what was agreed on.
  Future<int> requestMtu(String id, int wanted);

  Future<List<RadioService>> services(String id);

  Stream<Uint8List> values(String id, String service, String characteristic);

  Future<void> subscribe(
    String id,
    String service,
    String characteristic, {
    required bool indicate,
  });

  /// Without response. Completes when the phone takes the next packet.
  Future<void> write(
    String id,
    String service,
    String characteristic,
    Uint8List packet,
  );
}
