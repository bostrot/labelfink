import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  Future<TestApp> open(
    WidgetTester tester, {
    String language = 'en',
    Size size = const Size(412, 892),
  }) async {
    final app = await harness.pump(
      tester,
      at: Routes.editor,
      language: language,
      size: size,
    );
    await tester.tap(find.byIcon(Icons.qr_code_2_rounded));
    await app.settle(tester, 4);
    return app;
  }

  Future<CodeElement> code(WidgetTester tester, TestApp app) async {
    await tester.pump(const Duration(seconds: 1));
    await app.settle(tester, 2);
    return app.store.labels.value.first.elements.single as CodeElement;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).last);
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    final field = find.widgetWithText(TextField, label);
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump();
  }

  testWidgets('Wi-Fi, link and contact have their own forms', (tester) async {
    final app = await open(tester);
    await tap(tester, 'Wi-Fi');
    expect(find.text('Fill this in and the code appears.'), findsOneWidget);
    await type(tester, 'Network name', 'Home');
    expect(find.text('Leave it empty if there is none.'), findsOneWidget);
    await type(tester, 'Password', 'secret');
    expect(find.text('It has at least 8 characters.'), findsOneWidget);
    await type(tester, 'Password', 'secret;123');
    await tap(tester, 'Hidden network');
    expect(
      (await code(tester, app)).data,
      r'WIFI:T:WPA;S:Home;P:secret\;123;H:true;;',
    );
    await tap(tester, 'Link');
    await type(tester, 'Link', 'example.org');
    expect((await code(tester, app)).data, 'https://example.org');
    // The field keeps what was typed.
    expect(find.text('example.org'), findsOneWidget);
    await tap(tester, 'Contact');
    await type(tester, 'Name', 'Ada');
    await type(tester, 'Phone', '123');
    await type(tester, 'E-mail', 'ada@example.org');
    expect((await code(tester, app)).data, contains('\nTEL:123\n'));
    await app.close(tester);
  });

  testWidgets('typing in several fields is one step to undo', (tester) async {
    final app = await open(tester);
    await tap(tester, 'Wi-Fi');
    await type(tester, 'Network name', 'Ho');
    await type(tester, 'Network name', 'Home');
    await type(tester, 'Password', 'longsecret');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(find.byTooltip('Undo'));
    await tester.pump();
    final field = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Network name'),
    );
    expect(field.controller!.text, isEmpty);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pump();
    expect(field.controller!.text, 'Home');
    expect((await code(tester, app)).data, 'WIFI:T:WPA;S:Home;P:longsecret;;');
    await app.close(tester);
  });

  testWidgets('EAN-13 takes digits only and names the last one', (
    tester,
  ) async {
    final app = await open(tester);
    await tap(tester, 'EAN-13');
    expect(find.text('12 or 13 digits'), findsOneWidget);
    await type(tester, 'Content', '4006 381-٣٣٣٩٣');
    expect(find.text('The last digit will be 1.'), findsOneWidget);
    final done = await code(tester, app);
    expect(done.data, '400638133393');
    expect(done.showText, isTrue);
    expect(done.box.width, 304);
    await type(tester, 'Content', '4006381333935');
    expect(find.text('The last digit should be 1.'), findsOneWidget);
    // The digits below the bars load a font.
    await app.settle(tester);
    await app.close(tester);
  });

  testWidgets('says when a code is too small and makes it larger', (
    tester,
  ) async {
    final app = await open(tester);
    await tap(tester, 'Code 128');
    await type(tester, 'Content', 'Käse');
    expect(find.textContaining('without accents'), findsOneWidget);
    await type(tester, 'Content', 'Far too many letters');
    expect(find.textContaining('Too small to scan'), findsOneWidget);
    expect(find.text('Make larger'), findsNothing);
    await type(tester, 'Content', 'Salt');
    expect(find.textContaining('Too small'), findsNothing);
    await tap(tester, 'QR');
    FocusManager.instance.primaryFocus?.unfocus();
    await app.settle(tester, 4);
    expect((await code(tester, app)).kind, CodeKind.qr);
    await tap(tester, 'Arrange');
    for (var i = 0; i < 40; i++) {
      await tester.tap(find.byIcon(Icons.remove_rounded));
    }
    await tester.pump();
    await tester.tap(find.text('Arrange'));
    await tester.pump();
    await tap(tester, 'Make larger');
    expect(find.textContaining('Too small'), findsNothing);
    expect((await code(tester, app)).box.height, 96);
    await app.close(tester);
  });

  testWidgets('fits a small phone with large letters', (tester) async {
    final handle = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final language in ['en', 'de', 'ar']) {
      final app = await open(
        tester,
        language: language,
        size: const Size(360, 640),
      );
      await tester.tap(find.byIcon(Icons.wifi_rounded));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await app.close(tester);
    }
    handle.dispose();
  });
}
