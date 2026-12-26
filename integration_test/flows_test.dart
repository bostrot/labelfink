import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/practice_printer.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The whole app on a device: `flutter test integration_test -d <device>`.
/// Never reaches for a real printer.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const known = FoundPrinter(id: 'fake-p21', name: 'P21');

  testWidgets('first start, quick print, restart', (tester) async {
    var app = await Running.start(tester);
    await tap(tester, find.text('Look around first'));
    await until(tester, quickText);
    await tester.enterText(quickText, 'Salt');
    await wait(tester);
    await tap(tester, quickPrint);
    await tap(tester, find.text('Connect printer'));
    await tap(tester, find.text('P21'));
    await tap(tester, find.text('Print 1 label'));
    await until(tester, find.text('Printed'));
    expect(app.printer.prints, hasLength(1));
    expect(app.printer.prints.single.bitmap.inkCount, greaterThan(500));
    await app.stop(tester);

    app = await Running.start(tester, fresh: false);
    expect(find.text('Look around first'), findsNothing);
    await until(tester, find.text('Ready'));
    expect(app.settings.read().printer, known);
    expect(app.store.labels.value.single.title, 'Salt');
    await tap(tester, place(Icons.bookmark_rounded));
    await until(tester, find.text('Salt'));
    expect(app.printer.prints, isEmpty);
    await app.stop(tester);
  });

  testWidgets('design a label, find it again after a restart', (tester) async {
    var app = await Running.start(
      tester,
      settings: (s) => s.copyWith(introDone: true, printer: () => known),
    );
    await tap(tester, find.text('New label'));
    await tap(tester, find.text('Text'));
    await until(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField).last, 'Cinnamon');
    await wait(tester, 2000);
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(tester);
    await tap(tester, find.text('Frame'));
    await wait(tester, 2000);
    await tap(tester, find.text('Print'));
    await until(tester, find.text('Print 1 label'));
    await tap(tester, find.text('Print 1 label'));
    await until(tester, find.text('Printed'));
    expect(app.printer.prints, hasLength(1));
    await app.stop(tester);

    app = await Running.start(tester, fresh: false);
    final label = app.store.labels.value.single;
    expect(label.title, 'Cinnamon');
    expect(label.elements.length, greaterThanOrEqualTo(2));
    expect(label.printedAt, isNotNull);
    await app.stop(tester);
  });

  testWidgets('what can go wrong while printing', (tester) async {
    final app = await Running.start(
      tester,
      settings: (s) => s.copyWith(introDone: true, printer: () => known),
    );
    await until(tester, find.text('Ready'));
    Future<void> print() async {
      await tester.enterText(quickText, 'Salt');
      await wait(tester);
      await tap(tester, quickPrint);
    }

    app.printer.status = PrinterStatus.lidOpen;
    await print();
    await until(tester, find.textContaining('The lid is open'));
    app.printer.status = PrinterStatus.noPaper;
    await wait(tester, 5000);
    await print();
    await until(tester, find.textContaining('No labels'));
    expect(app.printer.prints, isEmpty);

    // The connection breaks after the job went out: never sent twice.
    app.printer
      ..status = PrinterStatus.ready
      ..dropAt = 'PRINT'
      ..dropAfter = true;
    await wait(tester, 5000);
    await print();
    await until(tester, find.textContaining('stopped answering'));
    await wait(tester, 10000);
    expect(app.printer.prints, hasLength(1));
    await app.stop(tester);
  });

  testWidgets('no Bluetooth: design and practise', (tester) async {
    final app = await Running.start(
      tester,
      printer: FakeTransport()..ready = TransportReadiness.unsupported,
    );
    await tap(tester, find.text('Connect printer'));
    await until(tester, find.text('Bluetooth is missing'));
    expect(find.text('Try without a printer'), findsNothing);
    await tester.pageBack();
    await wait(tester);
    await tap(tester, place(Icons.settings_rounded));
    await tap(tester, find.text('Practice printer'));
    await until(tester, find.text('Nothing is printed, this is practice'));
    await tester.pageBack();
    await wait(tester);
    await tap(tester, place(Icons.label_rounded));
    await tester.enterText(quickText, 'Salt');
    await wait(tester);
    await tap(tester, quickPrint);
    await until(tester, find.byType(SnackBar));
    expect(find.text('Printed'), findsNothing);
    await app.stop(tester);

    // It is still there after a restart, without Bluetooth.
    final again = await Running.start(
      tester,
      fresh: false,
      printer: FakeTransport()..ready = TransportReadiness.unsupported,
    );
    await until(tester, find.text('Practice printer'));
    expect(again.settings.read().printer, practicePrinter);
    expect(again.store.labels.value.single.printedAt, isNull);
    await again.stop(tester);
  });

  testWidgets('permission refused, then allowed', (tester) async {
    final app = await Running.start(
      tester,
      printer: FakeTransport()..ready = TransportReadiness.noPermission,
    );
    await tap(tester, find.text('Connect printer'));
    await until(tester, find.text('Bluetooth is not allowed'));
    app.printer.ready = TransportReadiness.bluetoothOff;
    await tap(tester, find.text('Search again'));
    await until(tester, find.text('Bluetooth is off'));
    app.printer.ready = TransportReadiness.ready;
    await tap(tester, find.text('Search again'));
    await tap(tester, find.text('P21'));
    await until(tester, find.text('Ready'));
    await app.stop(tester);
  });

  testWidgets('no printer found, practice, then forget it', (tester) async {
    final app = await Running.start(
      tester,
      printer: FakeTransport(printers: const []),
    );
    await tap(tester, find.text('Connect printer'));
    await tap(tester, find.text('Try without a printer'));
    await until(tester, find.text('Practice printer'));
    await tap(tester, find.text('Practice printer'));
    await tap(tester, find.text('Disconnect'));
    await until(tester, find.text('No printer yet'));
    expect(app.settings.read().printer, isNull);
    await app.stop(tester);
  });
}
