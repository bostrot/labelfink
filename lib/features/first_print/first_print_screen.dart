import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../../printer/ios_device.dart';
import '../../printer/bluetooth/link_details.dart';
import '../../printer/printer_service.dart';
import '../editor/media_picker.dart';
import '../printer/printer_words.dart';
import 'first_print_report.dart';
import 'first_print_session.dart';
import 'pattern_view.dart';
import 'report_screen.dart';

/// Four steps that find out how a real printer behaves, and a report about
/// it. See docs/protocol.md, "What only a real P21 can show".
class FirstPrintScreen extends ConsumerStatefulWidget {
  const FirstPrintScreen({super.key});

  /// Over everything, also over the bar at the bottom.
  static Future<void> open(BuildContext context) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => const FirstPrintScreen()));

  @override
  ConsumerState<FirstPrintScreen> createState() => _FirstPrintScreenState();
}

class _FirstPrintScreenState extends ConsumerState<FirstPrintScreen> {
  late final PrinterService _service;
  late final FirstPrintSession _session;
  final _textLabel = FirstPrintSession.textLabel;
  StreamSubscription<List<FoundPrinter>>? _scan;
  TransportReadiness? _readiness;
  List<FoundPrinter> _found = const [];
  bool _searching = false;
  bool _searched = false;
  bool _more = false;

  bool _tookOver = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _service = ref.read(printerServiceProvider);
    _session = FirstPrintSession(ref.read(printerTransportProvider));
    // Back in sight, the app reaches for its known printer again. Registered
    // later than that, this one has the last word.
    _life = AppLifecycleListener(
      onShow: () {
        if (_tookOver) unawaited(_service.disconnect());
      },
    );
  }

  Future<void> _search() async {
    if (_searching) return;
    setState(() {
      _searching = true;
      _found = const [];
    });
    await _scan?.cancel();
    await _takeOver();
    final transport = ref.read(printerTransportProvider);
    final readiness = await transport.readiness(ask: true);
    if (!mounted) return;
    void stop() {
      if (mounted) {
        setState(() {
          _searching = false;
          _searched = true;
        });
      }
    }

    _session.noteSearch(readiness);
    setState(() => _readiness = readiness);
    if (readiness != TransportReadiness.ready) {
      stop();
      return;
    }
    _scan = transport.scan().listen(
      (found) => setState(() => _found = found),
      onError: (_) => stop(),
      onDone: () {
        if (mounted) _session.noteFound(_found.length);
        stop();
      },
    );
  }

  /// The printer talks to one connection at a time, so the rest of the app
  /// lets go of it until this screen closes.
  Future<void> _takeOver() async {
    _tookOver = true;
    _known = ref.read(settingsProvider).printer;
    await _service.disconnect();
  }

  /// The printer the app goes back to afterwards.
  FoundPrinter? _known;

  Future<void> _connect(FoundPrinter printer) async {
    await _scan?.cancel();
    if (!mounted) return;
    setState(() => _searching = false);
    await _session.connect(printer);
  }

  Future<void> _printText() async {
    final bitmap = await ref.read(rendererProvider).render(_textLabel);
    if (mounted) await _session.printText(bitmap);
  }

  Future<void> _showReport() async {
    final phone = await PhoneFacts.read();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportScreen(report: _session.report(phone)),
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_scan?.cancel());
    _life.dispose();
    final service = _service;
    final known = _tookOver ? _known : null;
    unawaited(
      _session.close().then((_) {
        if (known != null) service.keep(known);
      }),
    );
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final l10n = context.l10n;
      final session = _session;
      final ready = session.isConnected && !session.isBusy;
      // The one yellow key moves on with the steps.
      final next = !session.isConnected
          ? 1
          : !session.textPrinted
          ? 2
          : !session.patternPrinted
          ? 3
          : 4;
      KeyTone tone(int step) => next == step ? KeyTone.main : KeyTone.plain;
      return PopScope(
        // Half a job would leave the printer waiting for the rest.
        canPop: session.work != FirstPrintWork.sending,
        child: Scaffold(
          appBar: AppBar(title: Text(l10n.firstprintTitle)),
          bottomNavigationBar: _Progress(session),
          body: ListView(
            padding: EdgeInsets.only(
              bottom: Gap.xxl + MediaQuery.viewPaddingOf(context).bottom,
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
                child: Text(
                  l10n.firstprintIntro,
                  style: context.text.bodyLarge,
                ),
              ),
              SectionTitle(l10n.firstprintConnect),
              _Padded(
                Text(
                  l10n.firstprintConnectHint,
                  style: context.text.bodyMedium,
                ),
              ),
              ..._connection(tone(1)),
              SectionTitle(l10n.firstprintText),
              _Padded(LabelView(label: _textLabel)),
              _Padded(
                KeyButton(
                  key: const ValueKey('print-text'),
                  label: l10n.printCount(1),
                  icon: Icons.print_rounded,
                  tone: tone(2),
                  onPressed: ready ? _printText : null,
                ),
              ),
              SectionTitle(l10n.firstprintPattern),
              const _Padded(PatternView()),
              _Padded(
                KeyButton(
                  key: const ValueKey('print-pattern'),
                  label: l10n.printCount(1),
                  icon: Icons.print_rounded,
                  tone: tone(3),
                  onPressed: ready ? session.printPattern : null,
                ),
              ),
              Sheet(
                children: [
                  SheetRow(
                    title: l10n.firstprintMore,
                    subtitle: l10n.firstprintMoreHint,
                    trailing: Semantics(
                      label: l10n.firstprintMore,
                      child: Switch(
                        value: _more,
                        onChanged: (on) => setState(() => _more = on),
                      ),
                    ),
                  ),
                ],
              ),
              if (_more) ...[
                const SizedBox(height: Gap.m),
                for (final density in const [8, 15])
                  _Padded(
                    KeyButton(
                      label: l10n.firstprintDark(density),
                      onPressed: ready
                          ? () => session.printPattern(density: density)
                          : null,
                    ),
                  ),
                _Padded(
                  KeyButton(
                    label: l10n.firstprintSmall,
                    onPressed: ready
                        ? () => session.printPattern(pacing: BlePacing.small)
                        : null,
                  ),
                ),
              ],
              SectionTitle(l10n.firstprintQuestions),
              for (final question in FirstPrintQuestion.values)
                _Question(session, question),
              const SizedBox(height: Gap.l),
              _Padded(
                KeyButton(
                  label: l10n.firstprintReport,
                  icon: Icons.description_rounded,
                  tone: tone(4),
                  onPressed: session.isBusy ? null : _showReport,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _connection(KeyTone tone) {
    final l10n = context.l10n;
    final colors = context.colors;
    final session = _session;
    if (session.isConnected) {
      final status = session.status;
      final (title, hint) = status == null
          ? (l10n.firstprintNoAnswer, null)
          : statusWords(l10n, status);
      final fine =
          status != null && (status == PrinterStatus.ready || status.isWorking);
      final battery = session.battery;
      final media = session.roll?.media;
      final config = session.config;
      return [
        Sheet(
          children: [
            SheetRow(
              icon: fine
                  ? Icons.check_circle_rounded
                  : Icons.error_outline_rounded,
              color: fine ? colors.good : colors.face,
              title: title,
              subtitle: hint,
            ),
            if (battery != null)
              SheetRow(
                icon: battery.charging
                    ? Icons.battery_charging_full_rounded
                    : Icons.battery_5_bar_rounded,
                title: battery.charging
                    ? l10n.printerCharging
                    : l10n.printerPercent(battery.percent),
                subtitle: l10n.printerBattery,
              ),
            SheetRow(
              icon: Icons.sticky_note_2_rounded,
              title: media == null ? l10n.printerNoTag : mediaName(l10n, media),
              subtitle: l10n.printerRoll,
            ),
            if (config != null)
              SheetRow(
                icon: Icons.print_rounded,
                title: l10n.printerFirmware(config.firmware),
              ),
          ],
        ),
        const SizedBox(height: Gap.m),
        _Padded(
          KeyButton(
            label: l10n.firstprintAskAgain,
            icon: Icons.refresh_rounded,
            onPressed: session.isBusy ? null : session.ask,
          ),
        ),
      ];
    }
    final trouble = switch (_readiness) {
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
      _ when _searched && !_searching && _found.isEmpty => (
        l10n.connectNoneTitle,
        l10n.connectNoneText,
      ),
      _ => null,
    };
    return [
      if (trouble != null || _found.isNotEmpty) ...[
        Sheet(
          children: [
            if (trouble != null)
              SheetRow(
                icon: Icons.error_outline_rounded,
                color: colors.face,
                title: trouble.$1,
                subtitle: trouble.$2,
              ),
            for (final printer in _found)
              SheetRow(
                icon: Icons.print_rounded,
                title: printer.name,
                subtitle: l10n.printerConnect,
                onTap: session.isBusy ? null : () => _connect(printer),
              ),
          ],
        ),
        const SizedBox(height: Gap.m),
      ],
      _Padded(
        KeyButton(
          key: const ValueKey('search'),
          label: _searching ? l10n.connectSearching : l10n.connectTitle,
          icon: Icons.bluetooth_searching_rounded,
          tone: tone,
          busy: _searching,
          onPressed: session.isBusy ? null : _search,
        ),
      ),
    ];
  }
}

class _Padded extends StatelessWidget {
  const _Padded(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Gap.screen, 0, Gap.screen, Gap.m),
    child: child,
  );
}

class _Question extends StatelessWidget {
  const _Question(this.session, this.question);

  final FirstPrintSession session;
  final FirstPrintQuestion question;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // In the order of [FirstPrintQuestion.answers].
    final (title, answers) = switch (question) {
      FirstPrintQuestion.cameOut => (
        l10n.firstprintCameOut,
        [l10n.firstprintBoth, l10n.firstprintOnlyOne, l10n.firstprintNo],
      ),
      FirstPrintQuestion.firstNumber => (
        l10n.firstprintFirst,
        ['0', '5', '10', l10n.firstprintUnreadable],
      ),
      FirstPrintQuestion.lastNumber => (
        l10n.firstprintLast,
        ['40', '35', '30', l10n.firstprintUnreadable],
      ),
      FirstPrintQuestion.wayRound => (
        l10n.firstprintWay,
        [l10n.firstprintRight, l10n.firstprintMirrored, l10n.firstprintUnclear],
      ),
      FirstPrintQuestion.darkness => (
        l10n.firstprintDarkness,
        [l10n.firstprintLight, l10n.firstprintGood, l10n.firstprintTooDark],
      ),
    };
    return _Padded(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.s,
        children: [
          Text(title, style: context.text.titleMedium),
          Wrap(
            spacing: Gap.s,
            runSpacing: Gap.s,
            children: [
              for (final (index, answer) in answers.indexed)
                ChoiceKey(
                  key: ValueKey('${question.name}-$index'),
                  label: answer,
                  selected: session.answers[question] == index,
                  onTap: () => session.answer(question, index),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What is going on, always in sight at the bottom.
class _Progress extends StatelessWidget {
  const _Progress(this.session);

  final FirstPrintSession session;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final working = switch (session.work) {
      FirstPrintWork.none => null,
      FirstPrintWork.connecting => l10n.printerConnecting,
      FirstPrintWork.asking => l10n.firstprintAsking,
      FirstPrintWork.sending => l10n.firstprintSending,
      FirstPrintWork.watching => l10n.firstprintWatching(session.secondsLeft),
    };
    final problem = switch (session.problem) {
      null => null,
      FirstPrintProblem.unreachable => (
        l10n.connectFailedTitle,
        l10n.connectFailedText,
      ),
      FirstPrintProblem.lost => (l10n.firstprintLost, l10n.firstprintLostHint),
      FirstPrintProblem.lostWhilePrinting => (
        l10n.firstprintLost,
        l10n.firstprintLostPrintHint,
      ),
      FirstPrintProblem.notReady => statusWords(
        l10n,
        session.status ?? PrinterStatus.unknown,
      ),
      FirstPrintProblem.wrongRoll => (
        l10n.firstprintRoll,
        l10n.firstprintRollHint,
      ),
    };
    if (working == null && problem == null) return const SizedBox.shrink();
    return Material(
      color: colors.sheet,
      child: SafeArea(
        top: false,
        child: Semantics(
          // Not for the countdown: it would talk every half second.
          liveRegion: session.work != FirstPrintWork.watching,
          child: working != null
              ? Padding(
                  padding: const EdgeInsets.all(Gap.l),
                  child: Row(
                    children: [
                      const SizedBox.square(
                        dimension: Gap.xl,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                      const SizedBox(width: Gap.l),
                      Expanded(
                        child: Text(working, style: context.text.titleMedium),
                      ),
                    ],
                  ),
                )
              // The row alone would take all the height there is.
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SheetRow(
                      icon: Icons.error_outline_rounded,
                      color: colors.face,
                      title: problem!.$1,
                      subtitle: problem.$2,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
