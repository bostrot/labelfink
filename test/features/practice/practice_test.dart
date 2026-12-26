import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/practice_printer.dart';
import 'package:labelfink/printer/printer_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

/// A phone with no printer around, wired the way the app is.
class _NoPrinter extends FakeTransport {
  _NoPrinter() : super(printers: const []);

  late final _all = PracticeTransport(FakeTransport(printers: const []));

  @override
  Future<PrinterLink> open(String printerId) => _all.open(printerId);
}

const _nothing = 'Nothing is printed, this is practice';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<void> tap(WidgetTester tester, TestApp app, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await app.settle(tester, 8);
  }

  test('a search never finds it, everything else goes to Bluetooth', () async {
    final real = FakeTransport(answerDelay: Duration.zero);
    final transport = PracticeTransport(real);
    final found = await transport.scan().last;
    expect(found, isNot(contains(practicePrinter)));
    await (await transport.open('fake-p21')).close();
    expect(real.opened, 1);
    await (await transport.open(practicePrinter.id)).close();
    expect(real.opened, 1);
  });

  testWidgets('offered when nothing is found, never says Printed', (
    tester,
  ) async {
    final app = await harness.pump(
      tester,
      at: Routes.connect,
      printer: null,
      transport: _NoPrinter(),
    );
    await app.until(tester, find.text('Try without a printer'));
    await tap(tester, app, find.text('Try without a printer'));
    expect(app.settings.read().printer, practicePrinter);

    // The connect screen left for home.
    expect(find.text('Practice printer'), findsOneWidget);
    expect(find.text('75%'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('quick-text')), 'Salt');
    await app.settle(tester, 4);
    await tap(tester, app, find.byKey(const ValueKey('quick-print')));
    await app.until(tester, find.text(_nothing));
    expect(find.text('Printed'), findsNothing);
    expect(app.store.labels.value.single.printedAt, isNull);
    await app.close(tester);
  });

  testWidgets('not offered while a printer is there', (tester) async {
    final app = await harness.pump(tester, at: Routes.connect, printer: null);
    await app.settle(tester, 40);
    expect(find.text('P21'), findsOneWidget);
    expect(find.text('Try without a printer'), findsNothing);
    await app.close(tester);
  });

  testWidgets('from the settings, and the print screen says so', (
    tester,
  ) async {
    final app = await harness.pump(
      tester,
      at: Routes.settings,
      printer: null,
      transport: _NoPrinter()..ready = TransportReadiness.bluetoothOff,
    );
    await tap(tester, app, find.text('Practice printer'));
    expect(find.text(_nothing), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the print screen', (tester) async {
    final app = await harness.pump(
      tester,
      at: Routes.print,
      printer: practicePrinter,
      transport: _NoPrinter()..ready = TransportReadiness.bluetoothOff,
    );
    await app.until(tester, find.text(_nothing));
    await tap(tester, app, find.text('Print 1 label'));
    await app.settle(tester, 40);
    expect(find.text('Printed'), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    await app.close(tester);
  });

  for (final language in ['de', 'ar', 'hi', 'fr']) {
    testWidgets('fits with large letters: $language', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final path in [Routes.connect, Routes.print, Routes.printer]) {
        final app = await harness.pump(
          tester,
          at: path,
          language: language,
          size: const Size(360, 640),
          printer: path == Routes.connect ? null : practicePrinter,
          transport: _NoPrinter(),
        );
        await app.settle(tester, 40);
        expect(tester.takeException(), isNull, reason: path);
        await app.close(tester);
      }
    });
  }
}
