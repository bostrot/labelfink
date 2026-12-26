import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/catalog/font_catalog.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_element.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import 'recent_fonts.dart';

/// Every font as a small printed label with the user's own words.
class FontPicker extends ConsumerStatefulWidget {
  const FontPicker({
    required this.selected,
    required this.sample,
    required this.onPick,
    super.key,
  });

  final String selected;
  final String sample;
  final ValueChanged<String> onPick;

  @override
  ConsumerState<FontPicker> createState() => _FontPickerState();
}

class _FontPickerState extends ConsumerState<FontPicker> {
  FontGroup? _group;

  /// As it was on opening: nothing moves while the picker closes.
  List<String>? _recent;

  /// One label per font, so that switching groups draws nothing twice.
  final Map<String, LabelDocument> _labels = {};
  String _sample = '';

  void _pick(String id) {
    unawaited(ref.read(recentFontsProvider.notifier).add(id));
    widget.onPick(id);
  }

  LabelDocument _label(LabelFont font) =>
      _labels[font.id] ??= LabelDocument.text(
        font.id,
        _sample,
        style: InkTextStyle(fontId: font.id, size: 72),
      );

  /// Fonts under headings. Those that would need another font for some letters
  /// of the text come last.
  List<_Part> _parts(AppL10n l10n, FontCatalog catalog) {
    final group = _group;
    final shown = group == null ? catalog.all : catalog.inGroup(group);
    final able = <LabelFont>[];
    final partly = <LabelFont>[];
    for (final font in shown) {
      (font.canWrite(_sample) ? able : partly).add(font);
    }
    final recent = {
      if (catalog[widget.selected] case final font? when !font.fallback) font,
      for (final id in _recent ?? const <String>[])
        if (catalog[id] case final font? when !font.fallback) font,
    };
    return [
      if (group == null) ...[
        _Part('recent', l10n.fontsRecent, recent.toList()),
        for (final other in FontGroup.values)
          _Part(other.name, _name(l10n, other), [
            for (final font in able)
              if (font.group == other) font,
          ]),
      ] else
        _Part(group.name, null, able),
      _Part('partly', l10n.fontsPartly, partly, hint: l10n.fontsPartlyHint),
    ].where((part) => part.fonts.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final catalog = ref.watch(fontCatalogProvider);
    final group = _group;
    _recent ??= ref.watch(recentFontsProvider).value;
    final sample = widget.sample.trim().isEmpty
        ? l10n.fontsSample
        : widget.sample.trim();
    if (sample != _sample) {
      _sample = sample;
      _labels.clear();
    }
    final parts = _parts(l10n, catalog);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          child: Semantics(
            header: true,
            child: Text(l10n.fontsTitle, style: context.text.headlineMedium),
          ),
        ),
        const SizedBox(height: Gap.m),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          child: Row(
            spacing: Gap.s,
            children: [
              ChoiceKey(
                label: l10n.fontsAll,
                selected: group == null,
                onTap: () => setState(() => _group = null),
              ),
              for (final other in FontGroup.values)
                if (catalog.inGroup(other).isNotEmpty)
                  ChoiceKey(
                    label: _name(l10n, other),
                    selected: other == group,
                    onTap: () => setState(() => _group = other),
                  ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, space) {
              // Fewer next to each other when the letters are large.
              final wide = MediaQuery.textScalerOf(context).scale(_tileWidth);
              final columns = math.max(1, space.maxWidth ~/ wide);
              return CustomScrollView(
                key: ValueKey(group),
                slivers: [
                  for (final part in parts) ...[
                    SliverToBoxAdapter(child: _heading(context, part)),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Gap.screen,
                      ),
                      sliver: SliverList.separated(
                        itemCount: (part.fonts.length / columns).ceil(),
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: Gap.m),
                        itemBuilder: (context, row) =>
                            _row(part, row * columns, columns),
                      ),
                    ),
                  ],
                  SliverToBoxAdapter(
                    child: SizedBox(height: context.bottomRoom),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  /// Two next to each other on a small phone.
  static const double _tileWidth = 160;

  Widget _heading(BuildContext context, _Part part) {
    final title = part.title;
    if (title == null) return const SizedBox(height: Gap.l);
    final hint = part.hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title),
        if (hint != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: Gap.screen,
              end: Gap.screen,
              bottom: Gap.m,
            ),
            child: Text(hint, style: context.text.bodySmall),
          ),
      ],
    );
  }

  Widget _row(_Part part, int first, int columns) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Gap.m,
    children: [
      for (var i = first; i < first + columns; i++)
        Expanded(
          child: i < part.fonts.length
              ? _FontTile(
                  key: ValueKey('${part.id}-${part.fonts[i].id}'),
                  name: part.fonts[i].name,
                  label: _label(part.fonts[i]),
                  selected: part.fonts[i].id == widget.selected,
                  onTap: () => _pick(part.fonts[i].id),
                )
              : const SizedBox(),
        ),
    ],
  );

  static String _name(AppL10n l10n, FontGroup group) => switch (group) {
    FontGroup.clean => l10n.fontsClean,
    FontGroup.condensed => l10n.fontsCondensed,
    FontGroup.serif => l10n.fontsSerif,
    FontGroup.rounded => l10n.fontsRounded,
    FontGroup.handwriting => l10n.fontsHandwriting,
    FontGroup.mono => l10n.fontsMono,
    FontGroup.display => l10n.fontsDisplay,
  };
}

/// Fonts under one heading.
class _Part {
  const _Part(this.id, this.title, this.fonts, {this.hint});

  final String id;
  final String? title;
  final List<LabelFont> fonts;
  final String? hint;
}

class _FontTile extends StatelessWidget {
  const _FontTile({
    required this.name,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String name;
  final LabelDocument label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: name,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Corner.key),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LabelView(label: label),
          const SizedBox(height: Gap.xs),
          Row(
            children: [
              Expanded(child: Text(name, style: context.text.titleSmall)),
              if (selected)
                Icon(Icons.check_rounded, color: context.colors.teal),
            ],
          ),
        ],
      ),
    ),
  );
}
