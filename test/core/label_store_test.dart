import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_document.dart';
import 'package:labelfink/core/model/label_element.dart';
import 'package:labelfink/core/storage/exact_label_store.dart';
import 'package:labelfink/core/storage/file_label_store.dart';
import 'package:labelfink/core/storage/label_store.dart';

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('labelfink'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('labels are there again after a restart, newest first', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await store.save(LabelDocument.text('a', 'first'));
    await store.save(LabelDocument.text('b', 'second'));
    await store.save(LabelDocument.text('a', 'changed'));
    final again = FileLabelStore(folder);
    await again.open();
    expect(again.labels.value.map((l) => l.title), ['changed', 'second']);
    await again.delete('a');
    expect(again.labels.value.single.id, 'b');
  });

  test('a broken file does not hide the others', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await store.save(LabelDocument.text('a', 'good'));
    File('${folder.path}/labels/bad.json').writeAsStringSync('{');
    await store.open();
    expect(store.labels.value.single.title, 'good');
  });

  test('a broken file does not put its text into the log', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await store.save(LabelDocument.text('a', 'Secret'));
    final file = File('${folder.path}/labels/a.json');
    final text = file.readAsStringSync();
    final at = text.indexOf('Secret') + 'Secret'.length;
    file.writeAsStringSync('${text.substring(0, at)}\n${text.substring(at)}');
    final lines = <String?>[];
    final before = debugPrint;
    debugPrint = (line, {wrapWidth}) => lines.add(line);
    addTearDown(() => debugPrint = before);
    await store.open();
    debugPrint = before;
    expect(store.labels.value, isEmpty);
    expect(lines, isNotEmpty);
    expect(lines.join(), isNot(contains('Secret')));
  });

  test('the same picture is kept once', () async {
    final store = FileLabelStore(folder);
    await store.open();
    final bytes = Uint8List.fromList([1, 2, 3]);
    final id = await store.putImage(bytes);
    expect(await store.putImage(bytes), id);
    expect(await store.readImage(id), bytes);
    expect(await store.readImage('../labels'), isNull);
  });

  test('damaged files of every kind cost only themselves', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await store.save(LabelDocument.text('good', 'good'));
    final good = File('${folder.path}/labels/good.json').readAsStringSync();
    final bad = {
      'empty': '',
      'cut': good.substring(0, good.length ~/ 2),
      'list': '[]',
      'nothing': '{}',
      'endless': good.replaceFirst('"length":40.0', '"length":1e999'),
      'huge': good.replaceFirst('"length":40.0', '"length":90000'),
      'words': good.replaceFirst('"length":40.0', '"length":"long"'),
    };
    for (final MapEntry(key: name, value: text) in bad.entries) {
      expect(text, isNot(good), reason: name);
      File('${folder.path}/labels/$name.json').writeAsStringSync(text);
    }
    File('${folder.path}/labels/bytes.json').writeAsBytesSync([0xff, 0, 0xfe]);
    await store.open();
    expect(store.labels.value.single.id, 'good');
    expect(File('${folder.path}/labels/cut.json').existsSync(), isTrue);
  });

  test('an old file with little in it opens', () async {
    Directory('${folder.path}/labels').createSync();
    File('${folder.path}/labels/old.json').writeAsStringSync(
      jsonEncode({
        'id': 'old',
        'media': {'width': 14, 'length': 40},
        'elements': [
          {'type': 'text', 'text': 'Old'},
          {'type': 'from the future', 'id': 'x'},
        ],
      }),
    );
    final store = FileLabelStore(folder);
    await store.open();
    expect(store.labels.value.single.title, 'Old');
    expect(store.labels.value.single.elements, hasLength(1));
  });

  test('a label written but not yet in place is finished', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await store.save(LabelDocument.text('a', 'old'));
    await store.save(LabelDocument.text('b', 'kept'));
    final labels = '${folder.path}/labels';
    final text = File('$labels/a.json').readAsStringSync();
    File('$labels/a.json.new')
        .writeAsStringSync(text.replaceFirst('"text":"old"', '"text":"new"'));
    File('$labels/b.json.new').writeAsStringSync('{"id":');
    await store.open();
    expect(store.labels.value.map((l) => l.title).toSet(), {'new', 'kept'});
    expect(
      Directory(labels).listSync().map((f) => f.path).toList(),
      everyElement(endsWith('.json')),
    );
  });

  test('changes at the same time do not get in each other\'s way', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await [
      for (var i = 0; i < 20; i++) store.save(LabelDocument.text('a', '$i')),
    ].wait;
    expect(store.labels.value.single.title, '19');
    await store.open();
    expect(store.labels.value.single.title, '19');
  });

  test('putting a label back keeps its date and its place', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await store.save(LabelDocument.text('a', 'first'));
    await store.save(LabelDocument.text('b', 'second'));
    final old = store.labels.value.last;
    await store.delete(old.id);
    await store.putBack([old]);
    expect(store.labels.value.map((l) => l.id), ['b', 'a']);
    expect(store.labels.value.last.updatedAt, old.updatedAt);
  });

  test('a simpler store keeps the order', () async {
    final store = MemoryLabelStore();
    await store.putBack([
      LabelDocument.text('a', 'first'),
      LabelDocument.text('b', 'second'),
    ]);
    expect(store.labels.value.map((l) => l.id), ['a', 'b']);
  });

  test('a picture that was cut off is written again', () async {
    final store = FileLabelStore(folder);
    await store.open();
    final bytes = Uint8List.fromList([1, 2, 3]);
    final id = await store.putImage(bytes);
    File('${folder.path}/images/$id').writeAsBytesSync([1]);
    await store.putImage(bytes);
    expect(await store.readImage(id), bytes);
  });

  test('pictures no label uses are gone after a restart', () async {
    final store = FileLabelStore(folder);
    await store.open();
    final used = await store.putImage(Uint8List.fromList([1, 2]));
    final unused = await store.putImage(Uint8List.fromList([3, 4]));
    await store.save(
      LabelDocument(
        id: 'a',
        elements: [
          ImageElement(
            id: 'i',
            box: const ElementBox(0, 0, 9, 9),
            imageId: used,
          ),
        ],
      ),
    );
    // Reading again is not a restart: something may still be undone.
    await store.open();
    expect(await store.readImage(unused), isNotNull);

    // A label that cannot be read may need any of them.
    final bad = File('${folder.path}/labels/bad.json')..writeAsStringSync('{');
    await FileLabelStore(folder).open();
    expect(await store.readImage(unused), isNotNull);

    bad.deleteSync();
    await FileLabelStore(folder).open();
    expect(await store.readImage(unused), isNull);
    expect(await store.readImage(used), isNotNull);
  });

  test('500 labels are read', () async {
    final store = FileLabelStore(folder);
    await store.open();
    await store.putBack([
      for (var i = 0; i < 500; i++) LabelDocument.text('l$i', 'Label $i'),
    ]);
    final again = FileLabelStore(folder);
    await again.open();
    expect(again.labels.value, hasLength(500));
  });
}
