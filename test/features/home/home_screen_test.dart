import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/features/home/home_screen.dart';
import 'package:labelfink/features/home/new_label.dart';

import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/features/editor/editor_screen.dart';
import 'package:labelfink/features/printer/connect_screen.dart';
import 'package:labelfink/features/settings/usual_media.dart';
import 'package:labelfink/features/templates/templates_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  test('a twin looks the same, whatever its name', () {
    final saved = [
      LabelDocument.text('a', 'Pepper'),
      LabelDocument.text('b', 'Salt').copyWith(name: 'Shelf', pinned: true),
    ];
    expect(savedTwin(saved, LabelDocument.text('new', 'Salt')).id, 'b');
    expect(savedTwin(saved, LabelDocument.text('new', 'salt')).id, 'new');
  });

  testWidgets('without a printer new labels have the usual size', (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.home, printer: null);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(QuickLabel)),
    );
    const long = LabelMedia(widthMm: 14, lengthMm: 75);
    await scope.read(usualMediaProvider.notifier).choose(long);
    await app.settle(tester);
    await tester.tap(find.text('New label'));
    await app.settle(tester);
    final editor = tester.widget<EditorScreen>(find.byType(EditorScreen));
    expect(editor.label.media, long);
    await app.close(tester);
  });

  testWidgets('the first button leads to the printers', (tester) async {
    final app = await harness.pump(tester, at: Routes.start, printer: null);
    await tester.tap(find.text('Connect printer'));
    await app.settle(tester);
    expect(find.byType(ConnectScreen), findsOneWidget);
    await tester.pageBack();
    await app.settle(tester);
    expect(find.byType(QuickLabel), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('back leads to the first place, then out', (tester) async {
    final app = await harness.pump(tester, at: Routes.home);
    final left = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') left.add(call.method);
        return null;
      },
    );
    await tester.tap(find.text('Settings'));
    await app.settle(tester);
    expect(find.byType(QuickLabel), findsNothing);
    await tester.binding.handlePopRoute();
    await app.settle(tester);
    expect(find.byType(QuickLabel), findsOneWidget);
    expect(left, isEmpty);
    await tester.binding.handlePopRoute();
    expect(left, hasLength(1));
    await app.close(tester);
  });

  testWidgets('the printer is a button of its own', (tester) async {
    final screenReader = tester.ensureSemantics();
    final app = await harness.pump(tester, at: Routes.home, printer: null);
    expect(find.bySemanticsLabel('Labelfink'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('No printer yet')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await app.close(tester);
    screenReader.dispose();
  });

  testWidgets('leads to all templates', (tester) async {
    final app = await harness.pump(tester, at: Routes.home);
    await tester.ensureVisible(find.text('Templates'));
    await tester.tap(find.text('Show all').last);
    await app.settle(tester);
    expect(find.byType(TemplatesScreen), findsOneWidget);
    await app.close(tester);
  });

  for (final letters in [1.6, 2.0]) {
    testWidgets('letters $letters times as large still fit', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = letters;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await harness.pump(
        tester,
        at: Routes.home,
        language: 'de',
        size: const Size(360, 740),
      );
      expect(tester.takeException(), isNull);
      // The words in the bottom bar stay in one piece.
      for (final word in ['Einstellungen', 'Gespeichert']) {
        final text = find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(word),
        );
        expect(tester.getSize(text.first).height, lessThan(24), reason: word);
      }
      await app.close(tester);
    });
  }

  testWidgets('printing the same words again adds no second label', (
    tester,
  ) async {
    final app = await harness.pump(tester, at: Routes.home);
    for (var i = 1; i <= 2; i++) {
      await tester.enterText(find.byKey(const ValueKey('quick-text')), 'Salt');
      await app.settle(tester, 3);
      await tester.tap(find.byKey(const ValueKey('quick-print')));
      await app.settle(tester, 60);
      expect(app.printer.prints, hasLength(i));
    }
    expect(app.store.labels.value, hasLength(1));
    await app.close(tester);
  });
}
