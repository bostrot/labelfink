import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/colors.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../../printer/ios_device.dart';
import 'license_text.dart';

/// What `assets/licenses/notices.json` adds to the lists of motifs and fonts.
class Notices {
  const Notices({this.sources = const {}, this.android = const []});

  /// Copyright lines of motif sources whose licence text does not name them.
  final Map<String, String> sources;

  /// Libraries for Android. Flutter only collects the licences of its own
  /// packages, not of what those bring along.
  final List<AndroidPart> android;

  static Future<Notices> load() async {
    final json = jsonDecode(
      await rootBundle.loadString('assets/licenses/notices.json', cache: false),
    ) as Map;
    return Notices(
      sources: (json['sources']! as Map).cast(),
      android: [
        for (final part in (json['android']! as List).cast<Map>())
          (
            name: part['name']! as String,
            author: part['author']! as String,
            license: part['license']! as String,
            copyright: part['copyright'] as String? ?? '',
          ),
      ],
    );
  }
}

typedef AndroidPart = ({
  String name,
  String author,
  String license,
  String copyright,
});

/// Flutter, its packages and the Android libraries.
class ProgramPartsScreen extends StatefulWidget {
  const ProgramPartsScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const ProgramPartsScreen()));

  @override
  State<ProgramPartsScreen> createState() => _ProgramPartsScreenState();
}

class _ProgramPartsScreenState extends State<ProgramPartsScreen> {
  late final _loaded = (_packages(), Notices.load()).wait;

  static Future<List<(String, List<LicenseEntry>)>> _packages() async {
    final byName = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final name in entry.packages) {
        (byName[name] ??= []).add(entry);
      }
    }
    return [
      for (final name
          in byName.keys.toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())))
        (name, byName[name]!),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.licensesCode)),
    body: FutureBuilder(
      future: _loaded,
      builder: (context, loaded) {
        final data = loaded.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final (packages, notices) = data;
        return ListView(
          padding: EdgeInsets.only(bottom: context.bottomRoom),
          children: [
            // They are not inside the app for iPhone and iPad.
            if (!onIos) ...[
              SectionTitle(context.l10n.licensesAndroid),
              Sheet(
                children: [
                  for (final part in notices.android)
                    SheetRow(
                      title: part.name,
                      subtitle: '${part.author} · ${part.license}',
                      onTap: () => LicenseTextScreen.open(
                        context,
                        title: part.name,
                        notes: [part.author, part.copyright],
                        load: () => LicenseTextScreen.bundled(part.license),
                      ),
                    ),
                ],
              ),
            ],
            const SectionTitle('Flutter'),
            Sheet(
              children: [
                for (final (name, entries) in packages)
                  SheetRow(
                    title: name,
                    onTap: () => LicenseTextScreen.open(
                      context,
                      title: name,
                      load: () async => [
                        for (final entry in entries) ...entry.paragraphs,
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
