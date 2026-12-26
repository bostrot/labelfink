import 'dart:convert';
import 'dart:io';

/// Writes docs/credits.md from what is in assets/.
///
///     dart run tool/credits.dart           write
///     dart run tool/credits.dart --check   fail when the file is out of date
void main(List<String> arguments) {
  final sources = <String, Map<String, Object?>>{};
  for (final file in _json('assets/motifs')) {
    final pack = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    (pack['sources']! as Map<String, Object?>).forEach(
      (id, source) => sources[id] = source! as Map<String, Object?>,
    );
  }
  final fonts = [
    for (final file in _json('assets/fonts'))
      ...(jsonDecode(file.readAsStringSync()) as List)
          .cast<Map<String, Object?>>(),
  ]..sort((a, b) => (a['name']! as String).compareTo(b['name']! as String));

  final text = StringBuffer('''
# Credits

Written by `dart run tool/credits.dart`; do not edit. The full licence texts
are in `assets/licenses/`. The app shows the same list under Settings, together
with the licences of all program parts.

## Motifs and search words

| Source | By | Licence |
| --- | --- | --- |
''');
  for (final id in sources.keys.toList()..sort()) {
    final source = sources[id]!;
    text.writeln(
      '| ${_link(source)} | ${source['author']} | ${_license(source)} |',
    );
  }
  text.write('''

## Fonts

Cut down to the letters the app needs, so the files differ from the originals.

| Font | By | Licence |
| --- | --- | --- |
''');
  for (final font in fonts) {
    text.writeln('| ${_link(font)} | ${font['author']} | ${_license(font)} |');
  }

  text.write('''

## Pictures

The app icon and the start screen are drawn for Labelfink, all from
`tool/brand/finch.svg`. The pictures of the app in `docs/images/` are made by
`tool/pictures/store_test.dart` with the motifs and fonts above. All are under
the [AGPL-3.0-only](../assets/licenses/AGPL-3.0-only.txt) like the app.

## Program parts

The packages named in `pubspec.yaml`. What they need themselves is under
BSD-3-Clause, MIT, Apache-2.0 or, for Linux only and not in the app, MPL-2.0.
`pubspec.lock` has the full list, the app shows every licence text.

| Package | Licence |
| --- | --- |
''');
  for (final name in _packages()) {
    final license = _packageLicenses[name];
    if (license == null) {
      throw StateError('Add the licence of $name to tool/credits.dart');
    }
    text.writeln('| [$name](https://pub.dev/packages/$name) | $license |');
  }
  final notices = jsonDecode(
    File('assets/licenses/notices.json').readAsStringSync(),
  ) as Map<String, Object?>;
  text.write('''

Android also brings these along:

| Part | By | Licence |
| --- | --- | --- |
''');
  for (final part
      in (notices['android']! as List).cast<Map<String, Object?>>()) {
    text.writeln('| ${part['name']} | ${part['author']} | ${_license(part)} |');
  }

  final target = File('docs/credits.md');
  if (!arguments.contains('--check')) {
    target.writeAsStringSync('$text');
  } else if (!target.existsSync() || target.readAsStringSync() != '$text') {
    stderr.writeln('docs/credits.md is old: run dart run tool/credits.dart');
    exitCode = 1;
  }
}

/// Read from the LICENSE file of each package.
const _packageLicenses = {
  'barcode': 'Apache-2.0',
  'file_selector': 'BSD-3-Clause',
  'flutter_riverpod': 'MIT',
  'go_router': 'BSD-3-Clause',
  'image_picker': 'Apache-2.0, BSD-3-Clause',
  'intl': 'BSD-3-Clause',
  'material_ui': 'BSD-3-Clause',
  'package_info_plus': 'BSD-3-Clause',
  'path': 'BSD-3-Clause',
  'path_parsing': 'MIT',
  'path_provider': 'BSD-3-Clause',
  'share_plus': 'BSD-3-Clause',
  'shared_preferences': 'BSD-3-Clause',
  'universal_ble': 'BSD-3-Clause',
  'url_launcher': 'BSD-3-Clause',
};

/// What `dependencies:` in pubspec.yaml names, without the parts of Flutter.
List<String> _packages() {
  final lines = File('pubspec.yaml').readAsLinesSync();
  final start = lines.indexOf('dependencies:') + 1;
  return [
    for (final line
        in lines
            .skip(start)
            .takeWhile((line) => line.isEmpty || line.startsWith(' ')))
      if (RegExp(r'^  (\w+): \S').firstMatch(line) case final match?)
        match.group(1)!,
  ];
}

List<File> _json(String folder) => [
  for (final file in Directory(folder).listSync().whereType<File>())
    if (file.path.endsWith('.json')) file,
]..sort((a, b) => a.path.compareTo(b.path));

String _link(Map<String, Object?> source) {
  final url = source['url'] as String? ?? '';
  return url.isEmpty ? '${source['name']}' : '[${source['name']}]($url)';
}

String _license(Map<String, Object?> source) {
  final id = source['license']! as String;
  if (!File('assets/licenses/$id.txt').existsSync()) {
    throw StateError('assets/licenses/$id.txt is missing');
  }
  return '[$id](../assets/licenses/$id.txt)';
}
