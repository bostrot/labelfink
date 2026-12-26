import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/features/first_print/first_print_screen.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:labelfink/printer/printer_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import 'report_test.dart' show suspicious;
import 'support.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  testWidgets('all four steps and the report', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final app = await openFirstPrint(harness, tester);
    await tapOn(tester, app, find.byKey(const ValueKey('search')));
    await tapOn(tester, app, find.text('P21'));
    await app.settle(tester, 20);
    expect(find.text('Firmware 4.2.14'), findsOneWidget);
    expect(app.printer.prints, isEmpty);

    await tapOn(tester, app, find.byKey(const ValueKey('print-text')));
    await app.settle(tester);
    expect(find.textContaining('Listening to the printer'), findsOneWidget);
    expect(app.printer.prints, hasLength(1));
    await tester.pump(const Duration(seconds: 12));
    await app.settle(tester);

    expect(find.text('Print 1 label, darkness 8'), findsNothing);
    await tapOn(tester, app, find.byKey(const ValueKey('print-pattern')));
    await tester.pump(const Duration(seconds: 12));
    await app.settle(tester);
    expect(app.printer.prints, hasLength(2));

    await tapOn(tester, app, find.byType(Switch));
    await tapOn(tester, app, find.text('Print 1 label, darkness 8'));
    await tester.pump(const Duration(seconds: 12));
    await app.settle(tester);
    expect(app.printer.prints, hasLength(3));
    expect(app.printer.prints.last.density, 8);

    await tapOn(tester, app, find.byKey(const ValueKey('cameOut-0')));
    await tapOn(tester, app, find.byKey(const ValueKey('lastNumber-1')));
    await tapOn(tester, app, find.text('Show report'));
    final shown = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    expect(shown, contains('Both labels came out: both'));
    expect(shown, contains('Last number to be read: 35'));
    expect(shown, isNot(matches(suspicious)));
    expect(copied, isNull);
    await tester.tap(find.text('Copy'));
    await app.settle(tester);
    expect(copied, shown);
    await app.close(tester);
  });

  testWidgets('gives the printer back when closed', (tester) async {
    final app = await openFirstPrint(harness, tester);
    final first = app.printer.link;
    await tapOn(tester, app, find.byKey(const ValueKey('search')));
    await tapOn(tester, app, find.text('P21'));
    await app.settle(tester, 20);
    final second = app.printer.link;
    expect(second, isNot(same(first)));
    // Away and back, for example to take a photo of the label.
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await app.settle(tester, 30);
    }
    expect(app.printer.link, same(second));
    await tester.pageBack();
    await app.settle(tester, 20);
    expect(find.byType(FirstPrintScreen), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await app.settle(tester, 20);
    expect(app.printer.link, isNot(same(second)));
    await app.close(tester);
  });

  testWidgets('no Bluetooth: says so and offers no print', (tester) async {
    final app = await openFirstPrint(
      harness,
      tester,
      printer: FakeTransport()..ready = TransportReadiness.unsupported,
    );
    await tapOn(tester, app, find.byKey(const ValueKey('search')));
    expect(find.text('Bluetooth is missing'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('print-text')),
      warnIfMissed: false,
    );
    await app.settle(tester);
    expect(app.printer.prints, isEmpty);
    await tapOn(tester, app, find.text('Show report'));
    expect(
      find.textContaining('search: Bluetooth unsupported'),
      findsOneWidget,
    );
    await app.close(tester);
  });

  testWidgets('nothing found is in the report too', (tester) async {
    final app = await openFirstPrint(
      harness,
      tester,
      printer: FakeTransport(printers: const []),
    );
    await tapOn(tester, app, find.byKey(const ValueKey('search')));
    expect(find.text('No printer found'), findsOneWidget);
    await tapOn(tester, app, find.text('Show report'));
    expect(find.textContaining('search over: 0 found'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a lost connection is told at the bottom', (tester) async {
    final app = await openFirstPrint(harness, tester);
    await tapOn(tester, app, find.byKey(const ValueKey('search')));
    await tapOn(tester, app, find.text('P21'));
    await app.settle(tester, 20);
    await app.printer.link!.close();
    await app.settle(tester);
    expect(find.text('The connection broke'), findsOneWidget);
    // At the bottom, and the steps stay in sight.
    expect(
      tester.getTopLeft(find.text('The connection broke')).dy,
      greaterThan(700),
    );
    expect(tester.getSize(find.byType(ListView).last).height, greaterThan(500));
    await app.close(tester);
  });

  testWidgets('buttons are large enough and have names', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await openFirstPrint(harness, tester);
    for (var page = 0; page < 5; page++) {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.drag(
        find
            .descendant(
              of: find.byType(FirstPrintScreen),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -400),
      );
      await app.settle(tester, 3);
    }
    await app.close(tester);
    handle.dispose();
  });
}
