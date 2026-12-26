import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/pieces.dart';
import '../../design/reading_width.dart';
import '../../l10n/l10n.dart';
import '../../printer/ios_device.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';

class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key});

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  StreamSubscription<List<FoundPrinter>>? _scan;
  TransportReadiness? _readiness;
  List<FoundPrinter> _found = const [];
  bool _searching = true;
  FoundPrinter? _failed;
  bool _connecting = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // Back from the phone's settings, where Bluetooth was switched on. Does
    // not ask: the question itself hides the app for a moment.
    _life = AppLifecycleListener(
      onResume: () {
        if ((_readiness ?? TransportReadiness.ready) !=
            TransportReadiness.ready) {
          unawaited(_search(ask: false));
        }
      },
    );
    unawaited(_search());
  }

  Future<TransportReadiness> _ready({required bool ask}) async {
    try {
      return await ref.read(printerServiceProvider).readiness(ask: ask);
    } on Object catch (error) {
      debugPrint('Bluetooth does not answer: $error');
      return TransportReadiness.unsupported;
    }
  }

  Future<void> _search({bool ask = true}) async {
    await _scan?.cancel();
    if (!mounted) return;
    setState(() {
      _searching = true;
      _found = const [];
      _failed = null;
    });
    final readiness = await _ready(ask: ask);
    if (!mounted) return;
    setState(() => _readiness = readiness);
    if (readiness != TransportReadiness.ready) return;
    void stop() {
      if (mounted) setState(() => _searching = false);
    }

    _scan = ref
        .read(printerServiceProvider)
        .scan()
        .listen(
          (found) {
            if (mounted) setState(() => _found = found);
          },
          onError: (_) => stop(),
          onDone: stop,
        );
  }

  Future<void> _connect(FoundPrinter printer) async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _searching = false;
      _failed = null;
    });
    await _scan?.cancel();
    if (!mounted) return;
    try {
      await ref.read(printerServiceProvider).connect(printer);
      await ref
          .read(settingsProvider.notifier)
          .change((s) => s.copyWith(printer: () => printer, introDone: true));
      _leave();
    } on Object {
      if (mounted) {
        setState(() {
          _failed = printer;
          _connecting = false;
        });
      }
    }
  }

  void _leave() {
    if (!mounted) return;
    context.canPop() ? context.pop() : context.go(Routes.home);
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_scan?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(printerProvider);
    final known = ref.watch(settingsProvider.select((s) => s.printer));
    // The known printer woke up and connected by itself meanwhile.
    ref.listen(printerProvider.select((s) => s.isConnected), (_, connected) {
      if (connected && !_connecting) _leave();
    });
    final blocked = switch (_readiness) {
      TransportReadiness.bluetoothOff => (
        l10n.connectOffTitle,
        l10n.connectOffText,
      ),
      TransportReadiness.noPermission => (
        l10n.connectPermissionTitle,
        onIos ? l10n.iosPermission : l10n.connectPermissionText,
      ),
      TransportReadiness.unsupported => (
        l10n.connectUnsupportedTitle,
        l10n.connectUnsupportedText,
      ),
      _ => null,
    };
    // iOS asks only once; after that only its Settings help.
    final toSettings = onIos && _readiness == TransportReadiness.noPermission;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.connectTitle)),
      body: blocked != null
          ? Notice(
              icon: Icons.bluetooth_disabled_rounded,
              trouble: true,
              title: blocked.$1,
              text: blocked.$2,
              action: toSettings ? l10n.iosSettings : l10n.connectRetry,
              onAction: toSettings ? IosDevice.openSettings : _search,
            )
          : !_searching && _found.isEmpty
          ? Column(
              children: [
                Expanded(
                  child: Notice(
                    icon: Icons.print_disabled_rounded,
                    title: l10n.connectNoneTitle,
                    text: l10n.connectNoneText,
                    action: l10n.connectRetry,
                    onAction: _search,
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: Gap.screen),
                  child: ReadingWidth(
                    child: Sheet(
                      children: [
                        SheetRow(
                          icon: Icons.school_outlined,
                          title: l10n.practiceTry,
                          subtitle: l10n.practiceNothing,
                          onTap: () => _connect(practicePrinter),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(Gap.screen),
                  child: Text(l10n.connectHint, style: context.text.bodyLarge),
                ),
                if (_failed != null) ...[
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Sheet(
                      children: [
                        SheetRow(
                          icon: Icons.error_outline_rounded,
                          color: context.colors.face,
                          title: l10n.connectFailedTitle,
                          subtitle: l10n.connectFailedText,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Gap.l),
                ],
                if (_found.isNotEmpty)
                  Sheet(
                    children: [
                      for (final printer in _found)
                        SheetRow(
                          icon: Icons.print_rounded,
                          title: printer.name,
                          subtitle: printer == known
                              ? l10n.connectKnown
                              : printer == _found.first
                              ? l10n.connectNearest
                              : null,
                          trailing:
                              state.connection ==
                                      PrinterConnection.connecting &&
                                  state.printer == printer
                              ? const SizedBox.square(
                                  dimension: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                  ),
                                )
                              : null,
                          onTap: () => _connect(printer),
                        ),
                    ],
                  ),
                const SizedBox(height: Gap.xl),
                if (_searching)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                      const SizedBox(width: Gap.m),
                      Text(
                        l10n.connectSearching,
                        style: context.text.bodyMedium,
                      ),
                    ],
                  )
                else if (!_connecting)
                  Center(
                    child: KeyButton(
                      label: l10n.connectRetry,
                      icon: Icons.refresh_rounded,
                      onPressed: _search,
                    ),
                  ),
              ],
            ),
    );
  }
}
