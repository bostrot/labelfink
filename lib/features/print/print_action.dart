import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_media.dart';
import '../../core/render/label_pages.dart';
import '../../core/render/mono_bitmap.dart';
import '../../core/storage/label_store.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../editor/media_picker.dart';
import '../printer/printer_words.dart';
import 'job_drawing.dart';
import 'numbering.dart';

/// Renders and prints [label], then remembers it among the recent ones.
/// Returns how many labels came out; throws [PrintException].
///
/// With [firstNumber] the copies count up from there, see [JobNumbering]. Of a
/// label for both ends of a cable each copy is a pair, of a list all of it.
///
/// Until [onReady] nothing is sent, and [cancel] ends it with
/// [PrintCancelled]. Somebody who knows the [pages] already need not have them
/// worked out again.
Future<int> printLabel(
  WidgetRef ref,
  LabelDocument label, {
  int copies = 1,
  int? density,
  int? firstNumber,
  bool anyRoll = false,
  Future<List<LabelPage>> Function()? pages,
  Future<void>? cancel,
  VoidCallback? onReady,
}) => ref
    .read(jobDrawingProvider)
    .keepAwake(
      () => _printLabel(
        ref,
        label,
        copies: copies,
        density: density,
        firstNumber: firstNumber,
        anyRoll: anyRoll,
        pages: pages,
        cancel: cancel,
        onReady: onReady,
      ),
    );

Future<int> _printLabel(
  WidgetRef ref,
  LabelDocument label, {
  required int copies,
  required int? density,
  required int? firstNumber,
  required bool anyRoll,
  required Future<List<LabelPage>> Function()? pages,
  required Future<void>? cancel,
  required VoidCallback? onReady,
}) async {
  _needRoom(label);
  // Read first: the screen may be gone by the time the label is out.
  final service = ref.read(printerServiceProvider);
  final store = ref.read(labelStoreProvider);
  final renderer = ref.read(rendererProvider);
  final dark = density ?? ref.read(settingsProvider).density;
  final drawing = ref.read(jobDrawingProvider);
  final counts = firstNumber != null && numbersOf(label) != null;
  final parts = jobParts(label, copies: copies, firstNumber: firstNumber);
  // All of them before the first one prints: nothing can fail half-way.
  final drawn = await drawing.run((look) async {
    final settled =
        await pages?.call() ??
        await settle(
          renderer,
          label,
          pages: [for (final (page, _) in parts) page],
          look: look,
        );
    look();
    final drawn = <MonoBitmap>[];
    for (final page in settled) {
      drawn.add(await renderer.render(page.label));
      look();
    }
    return drawn;
  }, cancel: cancel);
  onReady?.call();
  final rounds = counts ? 1 : copies;
  final job = drawn.length == 1 && !counts
      ? PrintJob(
          bitmap: drawn.single,
          media: label.media,
          copies: copies,
          density: dark,
          anyRoll: anyRoll,
          label: label,
        )
      : PrintJob.series(
          [for (var i = 0; i < rounds; i++) ...drawn],
          media: label.media,
          density: dark,
          anyRoll: anyRoll,
          label: label,
          names: _tellApart([
            for (var i = 0; i < rounds; i++)
              for (final (_, name) in parts) name,
          ]),
        );
  return _send(service, store, job, label);
}

/// How the copies of [label] can count up, if they can. A list has its own
/// words.
JobNumbering? numbersOf(LabelDocument label) =>
    label.series.others.isEmpty ? JobNumbering.of(label) : null;

/// The labels that differ, with a name for each: the numbered ones, or else
/// what one copy of [label] gives.
List<(LabelDocument, String)> jobParts(
  LabelDocument label, {
  int copies = 1,
  int? firstNumber,
}) {
  final numbers = firstNumber == null ? null : numbersOf(label);
  if (numbers == null) {
    return [
      for (final page in label.pages)
        (page, label.series.others.isEmpty ? _words(page) : page.words),
    ];
  }
  return [
    for (var i = 0; i < copies; i++)
      for (final (page, name) in numbers.copy(firstNumber!, i))
        (page, name ?? _words(page)),
  ];
}

/// The first text of [label] on one line: what differs between two ends.
String _words(LabelDocument label) => label.elements
    .whereType<TextElement>()
    .map((element) => element.text.trim().replaceAll(RegExp(r'\s+'), ' '))
    .firstWhere((text) => text.isNotEmpty, orElse: () => '');

/// Names are for questions such as "Did it come out?". Null when two are the
/// same, as with several pairs for a cable: then only counting labels helps.
List<String>? _tellApart(List<String> names) =>
    names.contains('') || names.toSet().length < names.length ? null : names;

/// Prints what is left of a job that ended early, from label [start] on,
/// counted from 0.
Future<int> printRest(
  WidgetRef ref,
  PrintJob job, {
  required int start,
  int? density,
  bool? anyRoll,
}) async {
  _needRoom(job.label!);
  return _send(
    ref.read(printerServiceProvider),
    ref.read(labelStoreProvider),
    job.from(start, density: density, anyRoll: anyRoll),
    job.label!,
  );
}

/// The one gate to the printer: an empty label must not count as printed.
void _needRoom(LabelDocument label) {
  if (!label.hasRoom) throw const PrintException(PrintFailure.noRoom);
}

Future<int> _send(
  PrinterService service,
  LabelStore store,
  PrintJob job,
  LabelDocument label,
) async {
  LabelDocument? saved() =>
      store.labels.value.where((other) => other.id == label.id).firstOrNull;
  var before = job.isRest ? null : saved();
  // Labels printed before are saved, so without it here it was deleted.
  var known = job.isRest;
  void look() => known = known || saved() != null;
  look();
  store.labels.addListener(look);
  // Practice keeps the label but never calls it printed.
  final practice = isPractice(service.state.value.printer);
  Future<void> remember() async {
    // A long job leaves time to change the label: keep that.
    final now = saved();
    if (now == null && known) return;
    final newest = now == null || identical(now, before) ? label : now;
    await store.save(
      practice ? newest : newest.copyWith(printedAt: DateTime.now()),
    );
  }

  // Several labels: not only at the end. The app may be closed before, and
  // what is left of the job is no use without its label. And not in between:
  // that draws a new preview just when people leave the app, see inSight().
  final early = job.copies > 1 && !known;
  if (early) {
    try {
      await store.save(label);
      before = saved();
    } on Object catch (error) {
      debugPrint('Label not saved yet: $error');
    }
  }
  try {
    final done = await service.print(job);
    if (done > job.start) await remember();
    return done;
  } on PrintException catch (problem) {
    if (problem.done > job.start ||
        problem.doubt ||
        problem.failure == PrintFailure.uncertain) {
      await remember();
    } else if (early && before != null && identical(saved(), before)) {
      // Nothing was printed: as if it had never been here.
      await store.delete(label.id);
    }
    rethrow;
  } finally {
    store.labels.removeListener(look);
  }
}

/// How label [index] of a job is called, counted from 0.
String labelName(AppL10n l10n, PrintJob job, int index) =>
    job.names?[index] ?? l10n.printProgress(index + 1, job.copies);

/// Asks about the labels of [rest] that may have come out.
String restQuestion(AppL10n l10n, PrintOutcome rest) {
  final first = labelName(l10n, rest.job, rest.done);
  return rest.maybe == 1
      ? l10n.restAsk(first)
      : l10n.restMaybe(
          first,
          labelName(l10n, rest.job, rest.done + rest.maybe - 1),
        );
}

/// Title and advice for a print that did not work. [roll] is the one in the
/// printer.
(String, String) printProblem(
  AppL10n l10n,
  PrintException problem,
  LabelMedia? roll,
) => switch (problem.failure) {
  PrintFailure.notConnected => (l10n.printerAway, l10n.printerAwayHint),
  PrintFailure.wrongRoll => (
    l10n.printWrongRoll,
    l10n.printWrongRollHint(mediaName(l10n, roll ?? LabelMedia.standard)),
  ),
  PrintFailure.printer => statusWords(l10n, problem.status),
  PrintFailure.uncertain => (l10n.printUncertain, l10n.printUncertainHint),
  PrintFailure.closed => (l10n.restClosed, l10n.printUncertainHint),
  PrintFailure.left => (l10n.noticeLeft, l10n.noticeLeftHint),
  PrintFailure.noRoom => (l10n.cablesNoRoom, l10n.cablesNoRoomHint),
};

/// How a job ended, in one line and maybe a second one.
(String, String?) outcomeWords(
  AppL10n l10n,
  PrintOutcome outcome,
  LabelMedia? roll,
) {
  final partly = l10n.printPartly(outcome.done, outcome.total);
  if (outcome.problem case final problem?) {
    final (title, hint) = printProblem(l10n, problem, roll);
    return (title, outcome.hasRest ? partly : hint);
  }
  return outcome.left == 0
      ? (l10n.printDone, null)
      : (l10n.printStopped, partly);
}

void showPrintProblem(BuildContext context, PrintException problem) {
  final roll = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(printerProvider).media;
  final (title, hint) = printProblem(context.l10n, problem, roll);
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$title. $hint')));
}
