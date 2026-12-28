import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/text_painter.dart';
import '../../../../design/colors.dart';
import '../../../../l10n/l10n.dart';
import '../../editor_controller.dart';
import '../editor_tool.dart';
import '../style_bar.dart';

class TextTool extends EditorTool {
  const TextTool();

  @override
  IconData get icon => Icons.title_rounded;

  @override
  String name(AppL10n l10n) => l10n.editorText;

  @override
  bool handles(LabelElement element) => element is TextElement;

  @override
  Future<void> add(BuildContext context, EditorController controller) async {
    final width = controller.label.media.dotsX * 0.6;
    controller.add(
      TextElement(
        id: controller.newId(),
        box: controller.centeredBox(width.roundToDouble(), 48),
        text: context.l10n.editorText,
        style: const InkTextStyle(size: InkTextPainter.largestSize),
      ),
    );
  }

  @override
  Widget panel(
    BuildContext context,
    EditorController controller,
    LabelElement element,
  ) => _TextPanel(
    key: ValueKey(element.id),
    controller: controller,
    element: element as TextElement,
  );
}

class _TextPanel extends StatefulWidget {
  const _TextPanel({
    required this.controller,
    required this.element,
    super.key,
  });

  final EditorController controller;
  final TextElement element;

  @override
  State<_TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<_TextPanel> {
  late final _field = TextEditingController(text: widget.element.text);
  final _focus = FocusNode();
  Timer? _pause;
  ScaffoldState? _screen;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
    _typeIfAsked();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screen = Scaffold.maybeOf(context);
  }

  @override
  void didUpdateWidget(_TextPanel old) {
    super.didUpdateWidget(old);
    final text = widget.element.text;
    if (_field.text != text) {
      _field.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    _typeIfAsked();
  }

  /// After a tap on the text on the label.
  void _typeIfAsked() {
    final controller = widget.controller;
    if (!controller.wantsToType) return;
    controller.typingStarts();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _field.selection = TextSelection.collapsed(offset: _field.text.length);
      // Also when the cursor is still there but the keyboard was put away.
      final field = _focus.context
          ?.findAncestorStateOfType<EditableTextState>();
      field == null ? _focus.requestFocus() : field.requestKeyboard();
    });
  }

  void _focusChanged() {
    if (!_focus.hasFocus) {
      _endTyping();
    } else if (_field.text == context.l10n.editorText) {
      // Nobody wants the word "Text": the first letter typed replaces it.
      _field.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _field.text.length,
      );
    }
  }

  /// Typing without a longer pause is one step to undo.
  void _type(String text) {
    widget.controller.beginGesture();
    widget.controller.update(widget.element.copyWith(text: text));
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 700), _endTyping);
  }

  void _endTyping() {
    if (_pause == null) return;
    _pause!.cancel();
    _pause = null;
    widget.controller.endGesture();
  }

  @override
  void dispose() {
    _focus.dispose();
    _field.dispose();
    if (_pause != null) {
      _pause!.cancel();
      // Not while the screen is being built, and not when it is gone.
      final (screen, controller) = (_screen, widget.controller);
      scheduleMicrotask(() {
        if (screen?.mounted ?? false) controller.endGesture();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
        child: TextField(
          controller: _field,
          focusNode: _focus,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: context.l10n.homeTypeHint,
            labelText: context.l10n.editorText,
          ),
          onChanged: _type,
        ),
      ),
      const SizedBox(height: Gap.m),
      StyleBar(
        style: widget.element.style,
        sample: widget.element.text,
        controller: widget.controller,
        onChanged: (style) =>
            widget.controller.update(widget.element.copyWith(style: style)),
      ),
    ],
  );
}
