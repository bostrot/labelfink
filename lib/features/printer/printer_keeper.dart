import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../printer/ios_device.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../../printer/screen_light.dart';

/// Keeps the connection to the known printer while the app is in sight, and
/// leaves the printer alone while it is not. Shows only its [child].
///
/// iOS stops an app soon after it went out of sight. A label on its way is
/// finished first, and no further one is begun when time runs out. So the
/// screen stays on while a job runs: locking counts as out of sight.
class PrinterKeeper extends ConsumerStatefulWidget {
  const PrinterKeeper({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<PrinterKeeper> createState() => _PrinterKeeperState();
}

class _PrinterKeeperState extends ConsumerState<PrinterKeeper> {
  late final AppLifecycleListener _life;
  bool _away = false;
  Timer? _timeIsUp;
  bool _lit = false;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onShow: _keep, onHide: _rest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// At the start the printer is most likely on: connect at once, not after
  /// the first pause.
  Future<void> _start() async {
    if (!mounted) return;
    final printer = ref.read(settingsProvider).printer;
    final service = ref.read(printerServiceProvider);
    if (printer == null) return;
    if (service.state.value.connection == PrinterConnection.none) {
      try {
        if (isPractice(printer) ||
            await service.readiness() == TransportReadiness.ready) {
          await service.connect(printer);
        }
      } on Object catch (error) {
        debugPrint('Printer not reached: $error');
      }
    }
    // Unless another one was chosen, or the app was left, in the meantime.
    if (mounted && ref.read(settingsProvider).printer == printer && !_away) {
      service.keep(printer);
    }
  }

  void _rest() {
    _away = true;
    final service = ref.read(printerServiceProvider)..rest();
    if (!onIos || !service.state.value.printing) return;
    _timeIsUp?.cancel();
    _timeIsUp = Timer(IosDevice.backgroundTime, service.stopPrinting);
  }

  void _keep() {
    if (!mounted) return;
    _away = false;
    _timeIsUp?.cancel();
    final printer = ref.read(settingsProvider).printer;
    if (printer != null) ref.read(printerServiceProvider).keep(printer);
  }

  @override
  void dispose() {
    _life.dispose();
    _timeIsUp?.cancel();
    if (_lit) unawaited(ScreenLight.keepOn(on: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(printerProvider.select((state) => state.printing), (_, now) {
      _lit = now;
      unawaited(ScreenLight.keepOn(on: now));
      if (!now) _timeIsUp?.cancel();
    });
    // The roll is looked at once more after the job.
    ref.listen(
      printerProvider.select((state) => state.printing || state.settling),
      (_, now) =>
          unawaited(now ? IosDevice.beginPrinting() : IosDevice.endPrinting()),
    );
    return widget.child;
  }
}
