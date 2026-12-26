import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/model/label_document.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../design/reading_width.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../editor/media_picker.dart';
import '../printer/connect_key.dart';
import '../printer/printer_words.dart';
import 'numbering.dart';
import 'print_action.dart';

class PrintScreen extends ConsumerStatefulWidget {
  const PrintScreen({required this.label, super.key});

  final LabelDocument label;

  @override
  ConsumerState<PrintScreen> createState() => _PrintScreenState();
}

class _PrintScreenState extends ConsumerState<PrintScreen> {
  int _copies = 1;
  late int _density = ref.read(settingsProvider).density;

  late final Numbering? _numbering = Numbering.of(widget.label);
  late final _first = TextEditingController(text: '${_numbering?.first ?? 1}');
  bool _numbered = false;

  /// What the picture shows: the first label.
  late LabelDocument _shown = widget.label;

  PrintException? _problem;

  /// Labels that came out and labels asked for, after a job without trouble.
  (int, int)? _result;
  bool _sending = false;

  int get _firstNumber => int.tryParse(_first.text) ?? 1;

  @override
  void initState() {
    super.initState();
    // The roll may have been changed since the last look.
    ref.read(printerServiceProvider).refresh().ignore();
  }

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  void _number({bool? on}) => setState(() {
    _numbered = on ?? _numbered;
    _shown = _numbered
        ? _numbering!.apply(widget.label, _firstNumber)
        : widget.label;
  });

  Future<void> _print({required bool anyRoll}) async {
    if (_sending) return;
    FocusScope.of(context).unfocus();
    final copies = _copies;
    final practice = isPractice(ref.read(printerProvider).printer);
    final messenger = ScaffoldMessenger.of(context);
    final nothing = context.l10n.practiceNothing;
    setState(() {
      _sending = true;
      _problem = null;
      _result = null;
    });
    PrintException? problem;
    (int, int)? result;
    try {
      final done = await printLabel(
        ref,
        widget.label,
        copies: copies,
        density: _density,
        firstNumber: _numbered ? _firstNumber : null,
        anyRoll: anyRoll,
      );
      // Never "Printed" for practice.
      if (practice) {
        messenger.showSnackBar(SnackBar(content: Text(nothing)));
      } else {
        result = (done, copies);
      }
    } on PrintException catch (error) {
      problem = error;
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _problem = problem;
          _result = result;
        });
      }
    }
  }

  /// What stands in the way right now. Goes away by itself when the lid is
  /// closed or the printer is back.
  (String, String)? _trouble(PrinterState printer, {required bool wrongRoll}) {
    final l10n = context.l10n;
    final problem = _problem;
    if (problem?.failure == PrintFailure.uncertain) {
      return printProblem(l10n, problem!, printer.media);
    }
    if (printer.connection == PrinterConnection.connecting) return null;
    if (!printer.isConnected) return awayWords(l10n, printer);
    if (printer.status != PrinterStatus.ready && !printer.status.isWorking) {
      return statusWords(l10n, printer.status);
    }
    if (wrongRoll) {
      return (
        l10n.printWrongRoll,
        l10n.printWrongRollHint(mediaName(l10n, printer.media!)),
      );
    }
    if (problem?.status.isWorking ?? false) {
      return statusWords(l10n, problem!.status);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final printer = ref.watch(printerProvider);
    final roll = printer.media;
    final wrongRoll =
        printer.isConnected &&
        roll != null &&
        !rollFits(roll, widget.label.media);
    final busy = printer.printing || _sending;
    final trouble = busy ? null : _trouble(printer, wrongRoll: wrongRoll);
    final problem = _problem;
    final result = _result;
    final practice = printer.isConnected && isPractice(printer.printer);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.printTitle)),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              // The number keys of an iPhone have none to close them.
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.symmetric(
                horizontal: ReadingWidth.side(context),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Gap.screen,
                    Gap.xl,
                    Gap.screen,
                    Gap.s,
                  ),
                  child: LabelView(label: _shown),
                ),
                Text(
                  mediaName(l10n, widget.label.media),
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall,
                ),
                const SizedBox(height: Gap.xl),
                // One region, so a screen reader says every change of it.
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Column(
                    children: [
                      if (practice)
                        _Notes(
                          children: [
                            SheetRow(
                              icon: Icons.school_outlined,
                              title: l10n.practiceName,
                              subtitle: l10n.practiceNothing,
                            ),
                          ],
                        ),
                      if (busy)
                        _Notes(
                          children: [_ProgressRow(progress: printer.progress)],
                        ),
                      if (!busy && result != null)
                        _Notes(
                          children: [
                            if (result.$1 == result.$2)
                              SheetRow(
                                icon: Icons.check_circle_rounded,
                                color: colors.good,
                                title: l10n.printDone,
                                subtitle: l10n.printDoneHint,
                              )
                            else
                              SheetRow(
                                icon: Icons.stop_circle_outlined,
                                title: l10n.printStopped,
                                subtitle: l10n.printPartly(
                                  result.$1,
                                  result.$2,
                                ),
                              ),
                          ],
                        ),
                      if (trouble != null)
                        _Notes(
                          children: [
                            SheetRow(
                              icon: Icons.error_outline_rounded,
                              color: colors.face,
                              title: trouble.$1,
                              subtitle: trouble.$2,
                            ),
                          ],
                        )
                      else if (!busy &&
                          printer.isConnected &&
                          batteryIsLow(printer.battery))
                        _Notes(
                          children: [
                            SheetRow(
                              icon: batteryIcon(printer.battery!),
                              title: l10n.printerLowBattery,
                              subtitle: l10n.printerLowBatteryHint,
                            ),
                          ],
                        ),
                      if (!busy && _wasCutShort(problem))
                        _Notes(
                          children: [
                            SheetRow(
                              icon: Icons.fact_check_outlined,
                              title: l10n.printPartly(
                                problem!.done,
                                problem.total,
                              ),
                              subtitle: l10n.printPartlyHint,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (!busy) _options(context),
                const SizedBox(height: Gap.xl),
              ],
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.all(Gap.screen),
            child: ReadingWidth(
              child: busy
                  ? _stopKey(printer.progress)
                  : printer.isConnected
                  ? KeyButton(
                      tone: KeyTone.main,
                      expand: true,
                      icon: Icons.print_rounded,
                      label: wrongRoll
                          ? l10n.printAnyway
                          : l10n.printCount(_copies),
                      onPressed: () => _print(anyRoll: wrongRoll),
                    )
                  : const ConnectKey(),
            ),
          ),
        ],
      ),
    );
  }

  /// Several labels were asked for and it ended somewhere among them.
  static bool _wasCutShort(PrintException? problem) =>
      problem != null &&
      problem.total > 1 &&
      (problem.done > 0 || problem.failure == PrintFailure.uncertain);

  Widget _stopKey(PrintProgress? progress) {
    final l10n = context.l10n;
    final stopping = progress?.stopping ?? false;
    final canStop =
        progress != null && !stopping && progress.current < progress.total;
    if (canStop) {
      return KeyButton(
        expand: true,
        icon: Icons.stop_rounded,
        label: l10n.printStop,
        onPressed: ref.read(printerServiceProvider).stopPrinting,
      );
    }
    return KeyButton(
      tone: KeyTone.main,
      expand: true,
      busy: true,
      label: l10n.printRunning,
      onPressed: () {},
    );
  }

  Widget _options(BuildContext context) {
    final l10n = context.l10n;
    final numbering = _numbering;
    return Sheet(
      children: [
        // Each its own stop for screen readers.
        Semantics(
          container: true,
          child: SheetRow(
            title: l10n.printCopies,
            trailing: CountStepper(
              value: _copies,
              lessLabel: l10n.printFewer,
              moreLabel: l10n.printMore,
              onChanged: (value) => setState(() => _copies = value),
            ),
          ),
        ),
        if (numbering != null) ...[
          MergeSemantics(
            child: SheetRow(
              title: l10n.printNumber,
              subtitle: _numbered
                  ? l10n.printNumberRange(
                      _oneLine(numbering.text(_firstNumber)),
                      _oneLine(numbering.text(_firstNumber + _copies - 1)),
                    )
                  : null,
              trailing: Switch(
                value: _numbered,
                onChanged: (on) => _number(on: on),
              ),
            ),
          ),
          if (_numbered)
            Padding(
              padding: const EdgeInsets.all(Gap.l),
              child: TextField(
                key: const ValueKey('first-number'),
                controller: _first,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: InputDecoration(labelText: l10n.printNumberFrom),
                onChanged: (_) => _number(),
              ),
            ),
        ],
        Semantics(
          container: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.printDarkness, style: context.text.titleMedium),
                DarknessSlider(
                  value: _density,
                  onChanged: (value) => setState(() => _density = value),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _oneLine(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// A sheet with some room below.
class _Notes extends StatelessWidget {
  const _Notes({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.l),
    child: Sheet(children: children),
  );
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({required this.progress});

  /// Null until the job has begun.
  final PrintProgress? progress;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final progress = this.progress;
    final several = progress != null && progress.total > 1;
    return Column(
      children: [
        SheetRow(
          icon: Icons.print_rounded,
          title: several
              ? l10n.printProgress(progress.current, progress.total)
              : l10n.printRunning,
          subtitle: several && progress.stopping ? l10n.printStopping : null,
        ),
        // The words above say the same.
        if (several)
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: progress.done / progress.total,
              color: context.colors.teal,
              backgroundColor: context.colors.line,
            ),
          ),
      ],
    );
  }
}

class DarknessSlider extends StatelessWidget {
  const DarknessSlider({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(Icons.water_drop_outlined, color: context.colors.inkSoft),
      Expanded(
        child: Slider(
          value: value.toDouble(),
          min: 1,
          max: 15,
          divisions: 14,
          label: '$value',
          semanticFormatterCallback: (value) =>
              '${context.l10n.printDarkness} ${value.round()}',
          onChanged: (value) => onChanged(value.round()),
        ),
      ),
      Icon(Icons.water_drop_rounded, color: context.colors.ink),
    ],
  );
}
