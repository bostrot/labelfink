import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../core/render/label_pages.dart';
import '../../core/storage/label_check.dart';
import '../../core/storage/label_store.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../l10n/l10n.dart';
import 'arrange_panel.dart';
import 'editor_controller.dart';
import 'geometry.dart';
import 'label_canvas.dart';
import 'media_picker.dart';
import 'tools/editor_tool.dart';
import 'tools/image/image_tool.dart';
import 'tools/text/text_size.dart';

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({required this.label, this.picture, super.key});

  final LabelDocument label;

  /// To crop and put on the label right away.
  final Uint8List? picture;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  static const _pause = Duration(milliseconds: 800);

  /// A phone on its side.
  static const double _low = 480;

  late final EditorController _controller = EditorController(widget.label);
  late final _Settled _settled = _Settled(_controller);
  late final AppLifecycleListener _lifecycle;

  // Kept, because the last save happens after this screen is gone.
  late final LabelStore _store = ref.read(labelStoreProvider);
  late LabelDocument _saved = widget.label;
  Future<void> _saving = Future.value();
  Timer? _timer;
  bool _arranging = false;

  @override
  void initState() {
    super.initState();
    _store;
    _controller
      ..addListener(_saveSoon)
      ..addListener(_showField);
    // Android may close the app any time after it is out of sight.
    _lifecycle = AppLifecycleListener(onInactive: _save, onPause: _save);
    if (widget.picture case final picture?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(ImageTool.addBytes(context, _controller, picture));
        }
      });
    }
  }

  @override
  void dispose() {
    unawaited(_save());
    _lifecycle.dispose();
    _settled.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The keys to arrange things are where the field for typing goes.
  void _showField() {
    if (_arranging && _controller.wantsToType) {
      setState(() => _arranging = false);
    }
  }

  void _saveSoon() {
    _timer?.cancel();
    if (!identical(_controller.label, _saved)) _timer = Timer(_pause, _save);
  }

  /// Everything is kept without asking; there is no save button.
  Future<void> _save() {
    _timer?.cancel();
    final label = _controller.label;
    if (identical(label, _saved)) return _saving;
    final before = _saved;
    _saved = label;
    // One after the other: they write to the same file.
    return _saving = _saving.then((_) async {
      final stored = _store.labels.value
          .where((other) => other.id == label.id)
          .firstOrNull;
      // A new label nobody put anything on is not worth keeping.
      if (label.isEmpty && stored == null) return;
      try {
        // Printing and pinning happen outside of the editor.
        await _store.save(
          label.copyWith(printedAt: stored?.printedAt, pinned: stored?.pinned),
        );
      } on Object {
        if (identical(_saved, label)) _saved = before;
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.editorSaveFailed)));
      }
    });
  }

  Future<void> _print() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await _save();
    if (!mounted) return;
    final before = _controller.label;
    await context.push(Routes.print, extra: before);
    // The size of the words can be changed there too.
    final now = _store.labels.value
        .where((other) => other.id == before.id)
        .firstOrNull;
    if (!mounted || now == null || !identical(before, _controller.label)) {
      return;
    }
    if (labelContent(now) == labelContent(before)) return;
    _controller.change(now);
  }

  /// The same design with other words.
  Future<void> _several() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await _save();
    if (!mounted) return;
    final label = _controller.label;
    final series = label.series;
    context.pushReplacement(
      Routes.several,
      extra: series.others.isEmpty
          ? label.copyWith(series: series.copyWith(on: _controller.selectedId))
          : label,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) => unawaited(_save()),
    child: ListenableBuilder(
      listenable: _settled,
      builder: (context, _) => Scaffold(
        appBar: _bar(context),
        body: SafeArea(top: false, child: _body(context)),
      ),
    ),
  );

  AppBar _bar(BuildContext context) {
    final l10n = context.l10n;
    return AppBar(
      toolbarHeight: MediaQuery.sizeOf(context).height < _low ? 56 : 72,
      titleSpacing: 0,
      title: TextButton(
        onPressed: () => showMediaPicker(context, _controller),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: Gap.s),
        ),
        // The size never breaks: "Imprimer" leaves less room than "Print".
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            mediaName(l10n, _controller.label.media).replaceFirst(' · ', '\n'),
          ),
        ),
      ),
      actions: [
        IconButton(
          tooltip: l10n.editorUndo,
          onPressed: _controller.canUndo ? _controller.undo : null,
          icon: const Icon(Icons.undo_rounded),
        ),
        IconButton(
          tooltip: l10n.editorRedo,
          onPressed: _controller.canRedo ? _controller.redo : null,
          icon: const Icon(Icons.redo_rounded),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(end: Gap.m),
          child: KeyButton(
            tone: KeyTone.main,
            icon: Icons.print_rounded,
            label: l10n.printAction,
            onPressed: _controller.label.isEmpty ? null : _print,
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    // While typing the label and the text field need all the room.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        // Too low for one above the other, as on a phone on its side.
        final beside = height < 360 && constraints.maxWidth >= 560;
        return Column(
          children: [
            Expanded(
              // One widget for both directions: another one would throw the
              // text field away, and the keyboard with it.
              child: Flex(
                direction: beside ? Axis.horizontal : Axis.vertical,
                children: [
                  Expanded(child: LabelCanvas(controller: _controller)),
                  Flexible(
                    flex: beside ? 1 : 0,
                    child: _settings(
                      context,
                      typing: typing,
                      beside: beside,
                      height: beside
                          ? double.infinity
                          : height * (typing ? 0.6 : 0.42),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: typing ? Gap.s : Gap.l),
            if (!typing) _ToolBar(controller: _controller),
          ],
        );
      },
    );
  }

  /// What can be done with the selected element.
  Widget _settings(
    BuildContext context, {
    required bool typing,
    required bool beside,
    required double height,
  }) {
    final l10n = context.l10n;
    final selected = _controller.selected;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Warning(controller: _controller, typing: typing),
        if (selected == null)
          Flexible(
            flex: beside ? 1 : 0,
            // Little room while the keyboard is still on its way out.
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Gap.screen),
              child: Text(
                _controller.label.isEmpty
                    ? l10n.editorEmpty
                    : l10n.editorNothingSelected,
                style: context.text.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ),
          )
        else ...[
          if (!typing)
            _ElementBar(
              controller: _controller,
              arranging: _arranging,
              onArrange: () => setState(() => _arranging = !_arranging),
              onSeveral: _several,
            ),
          if (!typing || !beside) const SizedBox(height: Gap.m),
          Flexible(
            // What is above goes when the keyboard comes. Without a key the
            // text field would be made anew then, which closes the keyboard.
            key: const ValueKey('panel'),
            flex: beside ? 1 : 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: height),
              child: SingleChildScrollView(
                // Room for the label on the frame of a text field.
                padding: const EdgeInsets.only(top: Gap.s),
                child: _arranging
                    ? ArrangePanel(controller: _controller)
                    : Column(
                        children: [
                          for (final tool in editorTools)
                            if (tool.handles(selected))
                              tool.panel(context, _controller, selected),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The controller without the many small steps of a drag: only the label
/// itself has to follow the finger.
class _Settled extends ChangeNotifier {
  _Settled(this._controller) {
    _controller.addListener(_pass);
  }

  final EditorController _controller;

  void _pass() {
    if (!_controller.isDragging) notifyListeners();
  }

  @override
  void dispose() {
    _controller.removeListener(_pass);
    super.dispose();
  }
}

/// Says when something will not come out whole.
class _Warning extends ConsumerStatefulWidget {
  const _Warning({required this.controller, required this.typing});

  final EditorController controller;

  /// Then only what typing can change.
  final bool typing;

  @override
  ConsumerState<_Warning> createState() => _WarningState();
}

class _WarningState extends ConsumerState<_Warning> {
  LabelDocument? _checked;

  /// Set while some words do not fit into their box.
  LabelPage? _tooLarge;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  @override
  void didUpdateWidget(_Warning old) {
    super.didUpdateWidget(old);
    unawaited(_check());
  }

  Future<void> _check() async {
    final label = widget.controller.label;
    if (identical(label, _checked)) return;
    _checked = label;
    final LabelPage page;
    try {
      page = (await settle(
        ref.read(rendererProvider),
        label,
        look: () {
          if (!mounted || !identical(label, _checked)) throw const OldWork();
        },
      )).first;
    } on OldWork {
      return;
    }
    if (!mounted || !identical(label, _checked)) return;
    final next = page.fits ? null : page;
    if (next != _tooLarge) setState(() => _tooLarge = next);
  }

  Future<void> _fit(LabelPage page) async {
    final controller = widget.controller;
    final label = controller.label;
    final next = await madeToFit(ref.read(rendererProvider), label, [page]);
    if (mounted && identical(label, controller.label)) controller.change(next);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final l10n = context.l10n;
    final colors = context.colors;
    final outside = controller.firstOutside;
    if (_tooLarge case final page? when outside == null || widget.typing) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
        child: TooLargeNote(canFit: page.canFit, onFit: () => _fit(page)),
      );
    }
    if (widget.typing) return const SizedBox.shrink();
    final selected = controller.selected;
    final near =
        outside == null &&
        selected != null &&
        controller.fit(selected) == Fit.nearEnd;
    if (outside == null && !near) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Icon(
              outside != null
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline_rounded,
              size: 20,
              color: outside != null ? colors.face : colors.inkSoft,
            ),
            const SizedBox(width: Gap.s),
            Expanded(
              child: Text(
                outside != null ? l10n.editorOutside : l10n.editorNearEnd,
                style: context.text.bodySmall!.copyWith(
                  color: outside != null ? colors.face : null,
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                final id = outside?.id ?? selected!.id;
                controller
                  ..select(id)
                  ..bringInside(id);
              },
              child: Text(l10n.editorBringInside),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolBar extends StatelessWidget {
  const _ToolBar({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.sheet,
    child: SizedBox(
      height: 72,
      child: Row(
        children: [
          for (final tool in editorTools)
            Expanded(
              child: InkWell(
                onTap: () => tool.add(context, controller),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 2,
                  children: [
                    Icon(tool.icon, color: context.colors.ink),
                    Text(
                      tool.name(context.l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _ElementBar extends StatelessWidget {
  const _ElementBar({
    required this.controller,
    required this.arranging,
    required this.onArrange,
    required this.onSeveral,
  });

  final EditorController controller;
  final bool arranging;
  final VoidCallback onArrange;
  final VoidCallback onSeveral;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final id = controller.selectedId!;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: Row(
        children: [
          ChoiceKey(
            icon: Icons.open_with_rounded,
            label: l10n.editorArrange,
            selected: arranging,
            onTap: onArrange,
          ),
          const SizedBox(width: Gap.s),
          if (controller.selected is TextElement) ...[
            ChoiceKey(
              icon: Icons.format_list_bulleted_rounded,
              label: l10n.severalTitle,
              selected: controller.label.series.others.isNotEmpty,
              onTap: onSeveral,
            ),
            const SizedBox(width: Gap.s),
          ],
          for (final (icon, name, action) in [
            (
              Icons.copy_rounded,
              l10n.editorDuplicate,
              () => controller.duplicate(id),
            ),
            (
              Icons.delete_outline_rounded,
              l10n.editorDelete,
              () => controller.remove(id),
            ),
            if (controller.label.elements.length > 1) ...[
              (
                Icons.navigate_before_rounded,
                l10n.editorPrevious,
                () => controller.selectNext(-1),
              ),
              (
                Icons.navigate_next_rounded,
                l10n.editorNext,
                controller.selectNext,
              ),
            ],
          ])
            IconButton(tooltip: name, onPressed: action, icon: Icon(icon)),
        ],
      ),
    );
  }
}
