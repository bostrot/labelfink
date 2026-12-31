import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/model/label_document.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../design/reading_width.dart';
import '../../l10n/l10n.dart';
import '../../printer/practice_printer.dart';
import '../../printer/printer_service.dart';
import '../cables/open_label.dart';
import '../editor/media_picker.dart';
import '../print/print_action.dart';
import '../printer/printer_words.dart';
import '../templates/starter_templates.dart';
import 'job_note.dart';
import 'new_label.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final printer = ref.watch(printerProvider);
    final recent = ref.watch(labelsProvider).take(8).toList();
    void open(LabelDocument label) => openLabel(context, label);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.only(
            left: ReadingWidth.side(context),
            right: ReadingWidth.side(context),
            bottom: context.bottomRoom,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Gap.screen,
                Gap.m,
                Gap.screen,
                Gap.l,
              ),
              child: _Top(
                pill: PrinterPill(
                  state: printer,
                  onTap: () => context.push(
                    printer.printer == null ? Routes.connect : Routes.printer,
                  ),
                ),
              ),
            ),
            const JobNote(),
            const QuickLabel(),
            const SizedBox(height: Gap.l),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
              child: KeyButton(
                expand: true,
                icon: Icons.add_rounded,
                label: l10n.homeNewLabel,
                onPressed: () => open(
                  LabelDocument(id: newLabelId(), media: currentMedia(ref)),
                ),
              ),
            ),
            const SizedBox(height: Gap.m),
            _Side(
              children: [
                KeyButton(
                  expand: true,
                  icon: Icons.cable_rounded,
                  label: l10n.homeCable,
                  onPressed: () => open(newCableLabel(l10n, currentMedia(ref))),
                ),
                KeyButton(
                  expand: true,
                  icon: Icons.format_list_bulleted_rounded,
                  label: l10n.severalTitle,
                  onPressed: () => context.push(
                    Routes.several,
                    extra: LabelDocument.text(
                      newLabelId(),
                      '',
                      media: currentMedia(ref),
                    ),
                  ),
                ),
              ],
            ),
            if (recent.isNotEmpty) ...[
              SectionTitle(
                l10n.homeRecent,
                action: l10n.homeAll,
                onAction: () => context.go(Routes.saved),
              ),
              _Strip(labels: recent, onTap: open),
            ],
            SectionTitle(
              l10n.homeTemplates,
              action: l10n.homeAll,
              onAction: () => context.push(Routes.templates),
            ),
            _Strip(
              // A taste; drawing all of them would slow the first screen down.
              labels: starterTemplates(
                l10n,
                media: ref.watch(currentMediaProvider),
              ),
              // The words the user types become the name.
              onTap: (label) =>
                  open(label.copyWith(id: newLabelId(), name: '')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Name and printer side by side, or one below the other in large letters.
class _Top extends StatelessWidget {
  const _Top({required this.pill});

  final Widget pill;

  @override
  Widget build(BuildContext context) {
    final name = Text('Labelfink', style: context.text.headlineMedium);
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.s,
        children: [name, pill],
      );
    }
    return Row(
      spacing: Gap.m,
      children: [
        name,
        Expanded(
          child: Align(alignment: AlignmentDirectional.centerEnd, child: pill),
        ),
      ],
    );
  }
}

/// The quick path: tap, type, print. The label grows out of the printer's
/// mouth while typing.
class QuickLabel extends ConsumerStatefulWidget {
  const QuickLabel({super.key});

  @override
  ConsumerState<QuickLabel> createState() => _QuickLabelState();
}

class _QuickLabelState extends ConsumerState<QuickLabel> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  LabelDocument _label(String id) =>
      LabelDocument.text(id, _field.text.trim(), media: currentMedia(ref));

  Future<void> _print() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final done = isPractice(ref.read(printerProvider).printer)
        ? l10n.practiceNothing
        : l10n.printDone;
    final label = savedTwin(ref.read(labelsProvider), _label(newLabelId()));
    if (!ref.read(printerProvider).isConnected) {
      await context.push(Routes.print, extra: label);
      return;
    }
    FocusScope.of(context).unfocus();
    final service = ref.read(printerServiceProvider);
    try {
      await printLabel(ref, label);
      messenger.showSnackBar(SnackBar(content: Text(done)));
      if (mounted) setState(_field.clear);
    } on PrintException catch (problem) {
      if (mounted) showPrintProblem(context, problem);
    } finally {
      // Said above; no need to say it again in [JobNote].
      if (service.state.value.last?.job.label?.id == label.id) {
        service.forgetLast();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final empty = _field.text.trim().isEmpty;
    final printing = ref.watch(printerProvider.select((s) => s.printing));
    ref.watch(currentMediaProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.slot,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Column(
            children: [
              const _Mouth(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                child: ClipRect(
                  clipper: const _BelowMouth(),
                  child: ExcludeSemantics(
                    child: LabelView(
                      label: empty
                          ? LabelDocument(id: 'empty', media: currentMedia(ref))
                          : _label('quick'),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Gap.l),
              TextField(
                key: const ValueKey('quick-text'),
                controller: _field,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(hintText: l10n.homeTypeHint),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Gap.m),
              _Keys(
                design: TextButton.icon(
                  onPressed: empty
                      ? null
                      : () => context.push(
                          Routes.editor,
                          extra: _label(newLabelId()),
                        ),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.onSlot,
                    disabledForegroundColor: colors.onSlotSoft,
                  ),
                  icon: const Icon(Icons.tune_rounded),
                  label: Text(l10n.homeDesign),
                ),
                print: KeyButton(
                  key: const ValueKey('quick-print'),
                  expand: true,
                  tone: KeyTone.main,
                  icon: Icons.print_rounded,
                  busy: printing,
                  label: printing ? l10n.printRunning : l10n.printAction,
                  onPressed: empty ? null : _print,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Design and Print side by side. In large letters Print gets a line of its
/// own, or its word would not fit.
class _Keys extends StatelessWidget {
  const _Keys({required this.design, required this.print});

  final Widget design;
  final Widget print;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(10) > 13) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.s,
        children: [print, design],
      );
    }
    return Row(
      spacing: Gap.m,
      children: [
        design,
        Expanded(child: print),
      ],
    );
  }
}

/// Two keys of the same size side by side, or one below the other in large
/// letters.
class _Side extends StatelessWidget {
  const _Side({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
    child: MediaQuery.textScalerOf(context).scale(10) > 13
        ? Column(spacing: Gap.s, children: children)
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.m,
              children: [for (final child in children) Expanded(child: child)],
            ),
          ),
  );
}

/// The slit the label comes out of.
class _Mouth extends StatelessWidget {
  const _Mouth();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Color(0xff050d10),
      borderRadius: BorderRadius.all(Radius.circular(5)),
    ),
    child: SizedBox(height: 10, width: double.infinity),
  );
}

class _BelowMouth extends CustomClipper<Rect> {
  const _BelowMouth();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-Gap.l, 0, size.width + Gap.l, size.height + Gap.l);

  @override
  bool shouldReclip(_BelowMouth old) => false;
}

class _Strip extends StatelessWidget {
  const _Strip({required this.labels, required this.onTap});

  final List<LabelDocument> labels;
  final ValueChanged<LabelDocument> onTap;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
    child: Row(
      spacing: Gap.l,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final label in labels)
          SizedBox(
            width: 176,
            child: InkWell(
              onTap: () => onTap(label),
              borderRadius: BorderRadius.circular(Gap.s),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LabelView(
                    key: ValueKey(label.id),
                    label: label,
                    // A label without words still needs a name to be read.
                    semanticLabel: label.title.isEmpty
                        ? mediaName(context.l10n, label.media)
                        : null,
                  ),
                  const SizedBox(height: Gap.s),
                  ExcludeSemantics(
                    child: Text(
                      label.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
