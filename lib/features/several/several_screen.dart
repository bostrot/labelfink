import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/model/label_series.dart';
import '../../core/render/label_pages.dart';
import '../../core/render/quiet.dart';
import '../../core/storage/label_check.dart';
import '../../core/storage/label_store.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../design/reading_width.dart';
import '../../l10n/l10n.dart';
import '../editor/media_picker.dart';
import '../editor/tools/text/text_size.dart';
import '../print/page_work.dart';

/// Many labels in one go: one design, one line of text for each.
class SeveralScreen extends ConsumerStatefulWidget {
  const SeveralScreen({required this.label, super.key});

  final LabelDocument label;

  @override
  ConsumerState<SeveralScreen> createState() => _SeveralScreenState();
}

class _SeveralScreenState extends ConsumerState<SeveralScreen> {
  late LabelDocument _label = _asList(widget.label);
  late LabelDocument _saved;

  /// Words with several lines, by what stands for them in the field.
  late final Map<String, String> _whole;
  late final _words = TextEditingController(text: _lines(_label).join('\n'));

  /// What comes out.
  final _sizes = PageWork();

  // Kept, because the last save happens after this screen is gone.
  late final LabelStore _store = ref.read(labelStoreProvider);
  late final AppLifecycleListener _lifecycle;

  /// A new list begins with the same size on all labels. One that was made
  /// before keeps what was chosen.
  static LabelDocument _asList(LabelDocument label) {
    final list = _withText(label);
    return list.series.others.isNotEmpty
        ? list
        : list.copyWith(series: list.series.copyWith(sameSize: true));
  }

  /// A label without any text gets one that fills it.
  static LabelDocument _withText(LabelDocument label) =>
      label.seriesText != null
      ? label
      : label.copyWith(
          elements: [
            ...label.elements,
            ...LabelDocument.text(label.id, '', media: label.media).elements,
          ],
          series: label.series.copyWith(on: 'text'),
        );

  static String _line(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ');

  static List<String> _lines(LabelDocument label) => [
    for (final words in [label.seriesText!.text, ...label.series.others])
      if (words.trim().isNotEmpty) _line(words),
  ];

  bool get _empty => _lines(_label).isEmpty;
  bool get _tooMany => _label.series.others.length >= LabelSeries.most;

  @override
  void initState() {
    super.initState();
    _saved = _label;
    _whole = {
      for (final element in _label.elements)
        if (element is TextElement) _line(element.text): element.text,
    };
    _store;
    _lifecycle = AppLifecycleListener(onInactive: _save, onPause: _save);
    _sizes.addListener(() => setState(() {}));
    _work();
  }

  @override
  void dispose() {
    _save();
    _sizes.dispose();
    _lifecycle.dispose();
    _words.dispose();
    super.dispose();
  }

  /// Everything is kept without asking, as in the editor.
  void _save() {
    final label = _label;
    if (_empty || labelContent(label) == labelContent(_saved)) return;
    _saved = label;
    unawaited(_write(label));
  }

  Future<void> _write(LabelDocument label) async {
    // Not while this screen is being taken away.
    await Future<void>.value();
    final stored = _store.labels.value
        .where((other) => other.id == label.id)
        .firstOrNull;
    try {
      // Printing and pinning happen outside of this screen.
      await _store.save(
        label.copyWith(printedAt: stored?.printedAt, pinned: stored?.pinned),
      );
    } on Object {
      if (!mounted) return;
      _saved = widget.label;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.editorSaveFailed)));
    }
  }

  void _change(LabelDocument label) {
    setState(() => _label = label);
    _work();
  }

  void _work() {
    if (_empty || _tooMany) return _sizes.clear();
    _sizes.start(ref.read(rendererProvider), _label);
  }

  void _type(String field) {
    Quiet.touched();
    final words = [
      for (final line in field.split('\n'))
        if (_line(line) case final line when line.isNotEmpty)
          _whole[line] ?? line,
    ];
    final text = _label.seriesText!;
    _change(
      _label.copyWith(
        elements: [
          for (final element in _label.elements)
            identical(element, text)
                ? text.copyWith(text: words.firstOrNull ?? '')
                : element,
        ],
        series: _label.series.copyWith(
          on: text.id,
          others: words.skip(1).toList(),
        ),
      ),
    );
  }

  /// Another text of the design is the one that changes. The one before keeps
  /// the words of the first label.
  void _choose(TextElement text) {
    _change(_label.copyWith(series: _label.series.copyWith(on: text.id)));
    _words.text = _lines(_label).join('\n');
  }

  Future<void> _fit(Iterable<LabelPage> pages) async {
    final label = _label;
    final next = await madeToFit(ref.read(rendererProvider), label, pages);
    if (mounted && identical(label, _label)) _change(next);
  }

  Future<void> _print() async {
    FocusScope.of(context).unfocus();
    _save();
    final before = _label;
    await context.push(Routes.print, extra: before);
    // The size of the words can be changed there too.
    final now = _store.labels.value
        .where((other) => other.id == before.id)
        .firstOrNull;
    if (!mounted || now == null || !identical(before, _label)) return;
    if (labelContent(now) == labelContent(before)) return;
    _saved = now;
    _change(now);
  }

  void _toEditor() {
    FocusScope.of(context).unfocus();
    _save();
    context.pushReplacement(Routes.editor, extra: _label);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pages = _sizes.pages;
    // Without room no size of the words helps.
    final hasRoom = _label.hasRoom;
    final misfits = [
      for (final page in pages)
        if (hasRoom && !page.fits) page,
    ];
    final tiny = [
      for (final page in pages)
        if (hasRoom && page.tiny) page,
    ];
    final texts = [
      for (final element in _label.elements)
        if (element is TextElement &&
            (element.text.trim().isNotEmpty ||
                identical(element, _label.seriesText)))
          element,
    ];
    // A phone on its side has no room for more than the text field.
    final cramped =
        MediaQuery.viewInsetsOf(context).bottom > 0 &&
        MediaQuery.sizeOf(context).height < 480;
    final side = EdgeInsets.symmetric(
      horizontal: Gap.screen + ReadingWidth.side(context),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.severalTitle),
        actions: [
          IconButton(
            tooltip: l10n.homeDesign,
            onPressed: _empty ? null : _toEditor,
            icon: const Icon(Icons.tune_rounded),
          ),
          const SizedBox(width: Gap.s),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (_) {
                Quiet.touched();
                return false;
              },
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: side,
                    sliver: SliverList.list(
                      children: [
                        const SizedBox(height: Gap.m),
                        TextField(
                          key: const ValueKey('several-words'),
                          controller: _words,
                          minLines: 3,
                          maxLines: 6,
                          keyboardType: TextInputType.multiline,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: l10n.severalWords,
                            alignLabelWithHint: true,
                            errorText: _tooMany
                                ? l10n.severalMost(LabelSeries.most)
                                : null,
                            errorMaxLines: 3,
                          ),
                          onChanged: _type,
                        ),
                        if (texts.length > 1) ...[
                          _heading(l10n.severalWhich),
                          Wrap(
                            spacing: Gap.s,
                            runSpacing: Gap.s,
                            children: [
                              for (final text in texts)
                                ChoiceKey(
                                  label: _line(text.text),
                                  selected: identical(text, _label.seriesText),
                                  onTap: () => _choose(text),
                                ),
                            ],
                          ),
                        ],
                        _heading(l10n.textSizeTitle),
                        TextSizePicker(
                          label: _label,
                          elementId: _label.seriesText!.id,
                          onChanged: _change,
                        ),
                        if (!hasRoom) ...[
                          const SizedBox(height: Gap.m),
                          const NoRoomNote(),
                        ],
                        if (misfits.isNotEmpty) ...[
                          const SizedBox(height: Gap.m),
                          MisfitNote(
                            pages: misfits,
                            onFit: () => _fit(misfits),
                          ),
                        ],
                        if (tiny.isNotEmpty) ...[
                          const SizedBox(height: Gap.m),
                          TinyNote(pages: tiny),
                        ],
                        if (!_empty && !_tooMany) ...[
                          _heading(l10n.severalCount(_label.count)),
                          WorkBar(isOn: _sizes.isSlow),
                        ],
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: side,
                    sliver: SliverList.separated(
                      itemCount: pages.length,
                      separatorBuilder: (_, _) => const SizedBox(height: Gap.l),
                      itemBuilder: (_, index) => _page(context, pages[index]),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(Gap.l),
                      child: Text(
                        mediaName(l10n, _label.media),
                        textAlign: TextAlign.center,
                        style: context.text.bodySmall,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!cramped)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.all(Gap.screen),
              child: ReadingWidth(
                child: KeyButton(
                  key: const ValueKey('several-print'),
                  tone: KeyTone.main,
                  expand: true,
                  icon: Icons.print_rounded,
                  label: _empty || _tooMany
                      ? l10n.printAction
                      : l10n.printCount(_label.count),
                  onPressed: _empty || _tooMany || !hasRoom ? null : _print,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: Gap.xl, bottom: Gap.m),
    child: Semantics(
      header: true,
      child: Text(title, style: context.text.titleLarge),
    ),
  );

  Widget _page(BuildContext context, LabelPage page) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabelView(label: page.label, semanticLabel: page.name),
      if (!_label.hasRoom)
        const SizedBox.shrink()
      else if (!page.fits)
        TooLargeNote(canFit: page.canFit, onFit: () => _fit([page]))
      else if (page.tiny || page.smaller)
        Padding(
          padding: const EdgeInsets.only(top: Gap.xs),
          child: Text(
            page.tiny ? context.l10n.textTiny : context.l10n.textSmaller,
            style: context.text.bodySmall,
          ),
        ),
    ],
  );
}

/// Shows that the labels below or above are still from before the last change.
/// Always takes the same room, so that nothing jumps.
class WorkBar extends StatelessWidget {
  const WorkBar({required this.isOn, super.key});

  final bool isOn;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.s),
    child: SizedBox(
      height: Gap.xs,
      child: isOn
          ? ExcludeSemantics(
              child: LinearProgressIndicator(
                color: context.colors.teal,
                backgroundColor: context.colors.line,
              ),
            )
          : null,
    ),
  );
}

/// Names the labels whose words do not fit, with one tap to make them.
class MisfitNote extends StatelessWidget {
  const MisfitNote({required this.pages, required this.onFit, super.key});

  final List<LabelPage> pages;
  final VoidCallback onFit;

  static const _most = 5;

  /// The first of them by name, and how many more there are.
  static String names(AppL10n l10n, List<LabelPage> pages) {
    final names = {for (final page in pages) _short(page.name)}.toList();
    final some = names.take(_most).join(' · ');
    return names.length > _most
        ? l10n.severalMore(some, names.length - _most)
        : some;
  }

  /// A name as long as a page helps nobody.
  static String _short(String name) {
    final letters = name.characters;
    return letters.length > _longest
        ? '${letters.take(_longest).string.trimRight()}…'
        : name;
  }

  static const _longest = 40;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canFit = pages.any((page) => page.canFit);
    final tooLong = pages.any((page) => !page.canFit);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        color: context.colors.sheet,
        borderRadius: BorderRadius.circular(Corner.card),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SheetRow(
              icon: Icons.warning_amber_rounded,
              color: context.colors.face,
              title: l10n.severalNotFit(math.max(1, pages.length)),
              subtitle: names(l10n, pages),
            ),
            if (canFit)
              Padding(
                padding: const EdgeInsets.only(
                  left: Gap.s,
                  right: Gap.s,
                  bottom: Gap.s,
                ),
                child: TextButton(
                  onPressed: onFit,
                  child: Text(l10n.severalMakeFit),
                ),
              ),
            if (tooLong)
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
                child: Text(l10n.textTooLong, style: context.text.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}

/// The cable is so thick that nothing is left of the label.
class NoRoomNote extends StatelessWidget {
  const NoRoomNote({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Material(
      color: context.colors.sheet,
      borderRadius: BorderRadius.circular(Corner.card),
      clipBehavior: Clip.antiAlias,
      child: SheetRow(
        icon: Icons.error_outline_rounded,
        color: context.colors.face,
        title: context.l10n.cablesNoRoom,
        subtitle: context.l10n.cablesNoRoomHint,
      ),
    ),
  );
}

/// Names the labels whose letters are hard to read.
class TinyNote extends StatelessWidget {
  const TinyNote({required this.pages, super.key});

  final List<LabelPage> pages;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Material(
      color: context.colors.sheet,
      borderRadius: BorderRadius.circular(Corner.card),
      clipBehavior: Clip.antiAlias,
      child: SheetRow(
        icon: Icons.info_outline_rounded,
        title: context.l10n.textTiny,
        subtitle: MisfitNote.names(context.l10n, pages),
      ),
    ),
  );
}
