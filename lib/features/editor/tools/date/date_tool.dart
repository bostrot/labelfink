import 'package:material_ui/material_ui.dart';

import '../../../../core/model/label_element.dart';
import '../../../../core/render/painters/text_painter.dart';
import '../../../../design/colors.dart';
import '../../../../design/keys.dart';
import '../../../../l10n/l10n.dart';
import '../../editor_controller.dart';
import '../editor_tool.dart';
import '../style_bar.dart';
import '../tool_sheet.dart';
import 'date_sheets.dart';

class DateTool extends EditorTool {
  const DateTool();

  @override
  IconData get icon => Icons.event_rounded;

  @override
  String name(AppL10n l10n) => l10n.editorDate;

  @override
  bool handles(LabelElement element) => element is DateElement;

  @override
  Future<void> add(BuildContext context, EditorController controller) async =>
      controller.add(
        DateElement(
          id: controller.newId(),
          box: controller.centeredBox(200, 40),
          style: const InkTextStyle(size: InkTextPainter.largestSize),
        ),
      );

  @override
  Widget panel(
    BuildContext context,
    EditorController controller,
    LabelElement element,
  ) => _DatePanel(controller: controller, element: element as DateElement);
}

class _DatePanel extends StatelessWidget {
  const _DatePanel({required this.controller, required this.element});

  final EditorController controller;
  final DateElement element;

  static const _days = [0, 3, 7, 14];
  static const _months = [1, 3, 6, 12];

  void _setOffset(({int days, int months}) offset) => controller.update(
    element.copyWith(
      offsetDays: offset.days,
      offsetMonths: offset.months,
      fixed: () => null,
    ),
  );

  Future<void> _pickDay(BuildContext context) async {
    final now = DateTime.now();
    final (first, last) = (DateTime(now.year - 50), DateTime(now.year + 50));
    final day = element.resolve(now);
    final picked = await showDatePicker(
      context: context,
      initialDate: day.isBefore(first) || day.isAfter(last) ? now : day,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) {
      controller.update(element.copyWith(fixed: () => picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fixed = element.fixed != null;
    final offset = fixed
        ? null
        : (days: element.offsetDays, months: element.offsetMonths);
    final choices = {
      for (final days in _days)
        (days: days, months: 0): days == 0
            ? l10n.editorToday
            : l10n.dateInDays(days),
      for (final months in _months)
        (days: 0, months: months): l10n.dateInMonths(months),
    };
    final other = offset != null && !choices.containsKey(offset);
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          child: Row(
            spacing: Gap.s,
            children: [
              for (final MapEntry(key: time, value: name) in choices.entries)
                ChoiceKey(
                  label: name,
                  selected: offset == time,
                  onTap: () => _setOffset(time),
                ),
              ChoiceKey(
                label: !other
                    ? l10n.dateOther
                    : offset.months != 0
                    ? l10n.dateInMonths(offset.months)
                    : l10n.dateInDays(offset.days),
                selected: other,
                onTap: () => showToolSheet(
                  context,
                  controller,
                  title: l10n.dateOtherTitle,
                  builder: (_) => OtherTimeSheet(
                    element: element,
                    onChanged: controller.update,
                  ),
                ),
              ),
              ChoiceKey(
                icon: Icons.calendar_month_rounded,
                label: l10n.dateFixed,
                selected: fixed,
                onTap: () => _pickDay(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.m),
        StyleBar(
          style: element.style,
          sample: DateFormatSheet.example(context, element),
          controller: controller,
          onChanged: (style) =>
              controller.update(element.copyWith(style: style)),
          leading: [
            ChoiceKey(
              icon: Icons.short_text_rounded,
              label: element.prefix.isEmpty ? l10n.dateWords : element.prefix,
              selected: false,
              onTap: () => showToolSheet(
                context,
                controller,
                title: l10n.dateWords,
                builder: (_) => DateWordsSheet(
                  element: element,
                  onChanged: controller.update,
                ),
              ),
            ),
            ChoiceKey(
              icon: Icons.event_note_rounded,
              label: DateFormatSheet.example(context, element),
              selected: false,
              onTap: () => showToolSheet(
                context,
                controller,
                title: l10n.dateFormat,
                builder: (_) => DateFormatSheet(
                  element: element,
                  onChanged: controller.update,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
