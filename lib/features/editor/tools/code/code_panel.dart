import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/code_painter.dart';
import '../../../../design/colors.dart';
import '../../../../design/keys.dart';
import '../../../../l10n/l10n.dart';
import '../../editor_controller.dart';
import 'code_check.dart';
import 'code_content.dart';
import 'code_tool.dart';

enum _Form { text, link, wifi, contact }

/// Kind of code, what it says, and whether it can be scanned.
class CodePanel extends StatefulWidget {
  const CodePanel({required this.controller, required this.code, super.key});

  final EditorController controller;
  final CodeElement code;

  @override
  State<CodePanel> createState() => _CodePanelState();
}

class _CodePanelState extends State<CodePanel> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  final _third = TextEditingController();
  bool _hidden = false;
  _Form _form = _Form.text;

  /// What the fields stand for; anything else came from undo or redo.
  String _data = '';

  bool get _isQr => widget.code.kind == CodeKind.qr;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  @override
  void didUpdateWidget(CodePanel old) {
    super.didUpdateWidget(old);
    if (widget.code.data != _data ||
        !_isQr && _form != _Form.text ||
        old.code.kind != widget.code.kind) {
      _fill();
    }
  }

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _third.dispose();
    super.dispose();
  }

  void _fill() {
    _data = widget.code.data;
    final content = _isQr ? CodeContent.read(_data) : TextContent(_data);
    final (form, fields) = switch (content) {
      // Nothing written yet: stay with the form that is open.
      TextContent(text: '') when _isQr => (_form, const <String>[]),
      TextContent(:final text) => (_Form.text, [text]),
      LinkContent(:final address) => (_Form.link, [address]),
      WifiContent(:final name, :final password) => (
        _Form.wifi,
        [name, password],
      ),
      ContactContent(:final name, :final phone, :final email) => (
        _Form.contact,
        [name, phone, email],
      ),
    };
    _form = form;
    _hidden = content is WifiContent && content.hidden;
    for (final (index, field) in [_first, _second, _third].indexed) {
      final text = index < fields.length ? fields[index] : '';
      if (field.text != text) field.value = _atEnd(text);
    }
  }

  /// With a cursor, so that typing can go on after undo.
  static TextEditingValue _atEnd(String text) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  void _changed() {
    _data = _isQr
        ? switch (_form) {
            _Form.text => TextContent(_first.text),
            _Form.link => LinkContent(_first.text),
            _Form.wifi => WifiContent(
              name: _first.text,
              password: _second.text,
              hidden: _hidden,
            ),
            _Form.contact => ContactContent(
              name: _first.text,
              phone: _second.text,
              email: _third.text,
            ),
          }.encode()
        : _first.text;
    widget.controller.update(widget.code.copyWith(data: _data));
  }

  void _open(_Form form) {
    if (form == _form) return;
    // A text can be a link; anything else starts empty.
    final keep =
        {_Form.text, _Form.link}.containsAll([form, _form]) &&
        !_first.text.contains(RegExp(r'\s'));
    setState(() {
      _form = form;
      _hidden = false;
      if (!keep) _first.clear();
      _second.clear();
      _third.clear();
    });
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final code = widget.code;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        _row([
          for (final (kind, name) in const [
            (CodeKind.qr, 'QR'),
            (CodeKind.code128, 'Code 128'),
            (CodeKind.ean13, 'EAN-13'),
            (CodeKind.dataMatrix, 'Data Matrix'),
          ])
            ChoiceKey(
              label: name,
              selected: code.kind == kind,
              onTap: () {
                if (code.kind == kind) return;
                widget.controller.update(
                  CodeTool.changed(widget.controller, code, kind),
                );
              },
            ),
        ]),
        if (_isQr)
          _row([
            for (final (form, icon, name) in [
              (_Form.text, Icons.notes_rounded, l10n.codeText),
              (_Form.link, Icons.link_rounded, l10n.codeLink),
              (_Form.wifi, Icons.wifi_rounded, l10n.codeWifi),
              (_Form.contact, Icons.person_outline_rounded, l10n.codeContact),
            ])
              ChoiceKey(
                icon: icon,
                label: name,
                selected: _form == form,
                onTap: () => _open(form),
              ),
          ]),
        _Status(controller: widget.controller, code: code),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          // One for all fields: typing in several is one step to undo.
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (focused) => focused
                ? widget.controller.beginGesture()
                : widget.controller.endGesture(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Gap.m,
              children: _fields(l10n),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(List<Widget> children) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
    child: Row(spacing: Gap.s, children: children),
  );

  List<Widget> _fields(AppL10n l10n) {
    if (CodePainter.isFlat(widget.code.kind)) {
      return [
        widget.code.kind == CodeKind.ean13
            ? _eanField(l10n)
            : _field(_first, l10n.editorCodeContent, plain: true),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ChoiceKey(
            label: l10n.codeBelow,
            selected: widget.code.showText,
            onTap: () => widget.controller.update(
              widget.code.copyWith(showText: !widget.code.showText),
            ),
          ),
        ),
      ];
    }
    if (!_isQr) return [_field(_first, l10n.editorCodeContent)];
    return switch (_form) {
      _Form.text => [_field(_first, l10n.editorCodeContent, lines: 3)],
      _Form.link => [
        _field(_first, l10n.codeLink, keyboard: TextInputType.url, plain: true),
      ],
      _Form.wifi => [
        _field(_first, l10n.codeWifiName, plain: true),
        _field(
          _second,
          l10n.codeWifiPassword,
          plain: true,
          helper: switch (_second.text.length) {
            0 => l10n.codeWifiOpen,
            < 8 => l10n.codeWifiShort,
            _ => null,
          },
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ChoiceKey(
            label: l10n.codeWifiHidden,
            selected: _hidden,
            onTap: () {
              setState(() => _hidden = !_hidden);
              _changed();
            },
          ),
        ),
      ],
      _Form.contact => [
        _field(
          _first,
          l10n.codeName,
          keyboard: TextInputType.name,
          capitals: TextCapitalization.words,
        ),
        _field(
          _second,
          l10n.codePhone,
          keyboard: TextInputType.phone,
          plain: true,
        ),
        _field(
          _third,
          l10n.codeEmail,
          keyboard: TextInputType.emailAddress,
          plain: true,
        ),
      ],
    };
  }

  Widget _eanField(AppL10n l10n) {
    final digits = _first.text;
    final last = digits.length < 12 ? null : CodePainter.eanCheckDigit(digits);
    final wrong = digits.length == 13 && digits[12] != '$last';
    return _field(
      _first,
      l10n.editorCodeContent,
      keyboard: TextInputType.number,
      plain: true,
      formatters: [
        TextInputFormatter.withFunction((old, value) {
          final text = toPlainDigits(value.text).replaceAll(RegExp(r'\D'), '');
          if (text == value.text) return value;
          return TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
        }),
        LengthLimitingTextInputFormatter(13),
      ],
      helper: last == null
          ? l10n.codeEanLength
          : digits.length == 12
          ? l10n.codeEanCheck(last)
          : null,
      error: wrong ? l10n.codeEanWrong(last!) : null,
    );
  }

  /// With [plain] the keyboard does not correct, learn or suggest anything.
  Widget _field(
    TextEditingController text,
    String label, {
    TextInputType? keyboard,
    TextCapitalization capitals = TextCapitalization.none,
    List<TextInputFormatter>? formatters,
    String? helper,
    String? error,
    bool plain = false,
    int lines = 1,
  }) => TextField(
    // Another form is another field, with its own keyboard.
    key: ValueKey((widget.code.kind, _form, label)),
    controller: text,
    keyboardType: keyboard ?? (lines > 1 ? TextInputType.multiline : null),
    textCapitalization: capitals,
    inputFormatters: formatters,
    autocorrect: !plain,
    enableSuggestions: !plain,
    minLines: 1,
    maxLines: lines,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 3,
      errorText: error,
      errorMaxLines: 3,
    ),
    onChanged: (_) => _changed(),
  );
}

/// Says when a scanner will not read the code, and helps if it can.
class _Status extends StatelessWidget {
  const _Status({required this.controller, required this.code});

  final EditorController controller;
  final CodeElement code;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final problem = checkCode(code, controller.label);
    final digits = code.kind == CodeKind.ean13;
    // The field already says what is wrong with the digits.
    if (problem == null || digits && problem == CodeProblem.invalid) {
      return const SizedBox.shrink();
    }
    final larger =
        {
          CodeProblem.tooLong,
          CodeProblem.tooSmall,
          CodeProblem.askew,
        }.contains(problem)
        ? readableBox(code, controller.label)
        : null;
    final empty = problem == CodeProblem.empty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Icon(
              empty ? Icons.info_outline_rounded : Icons.warning_amber_rounded,
              size: 20,
              color: empty ? colors.inkSoft : colors.face,
            ),
            const SizedBox(width: Gap.s),
            Expanded(
              child: Text(
                switch (problem) {
                  CodeProblem.empty => l10n.codeEmpty,
                  CodeProblem.invalid when code.kind == CodeKind.code128 =>
                    l10n.codePlainOnly,
                  CodeProblem.invalid => l10n.codeTooMuch,
                  CodeProblem.tooLong => l10n.editorCodeTooLong,
                  CodeProblem.tooSmall => l10n.codeTooSmall,
                  CodeProblem.askew => l10n.codeAskew,
                  CodeProblem.crowded => l10n.codeCrowded,
                },
                style: context.text.bodySmall!.copyWith(
                  color: empty ? null : colors.face,
                ),
              ),
            ),
            if (larger != null)
              TextButton(
                onPressed: () => controller.update(code.withBox(larger)),
                child: Text(
                  problem == CodeProblem.askew
                      ? l10n.codeStraight
                      : l10n.codeLarger,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
