import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/design/keys.dart';
import 'package:labelfink/design/label_view.dart';
import 'package:labelfink/features/cables/cable_design.dart';
import 'package:labelfink/features/editor/editor_screen.dart';
import 'package:labelfink/features/print/print_action.dart';
import 'package:labelfink/features/print/print_screen.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/file_rest_store.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import '../print/open_print.dart';

/// A flag for a cable too thick for it has no room for words. It must never
/// come out empty and be called printed, whatever way leads to the printer.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final flag = const CableDesign(
    text: 'Pump',
    motif: 'cables-plug',
    fold: CableFold(thicknessMm: 16),
  ).draw('a');
  final onLabel = find.byWidgetPredicate(
    (widget) => widget is LabelView && widget.label.id == 'a',
  );

  void expectRefused(WidgetTester tester, TestApp app) {
    expect(find.textContaining('Too little room for text'), findsOneWidget);
    expect(find.textContaining('or use a longer one'), findsOneWidget);
    expect(find.text('Printed'), findsNothing);
    expect(app.printer.prints, isEmpty);
    for (final label in app.store.labels.value) {
      expect(label.printedAt, isNull);
    }
  }

  KeyButton key(WidgetTester tester, String text) =>
      tester.widget(find.widgetWithText(KeyButton, text));

  testWidgets('the print screen says why and does not print', (tester) async {
    final app = await harness.openPrint(tester, label: flag);
    expectRefused(tester, app);
    expect(key(tester, 'Print 1 label').onPressed, isNull);
    await tester.tap(find.text('Print 1 label'));
    await app.settle(tester, 50);
    expectRefused(tester, app);
    await app.close(tester);
  });

  testWidgets('nor by any other way through the code', (tester) async {
    final app = await harness.openPrint(tester, label: flag);
    final ref = tester.element(find.byType(PrintScreen)) as WidgetRef;
    for (final label in [
      flag,
      flag.copyWith(cable: () => flag.cable!.copyWith(otherEnd: () => 'Wall')),
    ]) {
      Object? how;
      unawaited(
        printLabel(ref, label, copies: 2).then(
          (done) => how = done,
          onError: (Object problem) => how = problem,
        ),
      );
      await app.settle(tester, 50);
      expect(
        how,
        isA<PrintException>().having(
          (problem) => problem.failure,
          'failure',
          PrintFailure.noRoom,
        ),
      );
    }
    expect(app.printer.prints, isEmpty);
    expect(app.store.labels.value, isEmpty);
    await app.close(tester);
  });

  testWidgets('a saved one, from the first screen and the list', (
    tester,
  ) async {
    for (final path in [Routes.home, Routes.saved]) {
      final app = await harness.pump(tester, at: path, labels: [flag]);
      await tap(tester, app, onLabel.first, 12);
      expectRefused(tester, app);
      expect(key(tester, 'Print').onPressed, isNull);
      await app.close(tester);
    }
  });

  testWidgets('one changed in the editor', (tester) async {
    final label = flag.copyWith(
      elements: [
        for (final element in flag.elements)
          element.withBox(element.box.copyWith(y: 30)),
      ],
    );
    final app = await harness.pump(tester, at: Routes.home, labels: [label]);
    await tap(tester, app, onLabel.first, 12);
    expect(find.byType(EditorScreen), findsOneWidget);
    await tap(tester, app, find.widgetWithText(KeyButton, 'Print'), 12);
    expect(find.byType(PrintScreen), findsOneWidget);
    expectRefused(tester, app);
    expect(key(tester, 'Print 1 label').onPressed, isNull);
    await app.close(tester);
  });

  testWidgets('what was left of a job', (tester) async {
    final folder = Directory.systemTemp.createTempSync('labelfink-room');
    addTearDown(() => folder.deleteSync(recursive: true));
    final job = PrintJob(
      bitmap: MonoBitmap(320, 96),
      media: LabelMedia.standard,
      copies: 3,
      label: flag,
    );
    FileRestStore(folder).keep(PrintOutcome(job, 1));
    final app = await harness.pump(
      tester,
      at: Routes.home,
      labels: [flag],
      rests: FileRestStore(folder),
    );
    await tap(tester, app, find.text('Stopped'), 12);
    await tap(tester, app, find.text('Print the remaining 2'));
    await app.settle(tester, 80);
    expectRefused(tester, app);
    await app.close(tester);
  });

  for (final locale in appLocales) {
    testWidgets('says it in very large letters: $locale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await harness.openPrint(
        tester,
        label: flag,
        language: locale.languageCode,
        size: const Size(360, 640),
        theme: ThemeMode.dark,
      );
      final l10n = lookupAppL10n(locale);
      await tester.scrollUntilVisible(
        find.text(l10n.cablesNoRoomHint),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(l10n.cablesNoRoom), findsOneWidget);
      expect(tester.takeException(), isNull);
      await app.close(tester);
    });
  }
}
