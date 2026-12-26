import 'package:material_ui/material_ui.dart';

import '../../core/model/label_media.dart';
import '../../design/colors.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';

/// What the screens call [printer].
String printerName(AppL10n l10n, FoundPrinter printer) =>
    isPractice(printer) ? l10n.practiceName : printer.name;

/// Title and what to do, for every state the printer can report.
(String, String) statusWords(AppL10n l10n, PrinterStatus status) =>
    switch (status) {
      PrinterStatus.ready => (l10n.printerReady, l10n.printerReadyHint),
      PrinterStatus.lidOpen => (l10n.printerLidOpen, l10n.printerLidOpenHint),
      PrinterStatus.feeding ||
      PrinterStatus.busy ||
      PrinterStatus.paused => (l10n.printerBusy, l10n.printerBusyHint),
      PrinterStatus.paperError => (
        l10n.printerPaperError,
        l10n.printerPaperErrorHint,
      ),
      PrinterStatus.noPaper || PrinterStatus.outOfPaper => (
        l10n.printerNoPaper,
        l10n.printerNoPaperHint,
      ),
      PrinterStatus.lowBattery || PrinterStatus.noPower => (
        l10n.printerLowBattery,
        l10n.printerLowBatteryHint,
      ),
      PrinterStatus.overheated => (l10n.printerHot, l10n.printerHotHint),
      PrinterStatus.unknown => (l10n.printerUnknown, l10n.printerUnknownHint),
    };

String colorWord(AppL10n l10n, MediaColor color) => switch (color) {
  MediaColor.white => l10n.mediaWhite,
  MediaColor.transparent => l10n.mediaTransparent,
  MediaColor.pink => l10n.mediaPink,
  MediaColor.blue => l10n.mediaBlue,
  MediaColor.yellow => l10n.mediaYellow,
  MediaColor.unknown => '',
};

/// The printer is away: what to do, and whether the app does its part.
(String, String) awayWords(AppL10n l10n, PrinterState state) => (
  l10n.printerAway,
  state.seeking ? l10n.printerAwaySelf : l10n.printerAwayHint,
);

/// Below this it is time for the cable.
bool batteryIsLow(BatteryLevel? battery) =>
    battery != null && !battery.charging && battery.percent <= 15;

IconData batteryIcon(BatteryLevel battery) => battery.charging
    ? Icons.battery_charging_full_rounded
    : switch (battery.percent) {
        <= 15 => Icons.battery_alert_rounded,
        <= 40 => Icons.battery_3_bar_rounded,
        <= 80 => Icons.battery_5_bar_rounded,
        _ => Icons.battery_full_rounded,
      };

/// Printer and state in a few words, at the top of the home screen.
class PrinterPill extends StatelessWidget {
  const PrinterPill({required this.state, required this.onTap, super.key});

  final PrinterState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    // With large letters the state itself needs all the room.
    final roomy = MediaQuery.textScalerOf(context).scale(10) < 15;
    final practice = state.isConnected && isPractice(state.printer);
    final (text, dot) = switch (state.connection) {
      PrinterConnection.none => (l10n.printerNone, colors.inkSoft),
      PrinterConnection.connecting => (l10n.printerConnecting, colors.wing),
      PrinterConnection.lost => (l10n.printerAway, colors.face),
      PrinterConnection.connected when practice => (
        l10n.practiceName,
        colors.inkSoft,
      ),
      PrinterConnection.connected => (
        statusWords(l10n, state.status).$1,
        state.status == PrinterStatus.ready || state.status.isWorking
            ? colors.good
            : colors.face,
      ),
    };
    // A button of its own, not one sentence with what stands next to it.
    return Semantics(
      container: true,
      button: true,
      child: Material(
        color: colors.sheet,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.l),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 10),
                  ),
                  const SizedBox(width: Gap.s),
                  Flexible(
                    child: Text(
                      text,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall,
                    ),
                  ),
                  if (roomy &&
                      !practice &&
                      state.isConnected &&
                      state.battery != null) ...[
                    const SizedBox(width: Gap.m),
                    Icon(
                      batteryIcon(state.battery!),
                      size: 18,
                      color: colors.inkSoft,
                    ),
                    Text(
                      l10n.printerPercent(state.battery!.percent),
                      style: context.text.labelMedium!.copyWith(
                        color: colors.inkSoft,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
