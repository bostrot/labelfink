import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/catalog/motif.dart';
import '../../design/colors.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import 'license_text.dart';
import 'program_parts_screen.dart';

final _noticesProvider = FutureProvider((ref) => Notices.load());

/// Whose drawings, fonts and code are in the app.
class LicensesScreen extends ConsumerWidget {
  const LicensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sources = ref.watch(motifCatalogProvider).sources.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final fonts = ref.watch(fontCatalogProvider).everything.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final notices = ref.watch(_noticesProvider).value ?? const Notices();

    SheetRow source(AssetSource source) => SheetRow(
      title: source.name,
      subtitle: '${source.author} · ${source.license}',
      onTap: () => LicenseTextScreen.open(
        context,
        title: source.name,
        notes: [
          source.author,
          notices.sources[source.id] ?? '',
          if (source.id != 'own') l10n.licensesConverted,
          source.url,
        ],
        load: () => LicenseTextScreen.bundled(source.license),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsLicenses)),
      body: ListView(
        padding: EdgeInsets.only(bottom: context.bottomRoom),
        children: [
          Sheet(
            children: [
              SheetRow(
                title: 'Labelfink',
                subtitle: 'AGPL-3.0-only',
                onTap: () => LicenseTextScreen.open(
                  context,
                  title: 'Labelfink',
                  notes: [l10n.aboutFree],
                  load: () => LicenseTextScreen.bundled('AGPL-3.0-only'),
                ),
              ),
              SheetRow(
                title: l10n.licensesCode,
                onTap: () => ProgramPartsScreen.open(context),
              ),
            ],
          ),
          SectionTitle(l10n.licensesMotifs),
          Sheet(
            children: [
              for (final item in sources)
                if (item.id != 'cldr') source(item),
            ],
          ),
          if (sources.any((item) => item.id == 'cldr')) ...[
            SectionTitle(l10n.licensesWords),
            Sheet(
              children: [
                for (final item in sources)
                  if (item.id == 'cldr') source(item),
              ],
            ),
          ],
          SectionTitle(l10n.licensesFonts),
          Sheet(
            children: [
              for (final font in fonts)
                SheetRow(
                  title: font.name,
                  subtitle: '${font.author} · ${font.license}',
                  onTap: () => LicenseTextScreen.open(
                    context,
                    title: font.name,
                    notes: [
                      font.copyright.isEmpty ? font.author : font.copyright,
                      l10n.licensesCut,
                      font.url,
                    ],
                    load: () => LicenseTextScreen.bundled(font.license),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
