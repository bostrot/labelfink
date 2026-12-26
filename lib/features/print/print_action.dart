import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_media.dart';
import '../../core/render/mono_bitmap.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../editor/media_picker.dart';
import '../printer/printer_words.dart';
import 'numbering.dart';

/// Renders and prints [label], then remembers it among the recent ones.
/// Returns how many labels came out; throws [PrintException].
///
/// With [firstNumber] the copies count up from there, see [Numbering].
Future<int> printLabel(
  WidgetRef ref,
  LabelDocument label, {
  int copies = 1,
  int? density,
  int? firstNumber,
  bool anyRoll = false,
}) async {
  // Read first: the screen may be gone by the time the label is out.
  final service = ref.read(printerServiceProvider);
  final store = ref.read(labelStoreProvider);
  final renderer = ref.read(rendererProvider);
  final dark = density ?? ref.read(settingsProvider).density;
  final numbering = firstNumber == null ? null : Numbering.of(label);
  final PrintJob job;
  if (numbering == null) {
    job = PrintJob(
      bitmap: await renderer.render(label),
      media: label.media,
      copies: copies,
      density: dark,
      anyRoll: anyRoll,
    );
  } else {
    // All of them before the first one prints: nothing can fail half-way.
    final pages = <MonoBitmap>[
      for (var i = 0; i < copies; i++)
        await renderer.render(numbering.apply(label, firstNumber! + i)),
    ];
    job = PrintJob.series(
      pages,
      media: label.media,
      density: dark,
      anyRoll: anyRoll,
    );
  }
  // Practice keeps the label but never calls it printed.
  final practice = isPractice(service.state.value.printer);
  Future<void> remember() async {
    await store.save(
      practice ? label : label.copyWith(printedAt: DateTime.now()),
    );
  }

  try {
    final done = await service.print(job);
    if (done > 0) await remember();
    return done;
  } on PrintException catch (problem) {
    if (problem.done > 0 || problem.failure == PrintFailure.uncertain) {
      await remember();
    }
    rethrow;
  }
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
};

void showPrintProblem(BuildContext context, PrintException problem) {
  final roll = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(printerProvider).media;
  final (title, hint) = printProblem(context.l10n, problem, roll);
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$title. $hint')));
}
