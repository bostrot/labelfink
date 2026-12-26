import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/features/first_print/first_print_screen.dart';
import 'package:labelfink/features/first_print/report_screen.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

Future<void> tapOn(WidgetTester tester, TestApp app, Finder what) async {
  await tester.scrollUntilVisible(
    what,
    200,
    scrollable: find
        .descendant(
          of: find.byType(FirstPrintScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(what);
  await tester.pump();
  await tester.tap(what);
  await app.settle(tester);
}

Future<TestApp> openFirstPrint(
  Harness harness,
  WidgetTester tester, {
  FakeTransport? printer,
  String language = 'en',
  ThemeMode theme = ThemeMode.light,
  Size size = const Size(412, 892),
}) async {
  final app = await harness.pump(
    tester,
    at: Routes.settings,
    transport: printer,
    language: language,
    theme: theme,
    size: size,
  );
  final l10n = lookupAppL10n(Locale(language));
  await tester.scrollUntilVisible(find.text(l10n.firstprintTitle), 100);
  await tester.tap(find.text(l10n.firstprintTitle));
  await app.settle(tester);
  return app;
}

/// Dark, on a small phone with large letters. Split over several files,
/// because files run at the same time.
void testFits(List<String> languages) {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  for (final language in languages) {
    testWidgets('fits with large text: $language', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await openFirstPrint(
        harness,
        tester,
        language: language,
        theme: ThemeMode.dark,
        size: const Size(360, 640),
      );
      final l10n = lookupAppL10n(Locale(language));
      await tapOn(tester, app, find.byKey(const ValueKey('search')));
      await tapOn(tester, app, find.text('P21'));
      await app.settle(tester, 20);
      await tapOn(tester, app, find.byType(Switch));
      await tapOn(tester, app, find.text(l10n.firstprintReport));
      expect(tester.takeException(), isNull);
      expect(find.byType(ReportScreen), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(ReportScreen))),
        language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      await app.close(tester);
    });
  }
}
