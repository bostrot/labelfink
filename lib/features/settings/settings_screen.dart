import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../first_print/first_print_screen.dart';
import '../print/print_screen.dart';
import '../printer/practice.dart';
import '../printer/printer_words.dart';
import 'about_screen.dart';
import 'usual_media.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final change = ref.read(settingsProvider.notifier).change;
    return Scaffold(
      appBar: AppBar(titleSpacing: Gap.screen, title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: EdgeInsets.only(bottom: context.bottomRoom),
        children: [
          Sheet(
            children: [
              SheetRow(
                icon: Icons.print_rounded,
                title: switch (settings.printer) {
                  null => l10n.printerNone,
                  final printer => printerName(l10n, printer),
                },
                subtitle: l10n.printerTitle,
                onTap: () => context.push(
                  settings.printer == null ? Routes.connect : Routes.printer,
                ),
              ),
              // While practising, the row above is the way to it.
              if (!isPractice(settings.printer))
                SheetRow(
                  // Without it in very large letters: the long word needs the
                  // room.
                  icon: MediaQuery.textScalerOf(context).scale(10) > 15
                      ? null
                      : Icons.school_outlined,
                  title: l10n.practiceName,
                  subtitle: l10n.practiceNothing,
                  onTap: () async {
                    await startPractice(ref);
                    if (context.mounted) await context.push(Routes.printer);
                  },
                ),
              const UsualMediaRow(),
              Semantics(
                container: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Gap.l,
                    Gap.l,
                    Gap.l,
                    Gap.s,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsDarkness,
                        style: context.text.titleMedium,
                      ),
                      Text(
                        l10n.settingsDarknessHint,
                        style: context.text.bodySmall,
                      ),
                      DarknessSlider(
                        value: settings.density,
                        onChanged: (value) =>
                            change((s) => s.copyWith(density: value)),
                      ),
                    ],
                  ),
                ),
              ),
              SheetRow(
                icon: Icons.straighten_rounded,
                title: l10n.firstprintTitle,
                subtitle: l10n.firstprintHint,
                onTap: () => FirstPrintScreen.open(context),
              ),
            ],
          ),
          SectionTitle(l10n.settingsLook),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
            child: Wrap(
              spacing: Gap.s,
              runSpacing: Gap.s,
              children: [
                for (final (mode, name) in [
                  (ThemeMode.system, l10n.settingsSystem),
                  (ThemeMode.light, l10n.settingsLight),
                  (ThemeMode.dark, l10n.settingsDark),
                ])
                  ChoiceKey(
                    label: name,
                    selected: settings.themeMode == mode,
                    onTap: () => change((s) => s.copyWith(themeMode: mode)),
                  ),
              ],
            ),
          ),
          SectionTitle(l10n.settingsLanguage),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
            child: Wrap(
              spacing: Gap.s,
              runSpacing: Gap.s,
              children: [
                ChoiceKey(
                  label: l10n.settingsSystem,
                  selected: settings.language == null,
                  onTap: () => change((s) => s.copyWith(language: () => null)),
                ),
                for (final entry in languageNames.entries)
                  ChoiceKey(
                    label: entry.value,
                    selected: settings.language == entry.key,
                    onTap: () =>
                        change((s) => s.copyWith(language: () => entry.key)),
                  ),
              ],
            ),
          ),
          SectionTitle(l10n.settingsAbout),
          Sheet(
            children: [
              SheetRow(
                title: l10n.aboutApp,
                onTap: () => AboutScreen.open(context),
              ),
              SheetRow(
                title: l10n.aboutPrivacyTitle,
                subtitle: l10n.aboutPrivacy,
                onTap: () => PrivacyScreen.open(context),
              ),
              SheetRow(
                title: l10n.settingsLicenses,
                subtitle: l10n.settingsLicensesHint,
                onTap: () => context.push(Routes.licenses),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(Gap.screen),
            child: Text(l10n.aboutUnaffiliated, style: context.text.bodySmall),
          ),
        ],
      ),
    );
  }
}
