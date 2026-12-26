import 'dart:convert';
import 'dart:io';

/// Puts the translations together and generates `AppL10n`.
///
///     dart run tool/l10n.dart           merge, check, generate
///     dart run tool/l10n.dart --check   only merge and check
///
/// Every feature has its own folder in lib/l10n/parts with one file per
/// language. Keys start with the name of the folder, so two features cannot
/// get into each other's way. English carries the descriptions.
const languages = ['en', 'de', 'zh', 'hi', 'es', 'ar', 'fr', 'pt'];

Future<void> main(List<String> arguments) async {
  final merged = {
    for (final language in languages) language: <String, Object?>{},
  };
  final problems = <String>[];
  final folders =
      Directory('lib/l10n/parts').listSync().whereType<Directory>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final folder in folders) {
    final name = folder.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
    final parts = <String, Map<String, Object?>>{};
    for (final language in languages) {
      final file = File('${folder.path}/$language.arb');
      if (!file.existsSync()) {
        problems.add('$name: $language.arb is missing');
        continue;
      }
      parts[language] = (jsonDecode(file.readAsStringSync()) as Map)
          .cast<String, Object?>();
    }
    final english = parts['en'] ?? const {};
    final keys = english.keys.where((key) => !key.startsWith('@')).toSet();
    for (final key in keys) {
      if (!key.startsWith(name)) {
        problems.add('$name: "$key" has to start with "$name"');
      }
      if (!english.containsKey('@$key')) {
        problems.add('$name: "$key" has no description');
      }
    }
    for (final MapEntry(key: language, value: part) in parts.entries) {
      final own = part.keys.where((key) => !key.startsWith('@')).toSet();
      for (final key in keys.difference(own)) {
        problems.add('$name/$language: "$key" is missing');
      }
      for (final key in own.difference(keys)) {
        problems.add('$name/$language: "$key" is not in English');
      }
      for (final key in own.intersection(keys)) {
        final names =
            ((english['@$key'] as Map?)?['placeholders'] as Map?)?.keys ??
            const [];
        for (final placeholder in names) {
          if (!(part[key]! as String).contains('{$placeholder')) {
            problems.add('$name/$language: "$key" lacks {$placeholder}');
          }
        }
        if ((part[key]! as String).trim().isEmpty) {
          problems.add('$name/$language: "$key" is empty');
        }
      }
      for (final key in own) {
        if (merged[language]!.containsKey(key)) {
          problems.add('$name/$language: "$key" is also in another folder');
        }
      }
      merged[language]!.addAll(part);
    }
  }
  if (problems.isNotEmpty) {
    problems.forEach(stderr.writeln);
    exitCode = 1;
    return;
  }
  final out = Directory('lib/l10n/arb')..createSync(recursive: true);
  for (final language in languages) {
    File('${out.path}/app_$language.arb').writeAsStringSync(
      const JsonEncoder.withIndent('  ')
          .convert({'@@locale': language, ...merged[language]!}),
    );
  }
  stdout.writeln(
    '${merged['en']!.length ~/ 2} texts in ${languages.length} languages',
  );
  if (arguments.contains('--check')) return;
  // No l10n.yaml: with one, every `pub get` would want the merged files first.
  final result = await Process.run('flutter', [
    'gen-l10n',
    '--arb-dir=lib/l10n/arb',
    '--template-arb-file=app_en.arb',
    '--output-localization-file=app_l10n.dart',
    '--output-class=AppL10n',
    '--output-dir=lib/l10n/gen',
    '--no-nullable-getter',
    '--use-escaping',
    '--required-resource-attributes',
  ], runInShell: true);
  stdout.write(result.stdout);
  stderr.write(result.stderr);
  exitCode = result.exitCode;
}
