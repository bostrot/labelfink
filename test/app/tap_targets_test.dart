import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';

import '../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  testWidgets('buttons are large enough and have names', (tester) async {
    final handle = tester.ensureSemantics();
    for (final path in [Routes.home, Routes.print, Routes.printer]) {
      final app = await harness.pump(tester, at: path);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await app.close(tester);
    }
    handle.dispose();
  });
}
