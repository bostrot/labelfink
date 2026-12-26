import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/catalog/motif.dart';
import 'package:labelfink/core/catalog/motif_catalog.dart';
import 'package:labelfink/l10n/l10n.dart';

import '../features/motifs/many_motifs.dart';
import '../support/harness.dart';

void main() {
  late final Harness harness;
  setUpAll(() async => harness = await Harness.load());

  test('every motif has a name in every language', () {
    expect(harness.motifs.all, isNotEmpty);
    for (final motif in harness.motifs.all) {
      expect(motif.id, startsWith('${motif.category}-'));
      for (final language in languageNames.keys) {
        expect(
          harness.motifs.nameOf(motif.id, language),
          isNotEmpty,
          reason: '${motif.id} in $language',
        );
      }
    }
  });

  test('search finds by word, start of a word and in English', () {
    String first(String query, String language) =>
        harness.motifs.search(query, language).first.id;
    expect(first('Apfel', 'de'), 'food-apple');
    expect(first('apf', 'de'), 'food-apple');
    expect(first('apple', 'de'), 'food-apple');
    expect(first('café', 'fr'), 'kitchen-coffee');
    expect(first('cafe', 'fr'), 'kitchen-coffee');
    expect(harness.motifs.search('qqq', 'de'), isEmpty);
  });

  test('search works in every language', () {
    // What people type, with and without accents, and what must come first.
    for (final (query, language, id) in [
      ('cat', 'en', 'animals-cat'),
      ('red apple', 'en', 'food-apple'),
      ('Katze', 'de', 'animals-cat'),
      ('giesskanne', 'de', 'garden-watering-can'),
      ('ecureuil', 'fr', 'animals-squirrel'),
      ('écureuil', 'fr', 'animals-squirrel'),
      ('arbol', 'es', 'garden-tree'),
      ('arvore', 'pt', 'garden-tree'),
      ('苹果', 'zh', 'food-apple'),
      ('猫', 'zh', 'animals-cat'),
      ('सेब', 'hi', 'food-apple'),
      ('बिल्ली', 'hi', 'animals-cat'),
      ('تفاح', 'ar', 'food-apple'),
      ('قطه', 'ar', 'animals-cat'),
      ('القطة', 'ar', 'animals-cat'),
    ]) {
      final hits = harness.motifs.search(query, language);
      expect(hits, isNotEmpty, reason: '$query in $language');
      expect(hits.first.id, id, reason: '$query in $language');
    }
  });

  test('every motif is found by its own name', () {
    for (final language in languageNames.keys) {
      for (final motif in harness.motifs.all) {
        final name = harness.motifs.nameOf(motif.id, language);
        expect(
          harness.motifs.search(name, language),
          contains(motif),
          reason: '$name in $language',
        );
      }
    }
  });

  test('search forgives small typing mistakes', () {
    for (final (query, language, id) in [
      ('snwoman', 'en', 'seasons-snowman'),
      ('hedghog', 'en', 'animals-hedgehog'),
      ('butterlfy', 'en', 'animals-butterfly'),
      ('Apfle', 'de', 'food-apple'),
      ('Katse', 'de', 'animals-cat'),
      ('Weihnachtsbam', 'de', 'seasons-tree'),
      ('maripossa', 'es', 'animals-butterfly'),
      ('बिल्लि', 'hi', 'animals-cat'),
    ]) {
      final hits = harness.motifs.search(query, language);
      expect(hits, isNotEmpty, reason: '$query in $language');
      expect(hits.first.id, id, reason: '$query in $language');
    }
  });

  group('made-up words:', () {
    MotifCatalog catalog(Map<String, String> words, [String language = 'en']) =>
        MotifCatalog(
          motifs: [
            for (final id in words.keys)
              Motif(
                id: id,
                category: 'food',
                sourceId: 'own',
                width: 1,
                height: 1,
                shapes: const [],
              ),
          ],
          sources: const {},
          words: {language: words},
        );
    List<String> ids(MotifCatalog catalog, String query, String language) => [
      for (final motif in catalog.search(query, language)) motif.id,
    ];

    test('name before word, whole before start before middle', () {
      final some = catalog({
        'middle': 'oat, scatter',
        'start': 'big, catalog',
        'word': 'lion, cat',
        'name': 'cat, pet',
      });
      expect(ids(some, 'cat', 'en'), ['name', 'word', 'start', 'middle']);
    });

    test('mistakes count only when nothing fits', () {
      final some = catalog({'a': 'house', 'b': 'hose'});
      expect(ids(some, 'hose', 'en'), ['b']);
      expect(ids(some, 'huose', 'en'), ['a', 'b']);
      expect(ids(some, 'hxxse', 'en'), isEmpty);
    });

    test('German without umlaut keys', () {
      final some = catalog({'a': 'Möhre', 'b': 'Tür'}, 'de');
      expect(ids(some, 'moehre', 'de'), ['a']);
      expect(ids(some, 'Tuer', 'de'), ['b']);
    });

    test('Hindi nasal signs and dots', () {
      final some = catalog({'a': 'हिंदी', 'b': 'मेज़'}, 'hi');
      expect(ids(some, 'हिन्दी', 'hi'), ['a']);
      expect(ids(some, 'मेज', 'hi'), ['b']);
    });

    test('Chinese words put together freely', () {
      final some = catalog({'a': '苹果, 红色', 'b': '香蕉'}, 'zh');
      expect(ids(some, '红苹果', 'zh'), ['a']);
      expect(ids(some, '蓝苹果', 'zh'), isEmpty);
    });

    test('only spaces and signs show everything', () {
      final some = catalog({'a': 'cat', 'b': 'dog'});
      expect(ids(some, ' ,- ', 'en'), ['a', 'b']);
    });
  });

  test('1,500 motifs are searched at once', () {
    final many = manyMotifs(harness.motifs, 1500);
    expect(many.all, hasLength(1500));
    many.search('warm up', 'de');
    for (final query in [
      'a',
      'Apfel',
      'rot apf',
      'Weihnachtsbam',
      'qqqqqqqq',
    ]) {
      // The best of several, because the machine may be busy.
      var best = const Duration(days: 1);
      for (var i = 0; i < 7; i++) {
        final watch = Stopwatch()..start();
        many.search(query, 'de');
        if (watch.elapsed < best) best = watch.elapsed;
      }
      expect(best.inMilliseconds, lessThan(50), reason: query);
    }
  });

  test('everything that ships has a source and a licence text', () async {
    for (final motif in harness.motifs.all) {
      expect(harness.motifs.sources, contains(motif.sourceId));
    }
    final licenses = {
      for (final source in harness.motifs.sources.values) source.license,
      for (final font in harness.fonts.everything) font.license,
    };
    for (final license in licenses) {
      final text = await rootBundle.loadString('assets/licenses/$license.txt');
      expect(text, isNotEmpty);
    }
  });

  test('no font file is missing or left over', () {
    final listed = {for (final font in harness.fonts.everything) ...font.files};
    final there = {
      for (final file in Directory('assets/fonts/files').listSync())
        file.uri.pathSegments.last,
    };
    expect(there, listed);
  });
}
