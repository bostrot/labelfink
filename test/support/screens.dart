import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Every screen in these languages, on a small phone with large letters.
/// Text that does not fit fails the test. Split over several files, because
/// files run at the same time.
void testScreens(List<String> languages) {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  for (final language in languages) {
    testWidgets('all screens fit: $language', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final path in [
        Routes.start,
        Routes.home,
        Routes.saved,
        Routes.motifs,
        Routes.templates,
        Routes.settings,
        Routes.printer,
        Routes.connect,
        Routes.print,
        Routes.editor,
        Routes.cable,
        Routes.several,
        Routes.licenses,
      ]) {
        final app = await harness.pump(
          tester,
          at: path,
          language: language,
          size: const Size(360, 640),
          labels: [LabelDocument.text('a', 'Salt').copyWith(pinned: true)],
        );
        expect(tester.takeException(), isNull, reason: path);
        expect(
          Directionality.of(tester.element(find.byType(Scaffold).last)),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        await app.close(tester);
      }
    });
  }
}
