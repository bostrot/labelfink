import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/text_painter.dart';
import '../../../../design/colors.dart';
import '../../../../l10n/l10n.dart';

/// Size of the letters and the space between them and between lines.
class SpacingSheet extends StatefulWidget {
  const SpacingSheet({
    required this.style,
    required this.sample,
    required this.onChanged,
    super.key,
  });

  final InkTextStyle style;
  final String sample;
  final ValueChanged<InkTextStyle> onChanged;

  @override
  State<SpacingSheet> createState() => _SpacingSheetState();
}

class _SpacingSheetState extends State<SpacingSheet> {
  late InkTextStyle _style = widget.style;

  /// Capitals are about 0.7 of the font size, and a millimetre has 8 dots.
  static const _sizePerMm = 8 / 0.7;

  double get _halfMm => (_style.size / _sizePerMm * 2).roundToDouble();

  void _change(InkTextStyle style) {
    setState(() => _style = style);
    widget.onChanged(style);
  }

  void _setSize(double halfMm) =>
      _change(_style.copyWith(size: (halfMm / 2 * _sizePerMm).roundToDouble()));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    final letters = _style.letterSpacing;
    final lines = _style.lineHeight;
    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.textFill, style: context.text.titleMedium),
          value: _style.autoFit,
          onChanged: (on) {
            // The size limits the filling; without it the box alone does.
            final size = on
                ? InkTextPainter.largestSize
                : _style.size > 100
                ? (4 * _sizePerMm).roundToDouble()
                : _style.size;
            _change(_style.copyWith(autoFit: on, size: size));
          },
        ),
        if (!_style.autoFit)
          _Stepper(
            name: l10n.textSize,
            value: l10n.textMm(
              NumberFormat.decimalPattern(locale).format(_halfMm / 2),
            ),
            onLess: _halfMm > 3 ? () => _setSize(_halfMm - 1) : null,
            onMore: _halfMm < 24 ? () => _setSize(_halfMm + 1) : null,
          ),
        if (canSpaceLetters(widget.sample))
          _Stepper(
            name: l10n.textLetters,
            value: NumberFormat.decimalPattern(locale).format(letters),
            onLess: letters > -2
                ? () => _change(_style.copyWith(letterSpacing: letters - 1))
                : null,
            onMore: letters < 20
                ? () => _change(_style.copyWith(letterSpacing: letters + 1))
                : null,
          ),
        _Stepper(
          name: l10n.textLines,
          value: NumberFormat.percentPattern(locale).format(lines),
          onLess: lines > 0.8
              ? () => _change(_style.copyWith(lineHeight: _tenth(lines, -1)))
              : null,
          onMore: lines < 2
              ? () => _change(_style.copyWith(lineHeight: _tenth(lines, 1)))
              : null,
        ),
      ],
    );
  }

  /// A tenth more or less, without the crumbs of adding fractions.
  static double _tenth(double value, int by) =>
      ((value * 100).round() + by * 10) / 100;
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.name,
    required this.value,
    required this.onLess,
    required this.onMore,
  });

  final String name;
  final String value;
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final key = IconButton.styleFrom(
      side: BorderSide(color: context.colors.line, width: 1.5),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.xs),
      child: Row(
        spacing: Gap.s,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: context.text.titleMedium),
                Semantics(
                  liveRegion: true,
                  child: Text(value, style: context.text.bodyMedium),
                ),
              ],
            ),
          ),
          IconButton(
            style: key,
            tooltip: context.l10n.textLess(name),
            onPressed: onLess,
            icon: const Icon(Icons.remove_rounded),
          ),
          IconButton(
            style: key,
            tooltip: context.l10n.textMore(name),
            onPressed: onMore,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
  }
}
