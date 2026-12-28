import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/printer/practice_printer.dart';
import 'package:labelfink/printer/printer_service.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Every screen, light and dark, left to right and Arabic. What does not fit
/// or breaks while drawing fails the test.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const known = FoundPrinter(id: 'fake-p21', name: 'P21');
  const tabs = [Routes.home, Routes.saved, Routes.motifs, Routes.settings];
  const paths = [
    Routes.home,
    Routes.saved,
    Routes.motifs,
    Routes.settings,
    Routes.templates,
    Routes.printer,
    Routes.connect,
    Routes.print,
    Routes.editor,
    Routes.cable,
    Routes.licenses,
  ];

  for (final (language, theme, printer) in [
    ('en', ThemeMode.light, known),
    ('en', ThemeMode.dark, known),
    ('ar', ThemeMode.light, known),
    ('ar', ThemeMode.dark, practicePrinter),
  ]) {
    testWidgets('$language ${theme.name} ${printer.name}', (tester) async {
      final app = await Running.start(
        tester,
        settings: (s) => s.copyWith(
          introDone: true,
          printer: () => printer,
          themeMode: theme,
          language: () => language,
        ),
      );
      await until(tester, quickText);
      for (final path in paths) {
        final context = tester.element(find.byType(Scaffold).first);
        if (tabs.contains(path)) {
          GoRouter.of(context).go(path);
        } else {
          GoRouter.of(context).push<void>(path).ignore();
        }
        await wait(tester, 2500);
        expect(tester.takeException(), isNull, reason: path);
        final here = tester.element(find.byType(Scaffold).last);
        expect(
          Directionality.of(here),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(Theme.of(here).brightness.name, theme.name, reason: path);
        if (GoRouter.of(here).canPop()) {
          GoRouter.of(here).pop();
          await wait(tester);
        }
      }
      await app.stop(tester);
    });
  }
}
