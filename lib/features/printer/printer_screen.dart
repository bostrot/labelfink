import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../editor/media_picker.dart';
import 'connect_key.dart';
import 'printer_words.dart';

class PrinterScreen extends ConsumerWidget {
  const PrinterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.colors;
    final state = ref.watch(printerProvider);
    final service = ref.read(printerServiceProvider);
    final printer = state.printer;
    if (printer == null || !state.isConnected) {
      final busy = state.connection == PrinterConnection.connecting;
      final (title, hint) = awayWords(l10n, state);
      return Scaffold(
        appBar: AppBar(
          title: Text(
            printer == null ? l10n.printerTitle : printerName(l10n, printer),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: Notice(
                icon: Icons.print_disabled_rounded,
                title: busy ? l10n.printerConnecting : title,
                text: hint,
              ),
            ),
            const SafeArea(
              top: false,
              minimum: EdgeInsets.all(Gap.screen),
              child: ConnectKey(),
            ),
          ],
        ),
      );
    }
    Future<void> forget() async {
      await service.disconnect();
      await ref
          .read(settingsProvider.notifier)
          .change((s) => s.copyWith(printer: () => null));
      if (context.mounted) context.pop();
    }

    // No battery, roll or settings: there is no printer they could belong to.
    if (isPractice(printer)) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.practiceName)),
        body: ListView(
          padding: EdgeInsets.only(top: Gap.s, bottom: context.bottomRoom),
          children: [
            Sheet(
              children: [
                SheetRow(
                  icon: Icons.school_outlined,
                  title: l10n.practiceNothing,
                ),
              ],
            ),
            const SizedBox(height: Gap.l),
            Center(
              child: TextButton(
                onPressed: forget,
                child: Text(l10n.printerForget),
              ),
            ),
          ],
        ),
      );
    }
    final (title, hint) = statusWords(l10n, state.status);
    final fine = state.status == PrinterStatus.ready || state.status.isWorking;
    final battery = state.battery;
    final media = state.media;
    final config = state.config;
    final lowBattery = batteryIsLow(battery);
    Future<void> change(Future<void> setting) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await setting;
      } on Object {
        messenger.showSnackBar(SnackBar(content: Text(l10n.printerNotSaved)));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(printer.name),
        actions: [
          IconButton(
            tooltip: l10n.printerRefresh,
            onPressed: () => service.refresh().catchError((_) {}),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.only(top: Gap.s, bottom: context.bottomRoom),
        children: [
          Sheet(
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                child: SheetRow(
                  icon: fine
                      ? Icons.check_circle_rounded
                      : Icons.error_outline_rounded,
                  color: fine ? colors.good : colors.face,
                  title: title,
                  subtitle: hint,
                ),
              ),
              if (battery != null)
                SheetRow(
                  icon: batteryIcon(battery),
                  color: lowBattery ? colors.face : null,
                  title: battery.charging
                      ? l10n.printerCharging
                      : l10n.printerPercent(battery.percent),
                  subtitle: lowBattery
                      ? l10n.printerLowBatteryHint
                      : l10n.printerBattery,
                ),
              SheetRow(
                icon: Icons.sticky_note_2_rounded,
                title: media == null
                    ? l10n.printerNoTag
                    : mediaName(l10n, media),
                subtitle: media == null
                    ? l10n.printerNoTagHint
                    : [
                        l10n.printerRoll,
                        colorWord(l10n, media.color),
                      ].where((word) => word.isNotEmpty).join(' · '),
              ),
            ],
          ),
          if (config != null) ...[
            SectionTitle(l10n.printerSettings),
            Sheet(
              children: [
                MergeSemantics(
                  child: SheetRow(
                    title: l10n.printerBeep,
                    trailing: Switch(
                      value: config.beep,
                      onChanged: state.printing
                          ? null
                          : (on) => change(service.setBeep(on: on)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(Gap.l),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: Gap.m,
                    children: [
                      Text(
                        l10n.printerAutoOff,
                        style: context.text.titleMedium,
                      ),
                      Wrap(
                        spacing: Gap.s,
                        runSpacing: Gap.s,
                        children: [
                          for (final value in AutoOff.values)
                            ChoiceKey(
                              label: value.minutes == null
                                  ? l10n.printerNever
                                  : l10n.printerMinutes(value.minutes!),
                              selected: config.autoOff == value,
                              onTap: () {
                                if (state.printing) return;
                                change(service.setAutoOff(value));
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(Gap.screen),
              child: Text(
                l10n.printerFirmware(config.firmware),
                style: context.text.bodySmall,
              ),
            ),
          ],
          Center(
            child: TextButton(
              onPressed: forget,
              child: Text(l10n.printerForget),
            ),
          ),
        ],
      ),
    );
  }
}
