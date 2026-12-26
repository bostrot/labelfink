import 'package:flutter/foundation.dart';

import 'bluetooth/ble_transport.dart';
import 'bluetooth/universal_ble_radio.dart';
import 'fake_transport.dart';
import 'practice_printer.dart';
import 'printer_transport.dart';

/// `--dart-define=FAKE_PRINTER=false` reaches for a real printer in a debug
/// build; `true` puts the fake one into a release build.
const _fake = bool.fromEnvironment('FAKE_PRINTER', defaultValue: !kReleaseMode);

/// The one place that decides how the app reaches a printer.
PrinterTransport createTransport() => PracticeTransport(
  _fake ? FakeTransport() : BleTransport(UniversalBleRadio()),
);
