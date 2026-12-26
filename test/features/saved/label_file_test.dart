import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/storage/exact_label_store.dart';
import 'package:labelfink/core/storage/file_label_store.dart';
import 'package:labelfink/core/storage/label_file.dart';
import 'package:labelfink/core/storage/label_store.dart';

void main() {
  late Directory folder;
  var ids = 0;
  String newId() => 'new${++ids}';

  setUp(() {
    ids = 0;
    folder = Directory.systemTemp.createTempSync('labelfink');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<FileLabelStore> phone(String name) async {
    final store = FileLabelStore(Directory('${folder.path}/$name'));
    await store.open();
    return store;
  }

  LabelDocument photo(String id, String imageId) => LabelDocument(
    id: id,
    elements: [
      ImageElement(
        id: 'i',
        box: const ElementBox(8, 0, 96, 96),
        imageId: imageId,
      ),
    ],
  );

  Future<String> written(
    LabelStore store, {
    List<LabelDocument>? labels,
    bool forOthers = false,
  }) => utf8.decodeStream(
    LabelFile.write(store, labels ?? store.labels.value, forOthers: forOthers),
  );

  Future<LabelFileResult> read(LabelStore store, String text) =>
      LabelFile.read(store, Stream.value(utf8.encode(text)), newId: newId);

  List<Object?> json(LabelStore store) => [
    for (final label in store.labels.value) label.toJson(),
  ];

  /// One label of every kind, a picture used twice, names, dates, favorites.
  Future<FileLabelStore> fullPhone() async {
    final store = await phone('old');
    final picture = await store.putImage(
      Uint8List.fromList(List.generate(5000, (i) => i * 7 & 0xff)),
    );
    const box = ElementBox(10, 10, 80, 60, turns: 90);
    await store.putBack([
      LabelDocument(
        id: 'all',
        name: 'ملح 盐 “Salz”',
        media: LabelMedia.presets.last,
        pinned: true,
        updatedAt: DateTime(2026, 3, 4, 5, 6, 7, 8),
        printedAt: DateTime(2026, 3, 4),
        elements: [
          const TextElement(
            id: '1',
            box: box,
            text: 'Zwei\nZeilen',
            style: InkTextStyle(fontId: 'oswald', bold: true, invert: true),
          ),
          const MotifElement(id: '2', box: box, motifId: 'food-jam'),
          ImageElement(
            id: '3',
            box: box,
            imageId: picture,
            dither: DitherMode.atkinson,
            contrast: 0.5,
          ),
          const CodeElement(id: '4', box: box, data: 'https://example.org'),
          const FrameElement(id: '5', box: box, filled: true),
          DateElement(id: '6', box: box, fixed: DateTime(2027), prefix: 'x'),
        ],
      ),
      photo('photo', picture).copyWith(updatedAt: DateTime(2026, 2)),
      LabelDocument.text('plain', 'Salt').copyWith(updatedAt: DateTime(2026)),
    ]);
    return store;
  }

  test('everything comes back on a new phone', () async {
    final old = await fullPhone();
    final file = await written(old);
    expect('\n{"image"'.allMatches(file), hasLength(1));
    final fresh = await phone('fresh');
    final result = await read(fresh, file);
    expect(result.added, hasLength(3));
    expect(result.damaged, 0);
    expect(json(fresh), json(old));
    await fresh.open();
    expect(json(fresh), json(old));
    final image = (fresh.labels.value[1].elements.single as ImageElement);
    expect(
      await fresh.readImage(image.imageId),
      await old.readImage(image.imageId),
    );
  });

  test('a file in small pieces reads the same', () async {
    final old = await fullPhone();
    final bytes = utf8.encode(await written(old));
    final fresh = await phone('fresh');
    await LabelFile.read(
      fresh,
      Stream.fromIterable([
        for (var i = 0; i < bytes.length; i += 7)
          bytes.sublist(i, (i + 7).clamp(0, bytes.length)),
      ]),
      newId: newId,
    );
    expect(json(fresh), json(old));
  });

  test('a store with other picture ids gets the right pictures', () async {
    final old = await fullPhone();
    final memory = MemoryLabelStore();
    await memory.putImage(Uint8List(3));
    await read(memory, await written(old));
    final label = memory.labels.value.firstWhere((l) => l.id == 'photo');
    final image = label.elements.single as ImageElement;
    expect(await memory.readImage(image.imageId), hasLength(5000));
  });

  test('restoring changes nothing that is there', () async {
    final store = await fullPhone();
    final file = await written(store);
    final before = json(store);
    final result = await read(store, file);
    expect(result.added, isEmpty);
    expect(result.known, 3);
    expect(json(store), before);

    // Changed since: the old one comes in beside it, but only once.
    await store.save(LabelDocument.text('plain', 'Pepper'));
    for (final added in [1, 0]) {
      expect((await read(store, file)).added, hasLength(added));
      expect(
        store.labels.value.where((l) => l.id != 'all').map((l) => l.title),
        unorderedEquals(['Pepper', '', 'Salt']),
      );
    }
  });

  test('a damaged file gives everything that is whole', () async {
    final old = await fullPhone();
    final lines = const LineSplitter().convert(await written(old));
    expect(lines, hasLength(5)); // head, picture, three labels

    Future<LabelFileResult> broken(String name, List<String> lines) async =>
        read(await phone(name), lines.join('\n'));

    final noPicture = await broken('1', [
      lines[0],
      lines[1].substring(0, 400),
      ...lines.skip(2),
    ]);
    expect(noPicture.added, hasLength(3));
    expect(noPicture.damaged, 2);

    final noLabel = await broken('2', [
      ...lines.take(2),
      lines[2].replaceFirst('"width"', '"w'),
      ...lines.skip(3),
    ]);
    expect(noLabel.added.map((l) => l.id), ['photo', 'plain']);
    expect(noLabel.damaged, 1);

    final cut = await broken('3', lines.take(4).toList());
    expect(cut.added, hasLength(2));
    expect(cut.damaged, 1);

    final endless = await broken('4', [
      ...lines.take(4),
      lines[4].replaceFirst('"length":40.0', '"length":1e999'),
    ]);
    expect(endless.added, hasLength(2));
    expect(endless.damaged, 1);
  });

  test('other files are refused', () async {
    final store = await phone('p');
    for (final text in ['', 'Hello', '{"a":1}', '[1]', '\u0000PNG\n\n']) {
      await expectLater(read(store, text), throwsFormatException);
    }
    expect(store.labels.value, isEmpty);
  });

  test('a file from a later version opens as far as known', () async {
    final old = await fullPhone();
    final lines = const LineSplitter().convert(await written(old));
    final store = await phone('p');
    final result = await read(
      store,
      [
        '{"labelfink":9,"labels":3,"more":[]}',
        '{"something":"new"}',
        ...lines.skip(1),
      ].join('\n'),
    );
    expect(result.added, hasLength(3));
    expect(result.damaged, 0);
  });

  test('an id from outside never becomes a path', () async {
    final store = await phone('p');
    final text = await written(
      store,
      labels: [LabelDocument.text('../../x', 'Out')],
    );
    await read(store, text);
    expect(store.labels.value.single.id, 'new1');
  });

  test('a shared label does not tell when it was used', () async {
    final old = await fullPhone();
    final file = await written(
      old,
      labels: [old.labels.value.first],
      forOthers: true,
    );
    expect(file, isNot(contains('updatedAt')));
    expect(file, isNot(contains('printedAt')));
    expect(file, isNot(contains('pinned')));
    final other = await phone('other');
    await other.save(LabelDocument.text('mine', 'Mine'));
    await read(other, file);
    expect(other.labels.value.first.id, 'all'); // on top, as the newest
  });
}
