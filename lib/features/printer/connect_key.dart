import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../design/keys.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';

/// The main key while no printer is there: reaches for the known one, or
/// leads to the search.
class ConnectKey extends ConsumerWidget {
  const ConnectKey({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final busy = ref.watch(
      printerProvider.select(
        (state) => state.connection == PrinterConnection.connecting,
      ),
    );
    final known = ref.watch(settingsProvider.select((s) => s.printer));
    void search() => context.push(Routes.connect);

    Future<void> connect(FoundPrinter printer) async {
      final service = ref.read(printerServiceProvider);
      final messenger = ScaffoldMessenger.of(context);
      try {
        if (isPractice(printer) ||
            await service.readiness(ask: true) == TransportReadiness.ready) {
          await service.connect(printer);
        } else if (context.mounted) {
          // That screen explains what is missing.
          search();
        }
      } on Object {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '${l10n.connectFailedTitle}. ${l10n.connectFailedText}',
            ),
          ),
        );
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyButton(
          tone: KeyTone.main,
          expand: true,
          icon: Icons.bluetooth_rounded,
          busy: busy,
          label: busy ? l10n.printerConnecting : l10n.printerConnect,
          onPressed: known == null ? search : () => connect(known),
        ),
        if (known != null && !busy)
          TextButton(onPressed: search, child: Text(l10n.printerOther)),
      ],
    );
  }
}
