import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/app/routes.dart';
import 'package:labelfink/features/settings/program_parts_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/harness.dart';

List<File> _json(String folder) => [
  for (final file in Directory(folder).listSync().whereType<File>())
    if (file.path.endsWith('.json')) file,
];

/// Straight from the files, not through the catalogs: a source the app does
/// not read would otherwise go unnoticed.
Map<String, Map<String, Object?>> _sources() => {
  for (final file in _json('assets/motifs'))
    for (final MapEntry(:key, :value)
        in ((jsonDecode(file.readAsStringSync()) as Map)['sources']! as Map)
            .entries)
      key as String: (value as Map).cast(),
};

List<Map<String, Object?>> _fonts() => [
  for (final file in _json('assets/fonts'))
    for (final font in jsonDecode(file.readAsStringSync()) as List)
      (font as Map).cast(),
];

void main() {
  late final Harness harness;
  late final Notices notices;
  setUpAll(() async {
    harness = await Harness.load();
    notices = await Notices.load();
    LicenseRegistry.addLicense(
      () => Stream.fromIterable(const [
        LicenseEntryWithLineBreaks(['beta', 'Alpha'], 'Shared words.'),
        LicenseEntryWithLineBreaks(['beta'], 'More words.'),
      ]),
    );
  });

  test('every licence that is named has its text', () {
    final named = {
      for (final source in _sources().values) source['license']! as String,
      for (final font in _fonts()) font['license']! as String,
      for (final part in notices.android) part.license,
    };
    for (final license in named) {
      final file = File('assets/licenses/$license.txt');
      expect(file.existsSync(), isTrue, reason: license);
      expect(file.lengthSync(), greaterThan(500), reason: license);
    }
  });

  test('every source and font has a copyright line', () {
    for (final MapEntry(key: id, value: source) in _sources().entries) {
      // Our own, or the project gives no line of its own.
      if (id == 'own' || id == 'mdi') continue;
      final text = File('assets/licenses/${source['license']}.txt')
          .readAsStringSync();
      expect(
        notices.sources.containsKey(id) ||
            text.contains('(c) ') && text.contains('${source['name']}') ||
            text.contains('© ') && text.contains('${source['author']}'),
        isTrue,
        reason: id,
      );
    }
    for (final font in _fonts()) {
      expect(font['copyright'], isNotEmpty, reason: '${font['name']}');
    }
  });

  testWidgets('every source in assets is shown', (tester) async {
    final app = await harness.pump(
      tester,
      at: Routes.licenses,
      // High enough to build the whole list.
      size: const Size(412, 8000),
      pixels: 1,
    );
    final rows = [..._sources().values, ..._fonts()];
    expect(rows.length, greaterThan(40));
    for (final row in rows) {
      expect(find.text(row['name']! as String), findsWidgets);
      expect(
        find.text('${row['author']} · ${row['license']}'),
        findsWidgets,
        reason: '${row['name']}',
      );
    }
    expect(find.text('Search words'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a licence shows its copyright, change and text', (tester) async {
    final app = await harness.pump(tester, at: Routes.licenses);
    Future<void> open(String name) async {
      await tester.scrollUntilVisible(
        find.text(name),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text(name));
      await tester.pump();
      await tester.tap(find.text(name));
      await app.settle(tester);
    }

    Future<void> back() async {
      await tester.pageBack();
      await app.settle(tester);
    }

    await open('Unicode CLDR (search words)');
    expect(find.text('Unicode, Inc.'), findsOneWidget);
    expect(find.text('UNICODE LICENSE V3'), findsOneWidget);
    expect(find.textContaining('Copyright © 2015'), findsOneWidget);
    await back();

    await open('Anton');
    expect(find.textContaining('The Anton Project Authors'), findsOneWidget);
    expect(find.textContaining('Cut down'), findsOneWidget);
    expect(find.textContaining('SIL Open Font License'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('program parts: Android libraries and packages', (tester) async {
    final app = await harness.pump(tester, at: Routes.licenses);
    await tester.tap(find.text('Program parts'));
    await app.settle(tester);
    for (final part in notices.android) {
      expect(find.text(part.name), findsOneWidget);
    }
    await tester.scrollUntilVisible(
      find.text('beta'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      tester.getTopLeft(find.text('Alpha')).dy,
      lessThan(tester.getTopLeft(find.text('beta')).dy),
    );
    await tester.tap(find.text('beta'));
    await app.settle(tester);
    expect(find.text('Shared words.'), findsOneWidget);
    expect(find.text('More words.'), findsOneWidget);
    await app.close(tester);
  });
}
