import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/l10n/l10n.dart';
import 'package:labelfink/printer/fake_transport.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  for (final locale in appLocales) {
    final language = locale.languageCode;
    testWidgets('away, dark, large letters: $language', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final path in [Routes.printer, Routes.connect]) {
        final app = await harness.pump(
          tester,
          at: path,
          language: language,
          theme: ThemeMode.dark,
          size: const Size(360, 640),
          transport: FakeTransport()..away = true,
        );
        expect(tester.takeException(), isNull, reason: path);
        await app.close(tester);
      }
    });
  }
}
