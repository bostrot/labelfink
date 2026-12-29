import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../design/colors.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../print/print_action.dart';

/// The job someone left the print screen for: how far it is, or how it ended,
/// and what is left of earlier ones. Nothing when there is none.
class JobNote extends ConsumerWidget {
  const JobNote({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final printer = ref.watch(printerProvider);
    final progress = printer.progress;
    final practice = isPractice(printer.printer);
    final rows = [
      // The key below says "Printing" for a single one.
      if (progress != null && progress.total > 1)
        _running(context, ref, progress),
      if (!practice)
        for (final outcome in [?printer.last, ...printer.rests])
          _ended(context, ref, outcome, printer),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.l),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Sheet(children: rows),
      ),
    );
  }

  Widget _running(BuildContext context, WidgetRef ref, PrintProgress progress) {
    final l10n = context.l10n;
    final canStop = !progress.stopping && progress.current < progress.total;
    return SheetRow(
      icon: Icons.print_rounded,
      title: l10n.printProgress(progress.current, progress.total),
      subtitle: progress.stopping ? l10n.printStopping : null,
      trailing: canStop
          ? IconButton(
              tooltip: l10n.printStop,
              onPressed: ref.read(printerServiceProvider).stopPrinting,
              icon: const Icon(Icons.stop_rounded),
            )
          : null,
    );
  }

  Widget _ended(
    BuildContext context,
    WidgetRef ref,
    PrintOutcome last,
    PrinterState printer,
  ) {
    final l10n = context.l10n;
    final colors = context.colors;
    final label = last.job.label;
    final problem = last.problem;
    final reason = problem == null
        ? null
        : printProblem(l10n, problem, printer.media);
    final partly = l10n.printPartly(last.done, last.total);
    final (icon, color, title, how) = switch (reason) {
      (final title, final hint) => (
        Icons.error_outline_rounded,
        colors.face,
        title,
        last.hasRest ? partly : hint,
      ),
      null when last.left == 0 => (
        Icons.check_circle_rounded,
        colors.good,
        l10n.printDone,
        null,
      ),
      null => (Icons.stop_circle_outlined, null, l10n.printStopped, partly),
    };
    // Two of them must not look the same.
    final next = last.job.names?.elementAtOrNull(last.done);
    final lines = [
      if (label != null && label.title.isNotEmpty) label.title,
      ?how,
      if (last.doubt && last.hasRest)
        restQuestion(l10n, last)
      else if (last.hasRest && next != null)
        l10n.restNext(next),
    ];
    return SheetRow(
      icon: icon,
      color: color,
      title: title,
      subtitle: lines.isEmpty ? null : lines.join('\n'),
      // The rest is printed from there.
      onTap: label == null || last.left == 0
          ? null
          : () => context.push(Routes.print, extra: last),
      trailing: IconButton(
        tooltip: l10n.restDismiss,
        onPressed: () {
          final service = ref.read(printerServiceProvider);
          last.hasRest ? service.dropRest(last) : service.forgetLast();
        },
        icon: const Icon(Icons.close_rounded),
      ),
    );
  }
}
