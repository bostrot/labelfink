import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';
import 'open_print.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  for (final language in [
    for (final locale in appLocales) locale.languageCode,
  ]) {
    testWidgets('everything fits, dark, large letters: $language', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await harness.openPrint(
        tester,
        language: language,
        size: const Size(360, 640),
        theme: ThemeMode.dark,
        transport: FakeTransport()..battery = 9,
      );
      final words = lookupAppL10n(Locale(language));
      await tap(tester, app, find.byTooltip(words.printMore));
      await tap(tester, app, find.byType(Switch));
      await tap(tester, app, find.byIcon(Icons.print_rounded));
      await app.until(tester, find.text(words.printProgress(1, 2)));
      await app.printer.link!.close();
      await app.until(tester, find.text(words.printUncertain));
      expect(tester.takeException(), isNull);
      await app.close(tester);
    });
  }
}
