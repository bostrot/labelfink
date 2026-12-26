import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/printer/printer_service.dart';

import '../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final field = find.byKey(const ValueKey('quick-text'));
  final print = find.byKey(const ValueKey('quick-print'));

  testWidgets('two taps and some letters print a label', (tester) async {
    final app = await harness.pump(tester, at: Routes.home);
    await tester.tap(field);
    await tester.enterText(field, 'Salt');
    await app.settle(tester, 3);
    await tester.tap(print);
    await app.settle(tester, 50);
    expect(app.printer.prints, hasLength(1));
    expect(app.printer.prints.single.bitmap.inkCount, greaterThan(500));
    expect(find.text('Printed'), findsOneWidget);
    expect(app.store.labels.value.single.title, 'Salt');
    await app.close(tester);
  });

  testWidgets('an open lid is explained', (tester) async {
    final app = await harness.pump(tester, at: Routes.home);
    app.printer.status = PrinterStatus.lidOpen;
    await tester.enterText(field, 'Salt');
    await app.settle(tester, 3);
    await tester.tap(print);
    await app.settle(tester, 8);
    expect(find.textContaining('The lid is open'), findsWidgets);
    expect(app.printer.prints, isEmpty);
    await app.close(tester);
  });

  testWidgets('without a printer it leads to one', (tester) async {
    final app = await harness.pump(tester, at: Routes.home, printer: null);
    await tester.enterText(field, 'Salt');
    await app.settle(tester, 3);
    await tester.tap(print);
    await app.settle(tester, 8);
    await tester.tap(find.text('Connect printer'));
    await app.settle(tester, 8);
    await tester.tap(find.text('P21'));
    await app.settle(tester, 8);
    expect(find.text('Print 1 label'), findsOneWidget);
    expect(app.settings.read().printer!.name, 'P21');
    await tester.tap(find.text('Print 1 label'));
    await app.settle(tester, 50);
    expect(app.printer.prints, hasLength(1));
    await app.close(tester);
  });
}
