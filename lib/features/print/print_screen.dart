import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_series.dart';
import '../../core/render/label_pages.dart';
import '../../core/storage/label_check.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../design/reading_width.dart';
import '../../l10n/l10n.dart';
import '../../printer/ios_device.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../editor/media_picker.dart';
import '../editor/tools/text/text_size.dart';
import '../several/several_screen.dart';

import '../printer/connect_key.dart';
import '../printer/printer_words.dart';
import 'job_drawing.dart';
import 'numbering.dart';
import 'page_work.dart';
import 'print_action.dart';

class PrintScreen extends ConsumerStatefulWidget {
  const PrintScreen({required this.label, this.rest, super.key});

  final LabelDocument label;

  /// The one to go on with, when the label has several.
  final PrintOutcome? rest;

  @override
  ConsumerState<PrintScreen> createState() => _PrintScreenState();
}

class _PrintScreenState extends ConsumerState<PrintScreen> {
  int _copies = 1;
  late int _density = ref.read(settingsProvider).density;

  /// With the size of the words as chosen here.
  late LabelDocument _label = widget.label;

  late final JobNumbering? _numbering = numbersOf(widget.label);
  late final _first = TextEditingController(text: '${_numbering?.first ?? 1}');
  bool _numbered = false;

  /// The labels that differ, as they come out.
  final _sizes = PageWork();
  List<LabelPage> get _pages => _sizes.pages;

  /// How a job of this label ended, when nothing of it is left to print. A
  /// job with a rest stays with the printer, also after this screen is gone.
  PrintOutcome? _seen;
  bool _sending = false;

  /// From the tap on Print until the first label is sent; completing it ends
  /// that.
  Completer<void>? _preparing;

  /// One label, one for each end of a cable, or a whole list.
  late final int _each = widget.label.count;

  /// The last tap on Print came to nothing, see [PrintFailure.left].
  PrintException? _wasLeft;

  /// On an iPhone a job this long does not end by itself in the time the app
  /// has left once it is out of sight.
  static const _long = 4;

  int get _firstNumber => int.tryParse(_first.text) ?? 1;

  @override
  void initState() {
    super.initState();
    // The roll may have been changed since the last look.
    final service = ref.read(printerServiceProvider)..refresh().ignore();
    _sizes.addListener(() => setState(() {}));
    _work();
    final state = service.state.value;
    _density = _restOf(state)?.job.density ?? _density;
    final last = state.last;
    if (last == null || !_isMine(last)) return;
    _seen = last;
    WidgetsBinding.instance.addPostFrameCallback((_) => service.forgetLast());
  }

  /// Not after the label was changed: the rest would look different.
  bool _isMine(PrintOutcome outcome) {
    final label = outcome.job.label;
    return label != null &&
        label.id == _label.id &&
        labelContent(label) == labelContent(_label);
  }

  /// The one asked for, else the newest; when it is done or closed, the next
  /// one shows.
  PrintOutcome? _restOf(PrinterState state) {
    if (isPractice(state.printer)) return null;
    final mine = state.rests.where(_isMine);
    final asked = widget.rest?.job.origin;
    return mine
            .where((rest) => identical(rest.job.origin, asked))
            .firstOrNull ??
        mine.firstOrNull;
  }

  void _ended(PrintOutcome? last) {
    if (last == null || !_isMine(last)) return;
    setState(() => _seen = last);
    ref.read(printerServiceProvider).forgetLast();
  }

  @override
  void dispose() {
    _cancel();
    _sizes.dispose();
    _first.dispose();
    super.dispose();
  }

  void _number({bool? on}) {
    setState(() => _numbered = on ?? _numbered);
    _work();
  }

  void _setCopies(int copies) {
    setState(() => _copies = copies);
    if (_numbered) _work();
  }

  List<LabelDocument> get _parts => [
    for (final (page, _) in jobParts(
      _label,
      copies: _copies,
      firstNumber: _numbered ? _firstNumber : null,
    ))
      page,
  ];

  /// Finds out how the words sit on every label.
  void _work() =>
      _sizes.start(ref.read(rendererProvider), _label, parts: _parts);

  /// Another size for the words. Kept with the label when it is a saved one.
  void _change(LabelDocument label) {
    setState(() => _label = label);
    _work();
    final store = ref.read(labelStoreProvider);
    final stored = store.labels.value
        .where((other) => other.id == label.id)
        .firstOrNull;
    if (stored == null) return;
    store
        .save(
          label.copyWith(printedAt: stored.printedAt, pinned: stored.pinned),
        )
        .ignore();
  }

  Future<void> _fit(List<LabelPage> pages) async {
    final label = _label;
    final next = await madeToFit(ref.read(rendererProvider), label, pages);
    if (mounted && !_sending && identical(label, _label)) _change(next);
  }

  Future<void> _print({required bool anyRoll}) async {
    if (_sending) return;
    final working = _sizes.running;
    final preparing = Completer<void>();
    _preparing = preparing;
    final messenger = ScaffoldMessenger.of(context);
    final nothing = context.l10n.noticeLeft;
    try {
      await _run(
        () => printLabel(
          ref,
          _label,
          copies: _copies,
          density: _density,
          firstNumber: _numbered ? _firstNumber : null,
          anyRoll: anyRoll,
          pages: () async {
            if (working == null) return _pages;
            final pages = await working;
            // Nothing gets cut off without a word before.
            if (pages.any((page) => !page.fits)) {
              if (!preparing.isCompleted) {
                messenger.showSnackBar(SnackBar(content: Text(nothing)));
              }
              throw const PrintCancelled();
            }
            return pages;
          },
          cancel: preparing.future,
          onReady: _started,
        ),
      );
    } finally {
      _started();
    }
  }

  /// From here on only the printer can stop it.
  void _started() {
    if (_preparing == null) return;
    _preparing = null;
    if (mounted) setState(() {});
  }

  /// Nothing comes out any more, also not later.
  void _cancel() {
    if (_preparing case final preparing? when !preparing.isCompleted) {
      preparing.complete();
    }
  }

  /// Whoever goes back before the first label gets none, and is told.
  void _left() {
    if (_preparing == null) return;
    _cancel();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.noticeLeft)));
  }

  Future<void> _printRest(
    PrintOutcome last, {
    required int start,
    required bool anyRoll,
  }) => _run(
    () => printRest(
      ref,
      last.job,
      start: start,
      density: _density,
      anyRoll: anyRoll,
    ),
  );

  /// How it ended comes from the printer, see [_ended].
  Future<void> _run(Future<int> Function() job) async {
    if (_sending) return;
    FocusScope.of(context).unfocus();
    final practice = isPractice(ref.read(printerProvider).printer);
    final messenger = ScaffoldMessenger.of(context);
    final nothing = context.l10n.practiceNothing;
    setState(() {
      _sending = true;
      _seen = null;
      _wasLeft = null;
    });
    try {
      await job();
      // Never "Printed" for practice.
      if (practice) {
        messenger.showSnackBar(SnackBar(content: Text(nothing)));
      }
    } on PrintException catch (error) {
      debugPrint('$error');
      if (error.failure == PrintFailure.left) _wasLeft = error;
    } on PrintCancelled {
      // As if nobody had tapped; what does not fit shows by itself.
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// What stands in the way right now. Goes away by itself when the lid is
  /// closed or the printer is back.
  (String, String)? _trouble(
    PrinterState printer,
    PrintException? problem, {
    required bool wrongRoll,
  }) {
    final l10n = context.l10n;
    if (!_label.hasRoom) {
      return (l10n.cablesNoRoom, l10n.cablesNoRoomHint);
    }
    if (problem case PrintException(
      failure: PrintFailure.uncertain ||
          PrintFailure.closed ||
          PrintFailure.left,
    )) {
      return printProblem(l10n, problem, printer.media);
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
        printer.isConnected && roll != null && !rollFits(roll, _label.media);
    final busy = printer.printing || _sending;
    ref.listen(
      printerProvider.select((state) => state.last),
      (_, last) => _ended(last),
    );
    final rest = busy ? null : _restOf(printer);
    // It seemed done, then the roll turned out to be empty.
    final seen = busy || identical(_seen?.job.origin, rest?.job.origin)
        ? null
        : _seen;
    // How the last job ended comes first, then what is left of another.
    final outcome = seen ?? rest;
    final trouble = busy
        ? null
        : _trouble(printer, _wasLeft ?? outcome?.problem, wrongRoll: wrongRoll);
    final practice = printer.isConnected && isPractice(printer.printer);
    final misfits = [
      if (!busy && _label.hasRoom)
        for (final page in _pages)
          if (!page.fits) page,
    ];
    final tiny = [
      if (!busy && _label.hasRoom)
        for (final page in _pages)
          if (page.tiny) page,
    ];
    // Certain what comes next: one key, no question.
    final next = rest == null || rest.doubt ? null : rest;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _left();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.printTitle)),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                // The number keys of an iPhone have none to close them.
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.symmetric(
                  horizontal: ReadingWidth.side(context),
                ),
                children: [
                  ..._previews(context),
                  if (_each > 1) WorkBar(isOn: _sizes.isSlow && !busy),
                  Text(
                    mediaName(l10n, _label.media),
                    textAlign: TextAlign.center,
                    style: context.text.bodySmall,
                  ),
                  if (misfits.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Gap.screen,
                        Gap.m,
                        Gap.screen,
                        0,
                      ),
                      child: _pages.length > 1
                          ? MisfitNote(
                              pages: misfits,
                              onFit: () => _fit(misfits),
                            )
                          : TooLargeNote(
                              canFit: misfits.single.canFit,
                              onFit: () => _fit(misfits),
                            ),
                    ),
                  if (tiny.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Gap.screen,
                        Gap.m,
                        Gap.screen,
                        0,
                      ),
                      child: TinyNote(pages: tiny),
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
                            children: [
                              if (_preparing != null)
                                const _PreparingRow()
                              else
                                _ProgressRow(progress: printer.progress),
                            ],
                          ),
                        if (seen != null && seen.problem == null)
                          _Notes(
                            children: [
                              if (seen.left == 0)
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
                                    seen.done,
                                    seen.total,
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
                        if (rest != null)
                          _Notes(
                            children: [
                              SheetRow(
                                icon: rest.problem == null
                                    ? Icons.stop_circle_outlined
                                    : Icons.fact_check_outlined,
                                title: rest.problem == null
                                    ? l10n.printStopped
                                    : l10n.printPartly(rest.done, rest.total),
                                subtitle: _restHint(rest),
                                trailing: IconButton(
                                  tooltip: l10n.restDismiss,
                                  onPressed: () => ref
                                      .read(printerServiceProvider)
                                      .dropRest(rest),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (rest != null && rest.doubt && printer.isConnected)
                    _question(rest, wrongRoll: wrongRoll),
                  // Outside of the region above, or a screen reader would say it
                  // again with every label.
                  if (busy && onIos && (printer.progress?.total ?? 0) >= _long)
                    _Notes(
                      children: [
                        SheetRow(
                          icon: Icons.phone_iphone_rounded,
                          title: l10n.restKeepOpen,
                          subtitle: l10n.restKeepOpenHint,
                        ),
                      ],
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
                child: _preparing != null
                    ? KeyButton(
                        key: const ValueKey('print-cancel'),
                        expand: true,
                        icon: Icons.close_rounded,
                        label: l10n.printCancel,
                        onPressed: _cancel,
                      )
                    : busy
                    ? _stopKey(printer.progress)
                    : printer.isConnected
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: Gap.s,
                        children: [
                          if (next != null)
                            KeyButton(
                              tone: KeyTone.main,
                              expand: true,
                              icon: Icons.playlist_play_rounded,
                              label: l10n.restPrint(next.left),
                              onPressed: () => _printRest(
                                next,
                                start: next.done,
                                anyRoll: wrongRoll,
                              ),
                            ),
                          KeyButton(
                            tone: rest != null ? KeyTone.plain : KeyTone.main,
                            expand: true,
                            icon: Icons.print_rounded,
                            label: wrongRoll
                                ? l10n.printAnyway
                                : l10n.printCount(_copies * _each),
                            onPressed: _label.hasRoom
                                ? () => _print(anyRoll: wrongRoll)
                                : null,
                          ),
                        ],
                      )
                    : const ConnectKey(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The label, both ends of a cable, or a list to leaf through.
  List<Widget> _previews(BuildContext context) {
    // New numbers show at once, unless the others decide how they look.
    final known =
        _sizes.running == null ||
        needsOthers(_label) ||
        _label.series.others.isNotEmpty;
    final pages = known && _pages.isNotEmpty
        ? _pages
        : [
            for (final page in _parts)
              LabelPage(page.copyWith(series: LabelSeries(on: page.series.on))),
          ];
    if (_label.series.others.isEmpty) {
      return [
        for (final (i, page) in pages.take(_each).indexed)
          Padding(
            padding: EdgeInsets.fromLTRB(
              Gap.screen,
              i == 0 ? Gap.xl : Gap.s,
              Gap.screen,
              Gap.s,
            ),
            child: LabelView(label: page.label),
          ),
        // With other numbers on it than the first copy.
        if (pages.length > _each)
          _lastCopy(pages.sublist(pages.length - _each)),
      ];
    }
    final width = math.min(
      MediaQuery.sizeOf(context).width * 0.62,
      ReadingWidth.widest * 0.62,
    );
    return [
      Padding(
        padding: const EdgeInsets.only(top: Gap.xl),
        child: SizedBox(
          height: LabelView.heightFor(_label.media, width) + Gap.l,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              Gap.screen,
              0,
              Gap.screen,
              Gap.l,
            ),
            itemCount: pages.length,
            separatorBuilder: (_, _) => const SizedBox(width: Gap.l),
            itemBuilder: (_, index) => SizedBox(
              width: width,
              child: LabelView(
                label: pages[index].label,
                semanticLabel: pages[index].name,
              ),
            ),
          ),
        ),
      ),
    ];
  }

  /// Smaller, so that the choices below stay in sight.
  Widget _lastCopy(List<LabelPage> last) => Column(
    children: [
      Icon(Icons.more_vert_rounded, color: context.colors.inkSoft),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.screen,
          vertical: Gap.s,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: Gap.s,
          children: [
            for (final page in last)
              Flexible(
                child: FractionallySizedBox(
                  widthFactor: last.length == 1 ? 0.5 : 1,
                  child: LabelView(label: page.label),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  String? _restHint(PrintOutcome rest) {
    final l10n = context.l10n;
    // The question below names them.
    if (rest.maybe > 1) return null;
    if (rest.maybe == 1) return l10n.printPartlyHint;
    // Which numbered label comes next; the others are all the same.
    final name = rest.job.names?[rest.done];
    final lines = [
      if (rest.problem == null) l10n.printPartly(rest.done, rest.total),
      if (name != null) l10n.restNext(name),
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }

  /// Nobody but the person at the printer can tell which of them came out.
  Widget _question(PrintOutcome rest, {required bool wrongRoll}) {
    final l10n = context.l10n;
    // All came out: nothing to print.
    void go(int start) => start < rest.total
        ? _printRest(rest, start: start, anyRoll: wrongRoll)
        : ref.read(printerServiceProvider).dropRest(rest);
    final end = rest.done + rest.maybe;
    final answers = [
      if (rest.maybe == 1) ...[
        (end < rest.total ? l10n.restYes(rest.left - 1) : l10n.restYesAll, end),
        (l10n.restNo(rest.left), rest.done),
      ] else
        for (var i = rest.done; i <= end; i++)
          (
            i < rest.total
                ? l10n.restFrom(labelName(l10n, rest.job, i))
                : l10n.restAllOut,
            i,
          ),
    ];
    return _Notes(
      children: [
        SheetRow(
          icon: Icons.help_outline_rounded,
          title: restQuestion(l10n, rest),
          subtitle: rest.job.names == null
              ? l10n.restCountHint
              : l10n.restAskHint,
        ),
        Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Column(
            spacing: Gap.s,
            children: [
              for (final (label, start) in answers)
                KeyButton(
                  expand: true,
                  label: label,
                  onPressed: () => go(start),
                ),
            ],
          ),
        ),
      ],
    );
  }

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
    final series = _label.series;
    final same = series.sameSize;
    void setSame(bool on) =>
        _change(_label.copyWith(series: series.copyWith(sameSize: on)));
    return Sheet(
      children: [
        // Each its own stop for screen readers.
        Semantics(
          container: true,
          child: SheetRow(
            title: _each > 1 && _label.series.others.isEmpty
                ? l10n.printCables
                : l10n.printCopies,
            trailing: CountStepper(
              value: _copies,
              lessLabel: l10n.printFewer,
              moreLabel: l10n.printMore,
              // A list is long enough by itself.
              max: _label.series.others.isEmpty
                  ? 99
                  : (LabelSeries.most ~/ _each).clamp(1, 99),
              onChanged: _setCopies,
            ),
          ),
        ),
        if (numbering != null) ...[
          MergeSemantics(
            child: SheetRow(
              title: l10n.printNumber,
              subtitle: _numbered
                  ? l10n.printNumberRange(
                      numbering.name(_firstNumber, 0),
                      numbering.name(_firstNumber, _copies - 1),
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
        if (sizesDiffer(_label, _parts))
          MergeSemantics(
            child: SheetRow(
              title: l10n.textSame,
              subtitle: same ? l10n.textSameHint : null,
              onTap: () => setSame(!same),
              trailing: Switch(value: same, onChanged: setSame),
            ),
          ),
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

class _PreparingRow extends StatelessWidget {
  const _PreparingRow();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SheetRow(icon: Icons.print_rounded, title: context.l10n.printPreparing),
      ExcludeSemantics(
        child: LinearProgressIndicator(
          color: context.colors.teal,
          backgroundColor: context.colors.line,
        ),
      ),
    ],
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
