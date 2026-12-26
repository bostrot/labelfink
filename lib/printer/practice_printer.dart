import 'fake_transport.dart';
import 'printer_transport.dart';

/// A printer that is not there, for people who have none yet. It answers like
/// a P21 and prints nothing; the screens say so wherever it is used. See
/// docs/store.md, "A practice printer".
const practicePrinter = FoundPrinter(
  // Cannot be mistaken for a Bluetooth address or an iOS id.
  id: 'labelfink-practice',
  // Screens show their own word for it, in the app language.
  name: 'Practice printer',
);

bool isPractice(FoundPrinter? printer) => printer == practicePrinter;

/// Keeps the practice printer to itself and passes everything else to [real].
/// A search never finds it: it is offered by name only.
class PracticeTransport implements PrinterTransport {
  PracticeTransport(this.real);

  final PrinterTransport real;

  final PrinterTransport _practice =
      FakeTransport(
          printTime: const Duration(seconds: 2),
          printers: const [practicePrinter],
        )
        // No roll to compare with, and it never runs empty.
        ..tag = null
        ..labelsLeft = 1 << 40;

  @override
  Future<TransportReadiness> readiness({bool ask = false}) =>
      real.readiness(ask: ask);

  @override
  Stream<List<FoundPrinter>> scan({
    Duration timeout = const Duration(seconds: 12),
  }) => real.scan(timeout: timeout);

  @override
  Future<PrinterLink> open(String printerId) => printerId == practicePrinter.id
      ? _practice.open(printerId)
      : real.open(printerId);
}
