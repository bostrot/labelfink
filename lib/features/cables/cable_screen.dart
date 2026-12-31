import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/catalog/motif.dart';
import '../../core/model/cable_fold.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/render/label_pages.dart';
import '../../core/storage/label_check.dart';
import '../../core/storage/label_store.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../design/reading_width.dart';
import '../../l10n/l10n.dart';
import '../editor/media_picker.dart';
import '../editor/tools/motif/motif_tool.dart';
import '../editor/tools/text/text_size.dart';
import '../motifs/motif_browser.dart';
import 'cable_design.dart';
import 'cable_drawing.dart';

/// A label for a cable: choose, type, print.
class CableScreen extends ConsumerStatefulWidget {
  const CableScreen({required this.label, super.key});

  /// Made by [CableDesign.draw].
  final LabelDocument label;

  @override
  ConsumerState<CableScreen> createState() => _CableScreenState();
}

/// What is wrong with the label, if anything.
enum _Trouble { none, noRoom, tooLarge, small, short }

class _CableScreenState extends ConsumerState<CableScreen> {
  late CableDesign _design =
      CableDesign.of(
        widget.label,
        mirrored:
            context
                .getInheritedWidgetOfExactType<Directionality>()
                ?.textDirection ==
            TextDirection.rtl,
      ) ??
      CableDesign(text: '', media: widget.label.media);
  late LabelDocument _label = widget.label;
  late LabelDocument _saved = widget.label;
  late final _text = TextEditingController(text: _design.text);
  late final _other = TextEditingController(text: _design.fold.otherEnd);
  // Kept, because the last save happens after this screen is gone.
  late final LabelStore _store = ref.read(labelStoreProvider);
  late final AppLifecycleListener _lifecycle;
  _Trouble _trouble = _Trouble.none;

  /// Still the words of the template: the first letter typed replaces them.
  late bool _sample = _store.labels.value.every(
    (other) => other.id != widget.label.id,
  );

  CableFold get _fold => _design.fold;

  @override
  void initState() {
    super.initState();
    _store;
    _lifecycle = AppLifecycleListener(onInactive: _save, onPause: _save);
    unawaited(_check());
  }

  @override
  void dispose() {
    _save();
    _lifecycle.dispose();
    _text.dispose();
    _other.dispose();
    super.dispose();
  }

  /// Everything is kept without asking, as in the editor.
  void _save() {
    final label = _label;
    if (labelContent(label) == labelContent(_saved)) return;
    if (_design.text.trim().isEmpty) return;
    _saved = label;
    unawaited(_write(label));
  }

  Future<void> _write(LabelDocument label) async {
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

  void _change(CableDesign design) {
    // Both or none: what is printed is what the screen says.
    final label = design
        .draw(widget.label.id)
        .copyWith(name: widget.label.name, series: _label.series);
    setState(() {
      _design = design;
      _label = label;
    });
    unawaited(_check());
  }

  void _changeFold(CableFold fold) => _change(_design.copyWith(fold: fold));

  Future<void> _check() async {
    final design = _design;
    final media = design.media;
    var trouble = _Trouble.none;
    if (!design.fold.hasRoom(media)) {
      trouble = _Trouble.noRoom;
    } else {
      final renderer = ref.read(rendererProvider);
      for (final end in _label.ends) {
        final text = end.elements.whereType<TextElement>().firstOrNull;
        if (text == null || text.text.trim().isEmpty) continue;
        final fit = (await renderer.fit(text, onCable: true))!;
        // Somebody who chose small letters knows.
        if (design.size == null && fit.size < CableDesign.leastLetters) {
          trouble = _Trouble.small;
        }
      }
      if (trouble != _Trouble.small &&
          (await settle(renderer, _label)).any((page) => !page.fits)) {
        trouble = _Trouble.tooLarge;
      }
      if (trouble == _Trouble.none && !design.fold.reachesRound(media)) {
        trouble = _Trouble.short;
      }
    }
    if (!mounted || !identical(design, _design) || trouble == _trouble) return;
    setState(() => _trouble = trouble);
  }

  /// Another size for the words.
  void _resize(LabelDocument label) {
    setState(() {
      _label = label;
      _design = CableDesign.of(label, mirrored: _design.mirrored) ?? _design;
    });
    unawaited(_check());
  }

  Future<void> _fit() async {
    final label = _label;
    final renderer = ref.read(rendererProvider);
    final pages = await settle(renderer, label);
    final next = await madeToFit(renderer, label, pages);
    if (mounted && identical(label, _label)) _resize(next);
  }

  /// The same design for more cables.
  void _several() {
    FocusScope.of(context).unfocus();
    _save();
    context.pushReplacement(Routes.several, extra: _label);
  }

  Future<void> _otherMotif() async {
    final motif = await MotifTool.pick(context);
    if (motif != null && mounted) {
      _change(_design.copyWith(motif: () => motif));
    }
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
    _resize(now);
  }

  void _toEditor() {
    FocusScope.of(context).unfocus();
    _save();
    context.pushReplacement(Routes.editor, extra: _label);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final media = _design.media;
    final style = _fold.styleOn(media);
    final tail = media.tailMm > 0;
    final way = tail
        ? CableWay.tail
        : style == CableStyle.flag
        ? CableWay.flag
        : CableWay.wrap;
    final empty = _design.text.trim().isEmpty;
    // A phone on its side has no room for more than the text field.
    final cramped =
        MediaQuery.viewInsetsOf(context).bottom > 0 &&
        MediaQuery.sizeOf(context).height < 480;
    const side = EdgeInsets.symmetric(horizontal: Gap.screen);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.cablesTitle),
        actions: [
          IconButton(
            tooltip: l10n.severalTitle,
            onPressed: empty ? null : _several,
            icon: const Icon(Icons.format_list_bulleted_rounded),
          ),
          IconButton(
            tooltip: l10n.homeDesign,
            onPressed: empty ? null : _toEditor,
            icon: const Icon(Icons.tune_rounded),
          ),
          const SizedBox(width: Gap.s),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.symmetric(
                horizontal: ReadingWidth.side(context),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Gap.screen,
                    Gap.m,
                    Gap.screen,
                    Gap.s,
                  ),
                  // On its side a phone shows the text field as well.
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.3,
                      ),
                      child: LabelView(label: _label),
                    ),
                  ),
                ),
                Text(
                  mediaName(l10n, media),
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall,
                ),
                // Always a place of its own: the text field below would be made
                // anew otherwise, which closes the keyboard.
                if (_trouble == _Trouble.none)
                  const SizedBox.shrink()
                else
                  _warning(context),
                const SizedBox(height: Gap.l),
                Padding(
                  padding: side,
                  child: TextField(
                    key: const ValueKey('cable-text'),
                    controller: _text,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: l10n.cablesText),
                    onTap: () {
                      if (!_sample) return;
                      _sample = false;
                      _text.selection = TextSelection(
                        baseOffset: 0,
                        extentOffset: _text.text.length,
                      );
                    },
                    onChanged: (text) {
                      _sample = false;
                      _change(_design.copyWith(text: text));
                    },
                  ),
                ),
                const SizedBox(height: Gap.m),
                _motifs(context),
                SectionTitle(l10n.textSizeTitle),
                Padding(
                  padding: side,
                  child: TextSizePicker(
                    label: _label,
                    elementId: 'text',
                    onChanged: _resize,
                  ),
                ),
                if (!tail) ...[
                  SectionTitle(l10n.cablesThickness),
                  _thickness(context),
                ],
                SectionTitle(l10n.cablesHow),
                if (!tail)
                  Padding(
                    padding: side,
                    child: Wrap(
                      spacing: Gap.s,
                      runSpacing: Gap.s,
                      children: [
                        for (final (value, name) in [
                          (CableStyle.flag, l10n.cablesFlag),
                          (CableStyle.wrap, l10n.cablesWrap),
                        ])
                          ChoiceKey(
                            label: name,
                            selected: style == value,
                            onTap: () =>
                                _changeFold(_fold.copyWith(style: value)),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(Gap.screen),
                  child: Column(
                    spacing: Gap.m,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: CableDrawing(way: way, turnBack: _fold.turnBack),
                      ),
                      ExcludeSemantics(
                        child: Text(
                          CableDrawing.words(l10n, way),
                          textAlign: TextAlign.center,
                          style: context.text.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                _more(context, flag: way != CableWay.wrap),
                const SizedBox(height: Gap.xl),
              ],
            ),
          ),
          if (!cramped)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.all(Gap.screen),
              child: ReadingWidth(
                child: KeyButton(
                  key: const ValueKey('cable-print'),
                  tone: KeyTone.main,
                  expand: true,
                  icon: Icons.print_rounded,
                  label: l10n.printAction,
                  onPressed: empty || _trouble == _Trouble.noRoom
                      ? null
                      : _print,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _warning(BuildContext context) {
    final l10n = context.l10n;
    if (_trouble == _Trouble.tooLarge) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Gap.screen, Gap.m, Gap.screen, 0),
        child: TooLargeNote(canFit: _design.size != null, onFit: _fit),
      );
    }
    final flag = _fold.styleOn(_design.media) == CableStyle.flag;
    final (text, serious) = switch (_trouble) {
      _Trouble.noRoom => (
        '${l10n.cablesNoRoom}\n${l10n.cablesNoRoomHint}',
        true,
      ),
      _Trouble.small => (l10n.cablesTooLong, true),
      _ => (l10n.cablesTooShort, false),
    };
    final color = serious ? context.colors.face : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.screen, Gap.m, Gap.screen, 0),
      child: Semantics(
        liveRegion: true,
        child: Row(
          spacing: Gap.s,
          children: [
            Icon(
              serious
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline_rounded,
              size: 20,
              color: color ?? context.colors.inkSoft,
            ),
            Expanded(
              child: Text(
                text,
                style: context.text.bodySmall!.copyWith(color: color),
              ),
            ),
            if (_trouble == _Trouble.noRoom &&
                flag &&
                _design.media.tailMm == 0)
              TextButton(
                onPressed: () =>
                    _changeFold(_fold.copyWith(style: CableStyle.wrap)),
                child: Text(l10n.cablesWrap),
              ),
          ],
        ),
      ),
    );
  }

  Widget _motifs(BuildContext context) {
    final l10n = context.l10n;
    final catalog = ref.read(motifCatalogProvider);
    const usual = [
      'cables-network',
      'cables-plug',
      'cables-usb-charger',
      'cables-monitor',
      'cables-router',
    ];
    final chosen = _design.motif;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: Row(
        spacing: Gap.s,
        children: [
          ChoiceKey(
            label: l10n.cablesNoMotif,
            selected: chosen == null,
            onTap: () => _change(_design.copyWith(motif: () => null)),
          ),
          for (final id in [
            if (chosen != null && !usual.contains(chosen)) chosen,
            ...usual,
          ])
            if (catalog[id] case final motif?)
              _MotifKey(
                motif: motif,
                name: catalog.nameOf(id, l10n.localeName.split('_').first),
                selected: chosen == id,
                onTap: () => _change(_design.copyWith(motif: () => id)),
              ),
          IconToggle(
            icon: Icons.more_horiz_rounded,
            name: l10n.editorOtherMotif,
            selected: false,
            onTap: _otherMotif,
          ),
        ],
      ),
    );
  }

  Widget _thickness(BuildContext context) {
    final l10n = context.l10n;
    final now = _fold.thicknessMm;
    void choose(double mm) => _changeFold(_fold.copyWith(thicknessMm: mm));
    return Column(
      spacing: Gap.m,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: Gap.s,
              runSpacing: Gap.s,
              children: [
                for (final (mm, name) in [
                  (CableFold.thinMm, l10n.cablesThin),
                  (CableFold.networkMm, l10n.cablesNetwork),
                  (CableFold.powerMm, l10n.cablesPower),
                ])
                  ChoiceKey(
                    label: name,
                    selected: now == mm,
                    onTap: () => choose(mm),
                  ),
              ],
            ),
          ),
        ),
        Sheet(
          children: [
            Semantics(
              container: true,
              child: SheetRow(
                title: l10n.cablesMillimetres,
                trailing: CountStepper(
                  value: now.round(),
                  min: CableFold.thinnestMm.round(),
                  max: CableFold.thickestMm.round(),
                  lessLabel: l10n.cablesThinner,
                  moreLabel: l10n.cablesThicker,
                  onChanged: (mm) => choose(mm.toDouble()),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _more(BuildContext context, {required bool flag}) {
    final l10n = context.l10n;
    final both = _fold.otherEnd != null;
    void turnBack(bool on) => _changeFold(_fold.copyWith(turnBack: on));
    void bothEnds(bool on) =>
        _changeFold(_fold.copyWith(otherEnd: () => on ? _other.text : null));
    return Sheet(
      children: [
        MergeSemantics(
          child: SheetRow(
            title: l10n.cablesBothEnds,
            subtitle: l10n.cablesBothEndsHint,
            onTap: () => bothEnds(!both),
            trailing: Switch(value: both, onChanged: bothEnds),
          ),
        ),
        if (both)
          Padding(
            padding: const EdgeInsets.all(Gap.l),
            child: TextField(
              key: const ValueKey('cable-other'),
              controller: _other,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l10n.cablesOtherText,
                helperText: l10n.cablesOtherHint,
                helperMaxLines: 3,
              ),
              onChanged: (_) => bothEnds(true),
            ),
          ),
        if (flag)
          MergeSemantics(
            child: SheetRow(
              title: l10n.cablesTurnBack,
              subtitle: l10n.cablesTurnBackHint,
              onTap: () => turnBack(!_fold.turnBack),
              trailing: Switch(value: _fold.turnBack, onChanged: turnBack),
            ),
          ),
      ],
    );
  }
}

/// A [ChoiceKey] with a motif in place of words.
class _MotifKey extends StatelessWidget {
  const _MotifKey({
    required this.motif,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final Motif motif;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: name,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Material(
        color: context.colors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? context.colors.teal : context.colors.line,
            width: selected ? 3 : 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Padding(
              padding: const EdgeInsets.all(Gap.s),
              child: MotifPicture(motif),
            ),
          ),
        ),
      ),
    ),
  );
}
