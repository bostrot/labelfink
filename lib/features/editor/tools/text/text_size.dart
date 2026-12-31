import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../../../app/providers.dart';
import '../../../../core/model/label_document.dart';
import '../../../../core/model/label_element.dart';
import '../../../../core/model/label_media.dart';
import '../../../../core/render/label_pages.dart';
import '../../../../design/colors.dart';
import '../../../../design/keys.dart';
import '../../../../l10n/l10n.dart';
import 'value_stepper.dart';

/// Letters are measured by their capitals, in millimetres on paper: every font
/// draws them differently at the same font size.
double letterMm(double size, double capital) =>
    size * capital / LabelMedia.dotsPerMm;

double sizeForMm(double mm, double capital) =>
    mm * LabelMedia.dotsPerMm / capital;

/// "4 mm" in the language of the app.
String letterHeight(BuildContext context, double mm) => context.l10n.textMm(
  NumberFormat('0.#', Localizations.localeOf(context).languageCode).format(mm),
);

/// How large the words of [elementId] are: as large as fits, a fixed height,
/// and with several labels the same on all of them.
class TextSizePicker extends ConsumerStatefulWidget {
  const TextSizePicker({
    required this.label,
    required this.elementId,
    required this.onChanged,
    super.key,
  });

  final LabelDocument label;
  final String elementId;
  final ValueChanged<LabelDocument> onChanged;

  @override
  ConsumerState<TextSizePicker> createState() => _TextSizePickerState();
}

class _TextSizePickerState extends ConsumerState<TextSizePicker> {
  static const double _least = 1;
  static const double _most = 12;

  /// Height of the capitals for font size 1; null until it is measured.
  double? _capital;
  String? _font;

  LabelDocument get _label => widget.label;

  InkTextStyle? get _style => _label.elements
      .where((element) => element.id == widget.elementId)
      .map(styleOf)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  @override
  void didUpdateWidget(TextSizePicker old) {
    super.didUpdateWidget(old);
    unawaited(_measure());
  }

  Future<void> _measure() async {
    final style = _style;
    if (style == null || style.fontId == _font) return;
    _font = style.fontId;
    final capital = await ref.read(rendererProvider).capital(style);
    if (mounted && _font == style.fontId) setState(() => _capital = capital);
  }

  void _change(InkTextStyle style, {required bool sameSize}) =>
      widget.onChanged(
        _label.copyWith(
          elements: [
            for (final element in _label.elements)
              element.id == widget.elementId
                  ? withStyle(element, style)
                  : element,
          ],
          series: _label.series.copyWith(sameSize: sameSize),
        ),
      );

  /// Begins with the size the words have now, on several labels with the one
  /// that fits all of them.
  Future<void> _fix() async {
    final style = _style;
    final capital = _capital;
    if (style == null || capital == null || !style.autoFit) return;
    final label = _label;
    final page = (await settle(
      ref.read(rendererProvider),
      label.copyWith(series: label.series.copyWith(sameSize: true)),
    )).first;
    final index = label.elements.indexWhere(
      (element) => element.id == widget.elementId,
    );
    final now = page.label.elements[index];
    final size = styleOf(now)!.autoFit
        ? (await ref
                  .read(rendererProvider)
                  .fit(now, onCable: label.cable != null))!
              .size
        : styleOf(now)!.size;
    if (!mounted || !identical(label, _label)) return;
    final mm = (letterMm(size, capital) * 2).floor() / 2;
    _change(
      style.fixedAt(sizeForMm(mm.clamp(_least, _most), capital)),
      sameSize: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = _style;
    if (style == null) return const SizedBox.shrink();
    final several = _label.count > 1;
    final same = several && style.autoFit && _label.series.sameSize;
    final capital = _capital;
    final mm = capital == null ? null : letterMm(style.size, capital);
    void set(double mm) =>
        _change(style.fixedAt(sizeForMm(mm, capital!)), sameSize: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: Gap.s,
          runSpacing: Gap.s,
          children: [
            ChoiceKey(
              label: l10n.textAuto,
              selected: style.autoFit && !same,
              onTap: () => _change(style.fitted(), sameSize: false),
            ),
            if (several)
              ChoiceKey(
                label: l10n.textSame,
                selected: same,
                onTap: () => _change(style.fitted(), sameSize: true),
              ),
            ChoiceKey(
              label: l10n.textFixed,
              selected: !style.autoFit,
              onTap: _fix,
            ),
          ],
        ),
        if (!style.autoFit && mm != null)
          ValueStepper(
            name: l10n.textSize,
            value: letterHeight(context, mm),
            // To the next half millimetre, also from a size in between.
            onLess: mm > _least + 0.05
                ? () => set(((mm - 0.05) * 2).ceil() / 2 - 0.5)
                : null,
            onMore: mm < _most - 0.05
                ? () => set(((mm + 0.05) * 2).floor() / 2 + 0.5)
                : null,
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: Gap.s),
            child: Text(
              same ? l10n.textSameHint : l10n.textFill,
              style: context.text.bodyMedium,
            ),
          ),
      ],
    );
  }
}

/// Opens the sizes; says which one it is.
class TextSizeKey extends ConsumerStatefulWidget {
  const TextSizeKey({
    required this.style,
    required this.same,
    required this.onTap,
    super.key,
  });

  final InkTextStyle style;

  /// The same on several labels.
  final bool same;
  final VoidCallback onTap;

  @override
  ConsumerState<TextSizeKey> createState() => _TextSizeKeyState();
}

class _TextSizeKeyState extends ConsumerState<TextSizeKey> {
  double? _capital;
  String? _font;

  Future<void> _measure() async {
    final style = widget.style;
    if (style.autoFit || style.fontId == _font) return;
    _font = style.fontId;
    final capital = await ref.read(rendererProvider).capital(style);
    if (mounted && _font == style.fontId) setState(() => _capital = capital);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  @override
  void didUpdateWidget(TextSizeKey old) {
    super.didUpdateWidget(old);
    unawaited(_measure());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = widget.style.autoFit
        ? (widget.same ? l10n.textSameShort : l10n.textAuto)
        : _capital == null
        ? l10n.textFixed
        : letterHeight(context, letterMm(widget.style.size, _capital!));
    return Semantics(
      label: l10n.textSizeTitle,
      child: ChoiceKey(
        icon: Icons.format_size_rounded,
        label: value,
        selected: false,
        onTap: widget.onTap,
      ),
    );
  }
}

/// Says that words do not fit, with one tap to make them.
class TooLargeNote extends StatelessWidget {
  const TooLargeNote({required this.canFit, required this.onFit, super.key});

  /// Whether smaller letters help.
  final bool canFit;
  final VoidCallback onFit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final color = context.colors.face;
    return Semantics(
      liveRegion: true,
      child: Row(
        spacing: Gap.s,
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: color),
          Expanded(
            child: Text(
              canFit ? l10n.textTooLarge : l10n.textTooLong,
              style: context.text.bodySmall!.copyWith(color: color),
            ),
          ),
          if (canFit)
            TextButton(onPressed: onFit, child: Text(l10n.textMakeFit)),
        ],
      ),
    );
  }
}
