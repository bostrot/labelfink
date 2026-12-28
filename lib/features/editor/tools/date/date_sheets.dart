import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/text_painter.dart';
import '../../../../design/colors.dart';
import '../../../../design/keys.dart';
import '../../../../l10n/l10n.dart';

/// Any number of days or months after printing.
class OtherTimeSheet extends StatefulWidget {
  const OtherTimeSheet({
    required this.element,
    required this.onChanged,
    super.key,
  });

  final DateElement element;
  final ValueChanged<DateElement> onChanged;

  @override
  State<OtherTimeSheet> createState() => _OtherTimeSheetState();
}

class _OtherTimeSheetState extends State<OtherTimeSheet> {
  late final _field = TextEditingController(
    text: '${_months ? _element.offsetMonths : _element.offsetDays}',
  );
  late DateElement _element = widget.element;
  late bool _months = widget.element.offsetMonths != 0;

  @override
  void initState() {
    super.initState();
    _field.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _field.text.length,
    );
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _change() {
    final number = int.tryParse(_field.text);
    if (number == null) return;
    setState(
      () => _element = _element.copyWith(
        offsetDays: _months ? 0 : number,
        offsetMonths: _months ? number : 0,
        fixed: () => null,
      ),
    );
    widget.onChanged(_element);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.m,
      children: [
        TextField(
          controller: _field,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          decoration: InputDecoration(labelText: l10n.dateNumber),
          onChanged: (_) => _change(),
        ),
        Wrap(
          spacing: Gap.s,
          runSpacing: Gap.s,
          children: [
            for (final (months, name) in [
              (false, l10n.dateDays),
              (true, l10n.dateMonths),
            ])
              ChoiceKey(
                label: name,
                selected: _months == months,
                onTap: () {
                  _months = months;
                  _change();
                  setState(() {});
                },
              ),
          ],
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            MaterialLocalizations.of(context)
                .formatFullDate(_element.resolve(DateTime.now())),
            style: context.text.bodyMedium,
          ),
        ),
        KeyButton(
          label: l10n.dateDone,
          expand: true,
          onPressed: () => context.pop(),
        ),
      ],
    );
  }
}

/// Words such as "Best before", or the user's own.
class DateWordsSheet extends StatefulWidget {
  const DateWordsSheet({
    required this.element,
    required this.onChanged,
    super.key,
  });

  final DateElement element;
  final ValueChanged<DateElement> onChanged;

  @override
  State<DateWordsSheet> createState() => _DateWordsSheetState();
}

class _DateWordsSheetState extends State<DateWordsSheet> {
  late final _field = TextEditingController(text: widget.element.prefix);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _change() {
    setState(() {});
    widget.onChanged(widget.element.copyWith(prefix: _field.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.m,
      children: [
        Wrap(
          spacing: Gap.s,
          runSpacing: Gap.s,
          children: [
            for (final (words, name) in [
              ('', l10n.dateNoWords),
              for (final words in [
                l10n.dateBestBefore,
                l10n.dateUseBy,
                l10n.dateOpened,
                l10n.dateMade,
                l10n.dateFrozen,
              ])
                (words, words),
            ])
              ChoiceKey(
                label: name,
                selected: _field.text.trim() == words,
                onTap: () {
                  // With a cursor, so that typing can go on.
                  _field.value = TextEditingValue(
                    text: words,
                    selection: TextSelection.collapsed(offset: words.length),
                  );
                  _change();
                },
              ),
          ],
        ),
        TextField(
          controller: _field,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: l10n.dateWords),
          onChanged: (_) => _change(),
        ),
        KeyButton(
          label: l10n.dateDone,
          expand: true,
          onPressed: () => context.pop(),
        ),
      ],
    );
  }
}

/// The date itself, written in different ways.
class DateFormatSheet extends StatelessWidget {
  const DateFormatSheet({
    required this.element,
    required this.onChanged,
    super.key,
  });

  final DateElement element;
  final ValueChanged<DateElement> onChanged;

  /// `intl` skeletons: the order of day and month follows the language.
  static const patterns = ['yMd', 'Md', 'yMMMd', 'yMMMMd', 'MMMEd', 'yM'];

  static String example(
    BuildContext context,
    DateElement element, [
    String? pattern,
  ]) => InkDatePainter.format(
    element.copyWith(pattern: pattern, prefix: ''),
    DateTime.now(),
    Localizations.localeOf(context).languageCode,
  );

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Gap.s,
    runSpacing: Gap.s,
    children: [
      for (final pattern in patterns)
        ChoiceKey(
          label: example(context, element, pattern),
          selected: element.pattern == pattern,
          onTap: () {
            onChanged(element.copyWith(pattern: pattern));
            context.pop();
          },
        ),
    ],
  );
}
