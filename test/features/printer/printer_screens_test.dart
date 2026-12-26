import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<void> tap(WidgetTester tester, TestApp app, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await app.settle(tester, 6);
  }

  void life(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
  const hide = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  const show = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];

  group('home', () {
    testWidgets('the printer comes back by itself', (tester) async {
      final app = await harness.pump(
        tester,
        at: Routes.home,
        transport: FakeTransport()..away = true,
      );
      expect(find.text('Printer not connected'), findsOneWidget);
      app.printer.away = false;
      await app.settle(tester, 200);
      expect(find.text('Ready'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('rests while the app is hidden', (tester) async {
      final app = await harness.pump(
        tester,
        at: Routes.home,
        transport: FakeTransport()..away = true,
      );
      life(tester, hide);
      await tester.pump(const Duration(seconds: 1));
      final tried = app.printer.opened;
      await tester.pump(const Duration(minutes: 3));
      expect(app.printer.opened, tried);
      app.printer.away = false;
      life(tester, show);
      await app.settle(tester, 40);
      expect(find.text('Ready'), findsOneWidget);
      await app.close(tester);
    });
  });

  group('printer', () {
    testWidgets('settings go to the printer', (tester) async {
      final app = await harness.pump(tester, at: Routes.printer);
      await tap(tester, app, find.byType(Switch));
      expect(app.printer.beep, isFalse);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tap(tester, app, find.text('60 min'));
      expect(app.printer.autoOff, AutoOff.minutes60);
      await app.close(tester);
    });

    testWidgets('a setting that is not taken', (tester) async {
      final app = await harness.pump(tester, at: Routes.printer);
      app.printer.deaf.add('BEEP');
      await tap(tester, app, find.byType(Switch));
      expect(find.textContaining('did not take the setting'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await app.close(tester);
    });

    testWidgets('a low battery', (tester) async {
      final app = await harness.pump(
        tester,
        at: Routes.printer,
        transport: FakeTransport()..battery = 9,
      );
      expect(find.text('9%'), findsOneWidget);
      expect(find.text('Plug the printer in.'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('away: connect again or find another', (tester) async {
      final app = await harness.pump(
        tester,
        at: Routes.printer,
        transport: FakeTransport()..away = true,
      );
      await tap(tester, app, find.text('Connect printer'));
      expect(find.textContaining('Could not connect'), findsOneWidget);
      // Until the note at the bottom is gone.
      await app.settle(tester, 60);
      await tap(tester, app, find.text('Find another printer'));
      app.printer.away = false;
      await tap(tester, app, find.text('P22'));
      expect(app.settings.read().printer!.name, 'P22');
      expect(find.text('Ready'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('disconnecting forgets it', (tester) async {
      final app = await harness.pump(tester, at: Routes.home);
      await tap(tester, app, find.text('Ready'));
      await tap(tester, app, find.text('Disconnect'));
      expect(app.settings.read().printer, isNull);
      await app.settle(tester, 100);
      expect(find.text('No printer yet'), findsOneWidget);
      await app.close(tester);
    });
  });

  group('connect', () {
    testWidgets('a printer that does not answer', (tester) async {
      final app = await harness.pump(tester, at: Routes.connect, printer: null);
      app.printer.away = true;
      await tap(tester, app, find.text('P21'));
      expect(find.text('Could not connect'), findsOneWidget);
      expect(app.settings.read().printer, isNull);
      app.printer.away = false;
      await tap(tester, app, find.text('P21'));
      expect(app.settings.read().printer!.name, 'P21');
      expect(find.text('Ready'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('Bluetooth switched on in the settings', (tester) async {
      final app = await harness.pump(
        tester,
        at: Routes.connect,
        printer: null,
        transport: FakeTransport()..ready = TransportReadiness.bluetoothOff,
      );
      expect(find.text('Bluetooth is off'), findsOneWidget);
      life(tester, hide);
      app.printer.ready = TransportReadiness.ready;
      life(tester, show);
      await app.settle(tester, 8);
      expect(find.text('P21'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('marks the printer used last', (tester) async {
      final app = await harness.pump(
        tester,
        at: Routes.connect,
        transport: FakeTransport()..away = true,
      );
      expect(find.text('Used last'), findsOneWidget);
      await app.close(tester);
    });
  });
}
