import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// A label for a cable from start to print, in letters of the phone's own.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const known = FoundPrinter(id: 'fake-p21', name: 'P21');

  testWidgets('the keyboard stays open while a warning comes and goes', (
    tester,
  ) async {
    final app = await Running.start(
      tester,
      settings: (s) => s.copyWith(
        introDone: true,
        printer: () => known,
        language: () => 'en',
      ),
    );
    await until(tester, quickText);
    await tap(tester, find.byIcon(Icons.cable_rounded));
    final field = find.byKey(const ValueKey('cable-text'));
    await tester.tap(field);
    await wait(tester, 3000);
    expect(tester.view.viewInsets.bottom, greaterThan(100));
    final words = tester.widget<TextField>(field);
    for (final text in [
      'Living room television and the old video recorder below it',
      'TV',
    ]) {
      // Not `enterText`: that would ask for the keyboard again.
      words.controller!.text = text;
      words.onChanged!(text);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.view.viewInsets.bottom, greaterThan(100), reason: text);
      }
    }
    expect(find.textContaining('very small'), findsNothing);
    await app.stop(tester);
  });

  for (final (language, theme, text) in [
    ('en', ThemeMode.light, 'Router\nPort 1'),
    ('ar', ThemeMode.dark, 'راوتر\nمنفذ 1'),
    ('zh', ThemeMode.light, '路由器\n端口 1'),
  ]) {
    testWidgets('a flag is printed on both halves: $language', (tester) async {
      final app = await Running.start(
        tester,
        settings: (s) => s.copyWith(
          introDone: true,
          printer: () => known,
          themeMode: theme,
          language: () => language,
        ),
      );
      await until(tester, quickText);
      await tap(tester, find.byIcon(Icons.cable_rounded));
      await tester.enterText(find.byKey(const ValueKey('cable-text')), text);
      await wait(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await wait(tester);
      await tap(tester, find.byKey(const ValueKey('cable-print')));
      await wait(tester, 2000);
      await tap(tester, find.byIcon(Icons.print_rounded).last);
      await until(tester, find.byIcon(Icons.check_circle_rounded));
      final dots = app.printer.prints.single.bitmap;
      final panel = const CableFold().panelDots(LabelMedia.standard);
      for (var y = 0; y < dots.height; y++) {
        for (var x = 0; x < panel; x++) {
          expect(dots.isInk(320 - panel + x, y), dots.isInk(x, y));
        }
        for (var x = panel; x < 320 - panel; x++) {
          expect(dots.isInk(x, y), isFalse);
        }
      }
      expect(dots.inkCount, greaterThan(400));
      expect(tester.takeException(), isNull);
      await app.stop(tester);
    });
  }
}
