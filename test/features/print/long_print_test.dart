import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/providers.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:labelfink/printer/practice_printer.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:labelfink/printer/screen_light.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import 'open_print.dart';

const _ios = TargetPlatformVariant({TargetPlatform.iOS});
const _both = TargetPlatformVariant({
  TargetPlatform.iOS,
  TargetPlatform.android,
});

/// Many labels: nothing cuts them off, and what is missing can be printed.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final light = <Object?>[];
  setUp(() {
    light.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ScreenLight.channel, (call) async {
          light.add(call.arguments);
          return null;
        });
  });

  Future<TestApp> start(
    WidgetTester tester,
    int count, {
    bool numbered = false,
    LabelDocument? label,
    FoundPrinter? printer = const FoundPrinter(id: 'fake-p21', name: 'P21'),
  }) async {
    final app = await harness.openPrint(tester, label: label, printer: printer);
    for (var i = 1; i < count; i++) {
      await tap(tester, app, find.byTooltip('More copies'), 1);
    }
    if (numbered) await tap(tester, app, find.byType(Switch));
    await tap(tester, app, find.byIcon(Icons.print_rounded).last);
    if (count > 1) await app.until(tester, find.text('Label 1 of $count'));
    return app;
  }

  Future<void> untilPrinted(WidgetTester tester, TestApp app, int count) async {
    for (var i = 0; i < 2000 && app.printer.prints.length < count; i++) {
      await app.settle(tester, 1);
    }
    expect(app.printer.prints, hasLength(count));
  }

  Future<void> expectTexts(
    WidgetTester tester,
    TestApp app,
    List<String> texts,
  ) async {
    final expected = await tester.runAsync(
      () async => [
        for (final text in texts)
          (await harness.renderer().render(LabelDocument.text('x', text))).dots,
      ],
    );
    expect([for (final p in app.printer.prints) p.bitmap.dots], expected);
  }

  Future<void> back(WidgetTester tester, TestApp app) async {
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    expect(find.byKey(const ValueKey('quick-text')), findsOneWidget);
  }

  group('the screen stays on', () {
    testWidgets('while a job prints', variant: _both, (tester) async {
      final app = await start(tester, 2);
      expect(light, [true]);
      await app.settle(tester, 120);
      expect(app.printer.prints, hasLength(2));
      expect(light, [true, false]);
      await app.close(tester);
    });

    testWidgets('until an error', variant: _both, (tester) async {
      final app = await start(tester, 3);
      await untilPrinted(tester, app, 2);
      expect(light, [true]);
      await app.printer.link!.close();
      await app.settle(tester, 6);
      expect(light, [true, false]);
      await app.close(tester);
    });

    testWidgets('until it was stopped', variant: _both, (tester) async {
      final app = await start(tester, 3);
      await tap(tester, app, find.text('Stop after this label'));
      await app.settle(tester, 60);
      expect(app.printer.prints, hasLength(1));
      expect(light, [true, false]);
      await app.close(tester);
    });
  });

  group('the rest', () {
    testWidgets('after an open lid, with the next number', (tester) async {
      final app = await start(tester, 4, numbered: true);
      final state = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).last),
      ).read(printerServiceProvider).state;
      // Opened between two labels.
      void open() {
        if (state.value.progress?.done == 2) {
          app.printer.status = PrinterStatus.lidOpen;
        }
      }

      state.addListener(open);
      await app.until(tester, find.text('The lid is open'));
      state.removeListener(open);
      expect(app.printer.prints, hasLength(2));
      app.printer.status = PrinterStatus.ready;
      await app.settle(tester, 40);
      expect(find.text('Did “Box 2” come out?'), findsOneWidget);
      await tap(tester, app, find.text('Yes, print the remaining 2'));
      await app.settle(tester, 160);
      expect(find.text('Printed'), findsOneWidget);
      await expectTexts(tester, app, ['Box 1', 'Box 2', 'Box 3', 'Box 4']);
      await app.close(tester);
    });

    testWidgets('after leaving the app on an iPhone', variant: _ios, (
      tester,
    ) async {
      final app = await start(tester, 9, numbered: true);
      await app.until(tester, find.text('Keep the app open while printing'));
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await app.settle(tester, 300);
      final sent = app.printer.prints.length;
      expect(sent, inInclusiveRange(2, 7));
      [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      await app.settle(tester, 20);
      expect(find.textContaining('Next: “Box ${sent + 1}”'), findsOneWidget);
      expect(app.printer.prints, hasLength(sent), reason: 'only a tap prints');
      await tap(tester, app, find.text('Print the remaining ${9 - sent}'));
      expect(find.text('Label ${sent + 1} of 9'), findsOneWidget);
      await app.settle(tester, 500);
      await expectTexts(tester, app, [for (var i = 1; i < 10; i++) 'Box $i']);
      await app.close(tester);
    });

    for (final cameOut in [true, false]) {
      testWidgets('after a lost connection, label out: $cameOut', (
        tester,
      ) async {
        final app = await start(tester, 4, numbered: true);
        await untilPrinted(tester, app, 2);
        await app.printer.link!.close();
        await app.settle(tester, 60);
        expect(find.text('Did “Box 2” come out?'), findsOneWidget);
        expect(find.textContaining('Print the remaining'), findsNothing);
        await tap(
          tester,
          app,
          find.text(
            cameOut
                ? 'Yes, print the remaining 2'
                : 'No, print the remaining 3',
          ),
        );
        await app.settle(tester, 200);
        expect(find.text('Printed'), findsOneWidget);
        await expectTexts(tester, app, [
          'Box 1',
          'Box 2',
          if (!cameOut) 'Box 2',
          'Box 3',
          'Box 4',
        ]);
        await app.close(tester);
      });
    }

    testWidgets('nothing left when the last one came out', (tester) async {
      final app = await start(tester, 2);
      await untilPrinted(tester, app, 2);
      await app.printer.link!.close();
      await app.settle(tester, 60);
      expect(find.text('Did “Label 2 of 2” come out?'), findsOneWidget);
      await tap(tester, app, find.text('Yes, that was the last one'));
      expect(find.textContaining('come out?'), findsNothing);
      expect(app.printer.prints, hasLength(2));
      await app.close(tester);
    });

    testWidgets('fails again: still the same rest', (tester) async {
      final app = await start(tester, 3, numbered: true);
      await tap(tester, app, find.text('Stop after this label'));
      // Until the first label is sure.
      await app.settle(tester, 120);
      app.printer.status = PrinterStatus.lidOpen;
      await tap(tester, app, find.text('Print the remaining 2'));
      await app.settle(tester, 6);
      app.printer.status = PrinterStatus.ready;
      await app.settle(tester, 40);
      expect(find.text('Next: “Box 2”'), findsOneWidget);
      await tap(tester, app, find.text('Print the remaining 2'));
      await app.settle(tester, 120);
      await expectTexts(tester, app, ['Box 1', 'Box 2', 'Box 3']);
      await app.close(tester);
    });

    testWidgets('an empty roll: choose the number to go on with', (
      tester,
    ) async {
      final app = await start(tester, 5, numbered: true);
      app.printer
        ..labelsLeft = 2
        ..emptyDelay = const Duration(seconds: 1);
      await app.until(tester, find.text('“Box 2” to “Box 3” may be missing'));
      await app.settle(tester, 20);
      app.printer
        ..status = PrinterStatus.ready
        ..labelsLeft = 100;
      await app.settle(tester, 40);
      expect(find.text('Go on with “Box 4”'), findsOneWidget);
      app.printer.prints.clear();
      await tap(tester, app, find.text('Go on with “Box 2”'));
      await app.settle(tester, 220);
      await expectTexts(tester, app, ['Box 2', 'Box 3', 'Box 4', 'Box 5']);
      expect(find.text('Printed'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('empty after the last one: no longer "Printed"', (
      tester,
    ) async {
      final app = await start(tester, 2);
      app.printer
        ..labelsLeft = 2
        ..emptyDelay = const Duration(seconds: 1);
      await app.until(tester, find.text('Printed'));
      await app.until(tester, find.text('Did “Label 2 of 2” come out?'));
      expect(find.text('Printed'), findsNothing);
      expect(find.textContaining('Count the labels'), findsOneWidget);
      expect(find.text('No, print the remaining label'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('is still there after a test label', (tester) async {
      final app = await start(tester, 4, numbered: true);
      await tap(tester, app, find.text('Stop after this label'));
      await app.settle(tester, 60);
      await back(tester, app);
      // Until the first label is sure.
      await app.settle(tester, 60);
      for (final lidOpen in [true, false]) {
        app.printer.status = lidOpen
            ? PrinterStatus.lidOpen
            : PrinterStatus.ready;
        await tester.enterText(find.byKey(const ValueKey('quick-text')), 'Try');
        await app.settle(tester, 3);
        await tap(tester, app, find.byKey(const ValueKey('quick-print')));
        await app.settle(tester, 80);
        expect(app.printer.prints, hasLength(lidOpen ? 1 : 2));
        expect(find.textContaining('1 of 4 labels printed'), findsOneWidget);
      }
      await tap(tester, app, find.text('Stopped'), 12);
      await tap(tester, app, find.byTooltip('Close'));
      expect(find.textContaining('remaining'), findsNothing);
      await back(tester, app);
      expect(find.textContaining('1 of 4 labels printed'), findsNothing);
      await app.close(tester);
    });

    testWidgets('two of the same label: named, and each opens itself', (
      tester,
    ) async {
      final app = await start(tester, 3, numbered: true);
      await tap(tester, app, find.text('Stop after this label'));
      await app.settle(tester, 60);
      // The same label again, from another number on.
      await tester.enterText(find.byKey(const ValueKey('first-number')), '7');
      await app.settle(tester, 3);
      await tap(tester, app, find.text('Print 3 labels'));
      await app.until(tester, find.text('Label 1 of 3'));
      await tap(tester, app, find.text('Stop after this label'));
      await app.settle(tester, 60);
      expect(app.printer.prints, hasLength(2));
      await back(tester, app);
      const older = 'Box\n1 of 3 labels printed\nNext: “Box 2”';
      expect(
        find.text('Box\n1 of 3 labels printed\nNext: “Box 8”'),
        findsOneWidget,
      );
      await tap(tester, app, find.text(older), 12);
      expect(find.textContaining('Next: “Box 2”'), findsOneWidget);
      app.printer.prints.clear();
      await tap(tester, app, find.text('Print the remaining 2'));
      await app.settle(tester, 120);
      await expectTexts(tester, app, ['Box 2', 'Box 3']);
      await back(tester, app);
      expect(find.text(older), findsNothing);
      expect(find.textContaining('Next: “Box 8”'), findsOneWidget);
      await app.close(tester);
    });

    testWidgets('a label deleted meanwhile stays deleted', (tester) async {
      final app = await start(tester, 2);
      await untilPrinted(tester, app, 1);
      // Saved on the way out of the editor, then deleted.
      await app.store.save(LabelDocument.text('a', 'Box'));
      await app.store.delete('a');
      await app.settle(tester, 120);
      expect(app.printer.prints, hasLength(2));
      expect(app.store.labels.value, isEmpty);
      await app.close(tester);
    });

    testWidgets('deleted before its rest, it takes that along', (tester) async {
      final app = await start(tester, 2);
      await tap(tester, app, find.text('Stop after this label'));
      await app.until(tester, find.text('Print the remaining label'));
      await app.store.delete('a');
      await app.settle(tester, 60);
      expect(find.text('Print the remaining label'), findsNothing);
      expect(app.printer.prints, hasLength(1));
      expect(app.store.labels.value, isEmpty);
      await app.close(tester);
    });

    testWidgets('deleted while its rest prints, it stays deleted', (
      tester,
    ) async {
      final app = await start(tester, 3);
      await tap(tester, app, find.text('Stop after this label'));
      await app.until(tester, find.text('Print the remaining 2'));
      await tap(tester, app, find.text('Print the remaining 2'));
      await app.until(tester, find.text('Label 2 of 3'));
      await app.store.delete('a');
      await app.settle(tester, 150);
      expect(app.printer.prints, hasLength(3));
      expect(app.store.labels.value, isEmpty);
      await app.close(tester);
    });

    test('one label is not said like many', () {
      final de = lookupAppL10n(const Locale('de'));
      expect(de.restYes(1), 'Ja, das restliche Etikett drucken');
      expect(de.restNo(1), 'Nein, das restliche Etikett drucken');
      for (final locale in appLocales) {
        final l10n = lookupAppL10n(locale);
        if (locale.languageCode == 'zh') continue; // No plural there.
        expect(l10n.restYes(1), isNot(contains('1')), reason: '$locale');
        expect(l10n.restNo(1), isNot(contains('1')), reason: '$locale');
      }
    });

    testWidgets('keeps a change made meanwhile', (tester) async {
      final app = await start(tester, 2);
      await untilPrinted(tester, app, 1);
      final changed = LabelDocument.text('a', 'Crate');
      await app.store.save(changed);
      await app.settle(tester, 120);
      final saved = app.store.labels.value.single;
      expect((saved.elements.single as TextElement).text, 'Crate');
      expect(saved.printedAt, isNotNull);
      await app.close(tester);
    });

    testWidgets('no hint for a few labels', variant: _ios, (tester) async {
      final app = await start(tester, 3);
      await app.until(tester, find.text('Label 1 of 3'));
      expect(find.text('Keep the app open while printing'), findsNothing);
      await app.close(tester);
    });

    testWidgets('practice offers none', (tester) async {
      final app = await harness.openPrint(
        tester,
        printer: practicePrinter,
        transport: FakeTransport(printers: const [practicePrinter]),
      );
      await tap(tester, app, find.byTooltip('More copies'));
      await tap(tester, app, find.byTooltip('More copies'));
      await tap(tester, app, find.text('Print 3 labels'));
      await app.until(tester, find.text('Label 1 of 3'));
      await tap(tester, app, find.text('Stop after this label'));
      await app.settle(tester, 60);
      expect(find.textContaining('remaining'), findsNothing);
      expect(find.textContaining('labels printed'), findsNothing);
      await app.close(tester);
    });
  });

  group('after going back', () {
    testWidgets('the job is still there and can be stopped', (tester) async {
      final app = await start(tester, 4);
      await back(tester, app);
      expect(find.text('Label 1 of 4'), findsOneWidget);
      await tap(tester, app, find.byTooltip('Stop after this label'));
      expect(find.text('Stopping after this label …'), findsOneWidget);
      await app.settle(tester, 60);
      expect(app.printer.prints, hasLength(1));
      expect(find.textContaining('1 of 4 labels printed'), findsOneWidget);
      // From here to the rest.
      await tap(tester, app, find.text('Stopped'), 12);
      await tap(tester, app, find.text('Print the remaining 3'));
      await app.settle(tester, 160);
      expect(find.text('Printed'), findsOneWidget);
      expect(app.printer.prints, hasLength(4));
      await back(tester, app);
      expect(find.text('Printed'), findsNothing, reason: 'seen already');
      await app.close(tester);
    });

    testWidgets('the end is told once', (tester) async {
      final app = await start(tester, 2);
      await back(tester, app);
      await app.settle(tester, 120);
      expect(find.text('Printed'), findsOneWidget);
      await tap(tester, app, find.byTooltip('Close'));
      expect(find.text('Printed'), findsNothing);
      await app.close(tester);
    });

    testWidgets('an error of a single label is not lost', (tester) async {
      final app = await start(tester, 1);
      await untilPrinted(tester, app, 1);
      await back(tester, app);
      app.printer.status = PrinterStatus.lidOpen;
      await app.settle(tester, 60);
      expect(find.text('The lid is open'), findsWidgets);
      expect(find.textContaining('Close it until it clicks.'), findsOneWidget);
      await app.close(tester);
    });
  });
}
