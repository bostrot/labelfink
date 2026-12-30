import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import 'open_print.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<void> copies(WidgetTester tester, TestApp app, int count) async {
    for (var i = 1; i < count; i++) {
      await tap(tester, app, find.byTooltip('More copies'));
    }
  }

  testWidgets('copies with progress, stopped half-way', (tester) async {
    final app = await harness.openPrint(tester);
    await copies(tester, app, 4);
    await tap(tester, app, find.text('Print 4 labels'));
    expect(find.text('Label 1 of 4'), findsOneWidget);
    while (app.printer.prints.length < 2) {
      await app.settle(tester, 1);
    }
    await app.settle(tester, 1);
    expect(find.text('Label 2 of 4'), findsOneWidget);
    await tap(tester, app, find.text('Stop after this label'));
    expect(find.text('Stopping after this label …'), findsOneWidget);
    await app.settle(tester, 60);
    expect(find.text('Stopped'), findsOneWidget);
    expect(find.text('2 of 4 labels printed'), findsOneWidget);
    expect(app.printer.prints, hasLength(2));
    expect(app.store.labels.value, hasLength(1));
    await app.close(tester);
  });

  testWidgets('progress is said by a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await harness.openPrint(tester);
    await copies(tester, app, 2);
    await tap(tester, app, find.text('Print 2 labels'));
    final region = find.ancestor(
      of: find.text('Label 1 of 2'),
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    );
    expect(region, findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await app.settle(tester, 90);
    expect(find.text('Printed'), findsOneWidget);
    handle.dispose();
    await app.close(tester);
  });

  testWidgets('numbered labels', (tester) async {
    final app = await harness.openPrint(tester);
    await copies(tester, app, 3);
    await tap(tester, app, find.byType(Switch));
    expect(find.text('From “Box 1” to “Box 3”'), findsOneWidget);
    expect(
      [
        for (final view in tester.widgetList<LabelView>(find.byType(LabelView)))
          view.label.title,
      ],
      ['Box 1', 'Box 3'],
    );
    await tester.enterText(find.byKey(const ValueKey('first-number')), '9');
    await app.settle(tester, 3);
    expect(find.text('From “Box 9” to “Box 11”'), findsOneWidget);
    await tap(tester, app, find.text('Print 3 labels'));
    await app.settle(tester, 160);
    final prints = app.printer.prints;
    expect(prints, hasLength(3));
    final expected = await tester.runAsync(
      () async => [
        for (final text in ['Box 9', 'Box 10', 'Box 11'])
          (await harness.renderer().render(LabelDocument.text('x', text))).dots,
      ],
    );
    expect([for (final print in prints) print.bitmap.dots], expected);
    // The label itself stays as it was.
    expect(app.store.labels.value.single.title, 'Box');
    await app.close(tester);
  });

  testWidgets('another roll: says so before, prints when told', (tester) async {
    final app = await harness.openPrint(
      tester,
      label: LabelDocument.text(
        'a',
        'Box',
        media: const LabelMedia(widthMm: 14, lengthMm: 30),
      ),
    );
    expect(find.text('Another roll is in the printer'), findsOneWidget);
    expect(find.textContaining('It holds 14 × 40 mm'), findsOneWidget);
    expect(app.printer.prints, isEmpty);
    await tap(tester, app, find.text('Print anyway'));
    await app.settle(tester, 50);
    expect(app.printer.prints, hasLength(1));
    await app.close(tester);
  });

  testWidgets('a roll changed meanwhile stops the job', (tester) async {
    final app = await harness.openPrint(tester);
    app.printer.tag = const [1, 0x12, 3, 0, 3, 1, 0x12, 0x12, 0x15, 30, 15, 14];
    await tap(tester, app, find.text('Print 1 label'));
    await app.settle(tester);
    expect(app.printer.prints, isEmpty);
    expect(find.text('Another roll is in the printer'), findsOneWidget);
    expect(find.text('Print anyway'), findsOneWidget);
    await app.close(tester);
  });

  final l10n = lookupAppL10n(const Locale('en'));
  for (final (status, words) in [
    (PrinterStatus.lidOpen, l10n.printerLidOpen),
    (PrinterStatus.paperError, l10n.printerPaperError),
    (PrinterStatus.noPaper, l10n.printerNoPaper),
    (PrinterStatus.outOfPaper, l10n.printerNoPaper),
    (PrinterStatus.lowBattery, l10n.printerLowBattery),
    (PrinterStatus.noPower, l10n.printerLowBattery),
    (PrinterStatus.overheated, l10n.printerHot),
    (PrinterStatus.unknown, l10n.printerUnknown),
  ]) {
    testWidgets('${status.name} is explained and goes away', (tester) async {
      final app = await harness.openPrint(tester);
      app.printer.status = status;
      await tap(tester, app, find.text('Print 1 label'));
      await app.settle(tester, 4);
      expect(find.text(words), findsOneWidget);
      expect(app.printer.prints, isEmpty);
      app.printer.status = PrinterStatus.ready;
      await app.settle(tester, 30);
      expect(find.text(words), findsNothing);
      expect(app.printer.prints, isEmpty, reason: 'only a tap prints');
      await app.close(tester);
    });
  }

  testWidgets('the connection breaks in the middle', (tester) async {
    final app = await harness.openPrint(tester);
    await copies(tester, app, 3);
    await tap(tester, app, find.text('Print 3 labels'));
    while (app.printer.prints.length < 2) {
      await app.settle(tester, 1);
    }
    await app.printer.link!.close();
    await app.settle(tester, 6);
    expect(find.text('The printer stopped answering'), findsOneWidget);
    expect(find.text('1 of 3 labels printed'), findsOneWidget);
    // Back by itself, the words stay, and nothing is printed again.
    await app.settle(tester, 60);
    expect(find.text('Print 3 labels'), findsOneWidget);
    expect(find.text('The printer stopped answering'), findsOneWidget);
    expect(app.printer.prints, hasLength(2));
    expect(app.store.labels.value, hasLength(1), reason: 'not lost');
    await app.close(tester);
  });

  testWidgets('the known printer comes back by itself', (tester) async {
    final app = await harness.openPrint(
      tester,
      transport: FakeTransport()..away = true,
    );
    expect(find.text('Printer not connected'), findsOneWidget);
    expect(find.textContaining('It connects by itself'), findsOneWidget);
    expect(find.text('Find another printer'), findsOneWidget);
    app.printer.away = false;
    await tap(tester, app, find.text('Connect printer'));
    await app.settle(tester, 6);
    expect(find.text('Print 1 label'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('the last label of the roll is printed', (tester) async {
    final app = await harness.openPrint(
      tester,
      transport: FakeTransport()
        ..labelsLeft = 1
        ..emptyDelay = const Duration(seconds: 1),
    );
    await tap(tester, app, find.text('Print 1 label'));
    await app.settle(tester, 80);
    expect(find.text('Printed'), findsOneWidget);
    expect(find.text('No labels left'), findsOneWidget);
    await app.close(tester);
  });
}
