import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/text_painter.dart';
import '../../../../l10n/l10n.dart';
import 'value_stepper.dart';

/// The space between letters and between lines.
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

  void _change(InkTextStyle style) {
    setState(() => _style = style);
    widget.onChanged(style);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    final letters = _style.letterSpacing;
    final lines = _style.lineHeight;
    return Column(
      children: [
        if (canSpaceLetters(widget.sample))
          ValueStepper(
            name: l10n.textLetters,
            value: NumberFormat.decimalPattern(locale).format(letters),
            onLess: letters > -2
                ? () => _change(_style.copyWith(letterSpacing: letters - 1))
                : null,
            onMore: letters < 20
                ? () => _change(_style.copyWith(letterSpacing: letters + 1))
                : null,
          ),
        ValueStepper(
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
