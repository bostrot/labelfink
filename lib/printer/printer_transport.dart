import 'package:flutter/foundation.dart';

/// A printer that was seen nearby.
@immutable
class FoundPrinter {
  const FoundPrinter({required this.id, required this.name, this.signal});

  /// Address or system id; only meaningful to the transport that found it.
  final String id;
  final String name;

  /// Signal strength in dBm, if known.
  final int? signal;

  @override
  bool operator ==(Object other) => other is FoundPrinter && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

enum TransportReadiness { ready, bluetoothOff, noPermission, unsupported }

/// Finds printers and opens a byte connection. Knows nothing about labels.
///
/// Real ones live in `lib/printer/bluetooth/`; [FakeTransport] stands in for
/// a printer in tests, on emulators and on this project's build machines.
abstract interface class PrinterTransport {
  /// Whether scanning can start. With [ask], may show the system prompts for
  /// the permission or for switching Bluetooth on.
  Future<TransportReadiness> readiness({bool ask = false});

  /// The printers seen so far, best signal first; ends after [timeout].
  Stream<List<FoundPrinter>> scan({Duration timeout});

  /// Throws [TransportException] when the printer cannot be reached.
  Future<PrinterLink> open(String printerId);
}

/// An open connection.
abstract interface class PrinterLink {
  /// Raw bytes as they arrive, in pieces of any size.
  Stream<Uint8List> get incoming;

  /// Completes when all bytes are handed to the radio. Splitting and pacing
  /// are the transport's job.
  Future<void> write(Uint8List bytes);

  /// Completes when the connection is gone, for whatever reason.
  Future<void> get closed;

  Future<void> close();
}

class TransportException implements Exception {
  const TransportException(this.message);

  /// For the log, not for the user.
  final String message;

  @override
  String toString() => 'TransportException: $message';
}
