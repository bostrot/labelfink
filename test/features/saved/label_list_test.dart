import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/cable_fold.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_series.dart';
import 'package:labelfink/core/storage/settings_store.dart';
import 'package:labelfink/features/cables/cable_design.dart';
import 'package:labelfink/features/saved/label_files.dart';
import 'package:labelfink/features/saved/label_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  LabelDocument label(
    String id,
    String text, {
    int changed = 1,
    int? printed,
    bool pinned = false,
  }) => LabelDocument.text(id, text).copyWith(
    updatedAt: DateTime(2026, 1, changed),
    printedAt: printed == null ? null : DateTime(2026, 1, printed),
    pinned: pinned,
  );

  final labels = [
    label('a', 'Crème brûlée', changed: 1, printed: 9),
    label('b', 'apple pie', changed: 2),
    label('c', 'Öl', changed: 3, printed: 4).copyWith(name: 'Küche'),
    label('d', 'zebra', changed: 4, pinned: true),
    LabelDocument(id: 'e', updatedAt: DateTime(2026, 1, 5)),
  ];
  Iterable<String> ids(List<LabelDocument> labels) => labels.map((l) => l.id);

  test('order: favorites, then as chosen', () {
    expect(ids(findLabels(labels)), ['d', 'e', 'c', 'b', 'a']);
    expect(ids(findLabels(labels, sort: LabelSort.name)), [
      'd', 'b', 'a', 'c', 'e', //
    ]);
    expect(ids(findLabels(labels, sort: LabelSort.printed)), [
      'd', 'a', 'c', 'e', 'b', //
    ]);
    expect(ids(findLabels(labels, favoritesOnly: true)), ['d']);
  });

  test('search looks at name and text, without accents, word by word', () {
    expect(ids(findLabels(labels, query: 'creme')), ['a']);
    expect(ids(findLabels(labels, query: ' BRÛ crè ')), ['a']);
    expect(ids(findLabels(labels, query: 'kuche')), ['c']);
    expect(ids(findLabels(labels, query: 'öl')), ['c']);
    expect(ids(findLabels(labels, query: 'pie zebra')), isEmpty);
    expect(findLabels(labels, query: '  '), hasLength(5));
  });

  test('search finds the text of the other end of a cable', () {
    final cable = const CableDesign(
      text: 'Port 1',
      fold: CableFold(otherEnd: 'Büro'),
    ).draw('f');
    final all = [...labels, cable];
    expect(ids(findLabels(all, query: 'buro')), ['f']);
    expect(ids(findLabels(all, query: 'port')), ['f']);
  });

  test('search finds both ends and every line of a list of cables', () {
    final list = const CableDesign(
      text: 'TV',
      fold: CableFold(otherEnd: 'Cabinet'),
    ).draw('x').copyWith(series: const LabelSeries(others: ['Router', 'Lamp']));
    for (final words in ['tv', 'cabinet', 'router', 'lamp', 'lamp cabinet']) {
      expect(ids(findLabels([...labels, list], query: words)), ['x']);
    }
  });

  test('search finds codes and other scripts', () {
    final labels = [
      const LabelDocument(
        id: 'qr',
        elements: [
          CodeElement(
            id: 'c',
            box: ElementBox(0, 0, 9, 9),
            data: 'example.org',
          ),
        ],
      ),
      LabelDocument.text('ar', 'مِلْح البحر'),
      LabelDocument.text('hi', 'समुद्री नमक'),
      LabelDocument.text('zh', '海盐'),
    ];
    for (final (query, id) in [
      ('example', 'qr'),
      ('ملح', 'ar'),
      ('नमक', 'hi'),
      ('盐', 'zh'),
    ]) {
      expect(ids(findLabels(labels, query: query)), [id]);
    }
  });

  test('the order is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore(await SharedPreferences.getInstance());
    expect(store.read().labelSort, LabelSort.changed);
    await store.write(const AppSettings(labelSort: LabelSort.name));
    expect(store.read().labelSort, LabelSort.name);
  });

  test('file names are safe in every script', () {
    expect(fileNameFor('Sea salt / 50 %'), 'Sea-salt-50');
    expect(fileNameFor('../..'), 'label');
    expect(fileNameFor(''), 'label');
    expect(fileNameFor('समुद्री नमक'), 'समुद्री-नमक');
    expect(fileNameFor('x' * 90), hasLength(40));
    expect(backupName(DateTime(2026, 1, 2)), 'labelfink-2026-01-02');
  });
}
