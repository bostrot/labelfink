import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import 'open_print.dart';

const _ios = TargetPlatformVariant({TargetPlatform.iOS});

/// Everything about a job that ended early, on a small phone.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  for (final locale in appLocales) {
    testWidgets('fits in large letters: $locale', variant: _ios, (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final language = locale.languageCode;
      final l10n = lookupAppL10n(locale);
      final app = await harness.openPrint(
        tester,
        language: language,
        size: const Size(360, 640),
      );
      for (var i = 1; i < 5; i++) {
        await tap(tester, app, find.byTooltip(l10n.printMore), 1);
      }
      await tap(tester, app, find.byType(Switch));
      await tap(tester, app, find.text(l10n.printCount(5)));
      await app.until(tester, find.text(l10n.printProgress(1, 5)));
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await app.settle(tester, 2);
      expect(find.text(l10n.restKeepOpen), findsOneWidget);
      for (var i = 0; i < 500 && app.printer.prints.length < 2; i++) {
        await app.settle(tester, 1);
      }
      await app.printer.link!.close();
      await app.settle(tester, 60);
      final no = find.text(l10n.restNo(4));
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await app.settle(tester, 2);
      await tap(tester, app, no);
      await tap(tester, app, find.text(l10n.printStop));
      await app.settle(tester, 60);
      expect(find.text(l10n.restPrint(3)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await app.settle(tester);
      expect(find.text(l10n.printStopped), findsOneWidget);
      expect(tester.takeException(), isNull);
      await app.close(tester);
    });
  }
}
