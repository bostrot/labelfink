import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';

import '../support/harness.dart';

/// The textile care symbols are trademarks of GINETEX and were taken out.
/// Labels saved before that still name them.
void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  final old = LabelDocument(
    id: 'old',
    elements: const [
      MotifElement(
        id: 'm',
        box: ElementBox(12, 10, 76, 76),
        motifId: 'laundry-wash-30',
      ),
      TextElement(id: 't', box: ElementBox(100, 8, 208, 80), text: 'Wool'),
    ],
  );

  test('no care symbol is in the catalog', () {
    final care = RegExp(
      r'^laundry-(\d|wash($|-)|hand-wash|permanent|gentle|no-|.*bleach|tumble-'
      r'(dry$|low|medium|high)|.*-dry$|dry-clean|wet-clean|iron-)',
    );
    expect(harness.motifs.all.map((m) => m.id).where(care.hasMatch), isEmpty);
    expect(harness.motifs['laundry-washing-machine'], isNotNull);
    expect(harness.motifs['laundry-iron'], isNotNull);
  });

  test('an old label prints without its lost motif', () async {
    final bitmap = await harness.renderer().render(old);
    var ink = 0;
    for (var y = 0; y < bitmap.height; y++) {
      for (var x = 0; x < bitmap.width; x++) {
        if (bitmap.isInk(x, y)) ink++;
      }
    }
    expect(ink, greaterThan(100));
  });

  testWidgets('an old label opens from the home screen', (tester) async {
    final app = await harness.pump(tester, labels: [old]);
    await tester.tap(find.text('Wool').first);
    await app.settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Print'), findsWidgets);
    await app.close(tester);
  });
}
