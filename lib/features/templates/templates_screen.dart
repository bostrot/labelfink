import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/model/label_document.dart';
import '../../core/model/label_media.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../editor/geometry.dart';
import '../editor/media_picker.dart';
import '../home/new_label.dart';
import 'label_template.dart';
import 'starter_templates.dart';
import 'template_search.dart';

typedef _Entry = ({LabelTemplate template, LabelDocument label});

/// All templates for the roll in the printer. A tap opens a copy in the
/// editor.
class TemplatesScreen extends ConsumerStatefulWidget {
  const TemplatesScreen({super.key});

  @override
  ConsumerState<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends ConsumerState<TemplatesScreen> {
  final _field = TextEditingController();
  TemplateGroup? _group;

  // Kept, so that typing does not draw every label again.
  AppL10n? _l10n;
  LabelMedia? _media;
  late TemplateSearch _search;
  List<_Entry> _entries = const [];

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _prepare(AppL10n l10n, LabelMedia media) {
    if (_l10n != l10n) {
      _search = TemplateSearch(
        l10n,
        lookupAppL10n(appLocales.first),
        ref.read(motifCatalogProvider),
      );
    }
    if (_l10n != l10n || _media != media) {
      final short = printableArea(media).width < 300;
      _entries = [
        for (final template in labelTemplates(l10n))
          if (!short || !template.long)
            (template: template, label: template.draw(media)),
      ];
    }
    _l10n = l10n;
    _media = media;
  }

  // Without the name of the template: the words the user types become it.
  void _open(LabelDocument label) => context.push(
    Routes.editor,
    extra: label.copyWith(id: newLabelId(), name: ''),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final media = ref.watch(currentMediaProvider);
    _prepare(l10n, media);
    final query = _field.text.trim();
    final found = [
      for (final entry in _entries)
        if ((_group == null || entry.template.group == _group) &&
            _search.matches(entry.template, query))
          entry,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.templatesTitle)),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
              child: TextField(
                controller: _field,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l10n.templatesSearch,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: l10n.templatesClear,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(_field.clear),
                        ),
                ),
                onChanged: (_) => setState(() {}),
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
                    label: l10n.templatesAll,
                    selected: _group == null,
                    onTap: () => setState(() => _group = null),
                  ),
                  for (final group in TemplateGroup.values)
                    ChoiceKey(
                      label: group.name(l10n),
                      selected: _group == group,
                      onTap: () => setState(() => _group = group),
                    ),
                ],
              ),
            ),
            Expanded(
              child: found.isEmpty
                  ? Notice(
                      icon: Icons.search_off_rounded,
                      title: l10n.templatesNoneTitle,
                      text: l10n.templatesNoneText,
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) => _list(
                        found,
                        media,
                        math.max(1, constraints.maxWidth ~/ 180),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(List<_Entry> found, LabelMedia media, int columns) {
    final l10n = context.l10n;
    final rows = <Widget Function()>[
      () => Padding(
        padding: const EdgeInsets.fromLTRB(Gap.screen, Gap.l, Gap.screen, 0),
        child: Text(mediaName(l10n, media), style: context.text.bodySmall),
      ),
    ];
    for (final group in TemplateGroup.values) {
      final entries = [
        for (final entry in found)
          if (entry.template.group == group) entry,
      ];
      if (entries.isEmpty) continue;
      rows.add(() => SectionTitle(group.name(l10n)));
      for (var from = 0; from < entries.length; from += columns) {
        rows.add(
          () => _row(entries.skip(from).take(columns).toList(), columns),
        );
      }
    }
    return ListView.builder(
      // A new list starts at its top.
      key: ValueKey((_group, _field.text.trim())),
      padding: EdgeInsets.only(bottom: context.bottomRoom),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index](),
    );
  }

  Widget _row(List<_Entry> entries, int columns) => Padding(
    padding: const EdgeInsets.fromLTRB(Gap.screen, 0, Gap.screen, Gap.l),
    child: Row(
      spacing: Gap.l,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < columns; i++)
          Expanded(
            child: i < entries.length
                ? _Tile(
                    key: ValueKey(entries[i].label.id),
                    entry: entries[i],
                    onTap: () => _open(entries[i].label),
                  )
                : const SizedBox.shrink(),
          ),
      ],
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.entry, required this.onTap, super.key});

  final _Entry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: entry.template.name,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Gap.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LabelView(label: entry.label),
          const SizedBox(height: Gap.s),
          Text(entry.template.name, style: context.text.titleSmall),
        ],
      ),
    ),
  );
}
