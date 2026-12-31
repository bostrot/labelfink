import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/model/label_element.dart';
import '../../../design/colors.dart';
import '../../../design/keys.dart';
import '../../../l10n/l10n.dart';
import '../../fonts/font_picker.dart';
import '../editor_controller.dart';
import 'text/spacing_sheet.dart';
import 'text/text_size.dart';
import 'tool_sheet.dart';

/// Font, weight, size, spacing and alignment; shared by text and dates.
class StyleBar extends ConsumerWidget {
  const StyleBar({
    required this.style,
    required this.sample,
    required this.onChanged,
    required this.controller,
    this.leading = const [],
    super.key,
  });

  final InkTextStyle style;
  final String sample;
  final ValueChanged<InkTextStyle> onChanged;
  final EditorController controller;

  /// Keys that come before the font.
  final List<Widget> leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final font = ref.watch(fontCatalogProvider)[style.fontId];
    final renderer = ref.watch(rendererProvider);
    final label = controller.label;
    // Many fonts have one weight only.
    final canBeBold = font?.hasBold ?? true;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
      child: Row(
        spacing: Gap.s,
        children: [
          ...leading,
          ChoiceKey(
            icon: Icons.font_download_outlined,
            label: font?.name ?? l10n.fontsTitle,
            selected: false,
            onTap: () async {
              final id = await showModalBottomSheet<String>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (context) => FontPicker(
                  selected: style.fontId,
                  sample: sample,
                  onPick: (id) => context.pop(id),
                ),
              );
              if (id == null) return;
              final next = style.copyWith(fontId: id);
              if (style.autoFit) return onChanged(next);
              // As high in millimetres as before.
              final (old, now) = await (
                renderer.capital(style),
                renderer.capital(next),
              ).wait;
              if (context.mounted) {
                onChanged(next.fixedAt(style.size * old / now));
              }
            },
          ),
          TextSizeKey(
            style: style,
            same: label.count > 1 && label.series.sameSize,
            onTap: () => showToolSheet(
              context,
              controller,
              title: l10n.textSizeTitle,
              builder: (_) => ListenableBuilder(
                listenable: controller,
                builder: (_, _) => TextSizePicker(
                  label: controller.label,
                  elementId: controller.selectedId ?? '',
                  onChanged: controller.change,
                ),
              ),
            ),
          ),
          _icon(
            Icons.format_bold_rounded,
            l10n.editorBold,
            style.bold && canBeBold,
            canBeBold
                ? () => onChanged(style.copyWith(bold: !style.bold))
                : null,
          ),
          _icon(
            Icons.invert_colors_rounded,
            l10n.editorInvert,
            style.invert,
            () => onChanged(style.copyWith(invert: !style.invert)),
          ),
          _icon(
            Icons.format_line_spacing_rounded,
            l10n.textSpacing,
            false,
            () => showToolSheet(
              context,
              controller,
              title: l10n.textSpacing,
              builder: (_) => SpacingSheet(
                style: style,
                sample: sample,
                onChanged: onChanged,
              ),
            ),
          ),
          for (final (align, icon, name) in [
            (InkAlign.start, Icons.format_align_left_rounded, l10n.editorStart),
            (
              InkAlign.center,
              Icons.format_align_center_rounded,
              l10n.editorCenter,
            ),
            (InkAlign.end, Icons.format_align_right_rounded, l10n.editorEnd),
          ])
            _icon(
              icon,
              name,
              style.align == align,
              () => onChanged(style.copyWith(align: align)),
            ),
        ],
      ),
    );
  }

  Widget _icon(IconData icon, String name, bool on, VoidCallback? onTap) =>
      IconToggle(icon: icon, name: name, selected: on, onTap: onTap);
}
