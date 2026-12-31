import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/routes.dart';
import '../../core/catalog/motif_shelf.dart';
import '../../core/model/label_document.dart';
import '../../core/storage/exact_label_store.dart';
import '../../core/storage/label_file.dart';
import '../../core/storage/settings_store.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/label_view.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';
import '../cables/open_label.dart';
import '../editor/media_picker.dart';
import '../home/new_label.dart';
import 'file_arrived.dart';
import 'label_files.dart';
import 'label_list.dart';
import 'label_picture.dart';
import 'label_thumb.dart';
import 'rename_dialog.dart';

enum _Action { print, rename, favorite, copy, sharePicture, shareFile, delete }

class SavedScreen extends ConsumerStatefulWidget {
  const SavedScreen({super.key});

  @override
  ConsumerState<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends ConsumerState<SavedScreen> {
  final _search = TextEditingController();
  bool _favoritesOnly = false;

  /// Reading or writing a file.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeArrived());
  }

  void _takeArrived() {
    if (!mounted || !ref.read(fileArrivedProvider)) return;
    ref.read(fileArrivedProvider.notifier).taken();
    unawaited(_tryLong(_openArrived));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _say(String text, {String? action, VoidCallback? onAction}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          persist: false,
          action: action == null
              ? null
              : SnackBarAction(label: action, onPressed: onAction!),
        ),
      );
  }

  Future<void> _try(Future<void> Function() work) async {
    final l10n = context.l10n;
    try {
      await work();
    } on Object catch (error) {
      debugPrint('Saved labels: $error');
      _say(l10n.savedFailed);
    }
  }

  Future<void> _tryLong(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    await _try(work);
    if (mounted) setState(() => _busy = false);
  }

  void _open(LabelDocument label) => unawaited(openLabel(context, label));

  void _act(_Action action, LabelDocument label) {
    switch (action) {
      case _Action.print:
        unawaited(context.push(Routes.print, extra: label));
      case _Action.rename:
        unawaited(_try(() => _rename(label)));
      case _Action.favorite:
        unawaited(
          _try(
            () => ref.read(labelStoreProvider).putBack([
              label.copyWith(pinned: !label.pinned),
            ]),
          ),
        );
      case _Action.copy:
        unawaited(_try(() => _copy(label)));
      case _Action.sharePicture:
        unawaited(_tryLong(() => _sharePicture(label)));
      case _Action.shareFile:
        unawaited(_tryLong(() => _shareFile(label)));
      case _Action.delete:
        unawaited(_try(() => _delete(label)));
    }
  }

  Future<void> _rename(LabelDocument label) async {
    final store = ref.read(labelStoreProvider);
    final name = await askForName(context, label.name);
    if (name != null && name != label.name) {
      await store.save(label.copyWith(name: name));
    }
  }

  Future<void> _copy(LabelDocument label) async {
    final l10n = context.l10n;
    final copy = await ref
        .read(labelStoreProvider)
        .save(label.copyWith(id: newLabelId(), pinned: false));
    _say(l10n.savedCopied, action: l10n.savedOpen, onAction: () => _open(copy));
  }

  Future<void> _delete(LabelDocument label) async {
    final l10n = context.l10n;
    final store = ref.read(labelStoreProvider);
    await store.delete(label.id);
    _say(
      l10n.savedDeleted,
      action: l10n.savedUndo,
      onAction: () => unawaited(_try(() => store.putBack([label]))),
    );
  }

  Future<void> _sharePicture(LabelDocument label) async {
    final png = await labelPicture(ref.read(rendererProvider), label);
    await LabelFiles.instance.share(
      '${fileNameFor(label.title)}.png',
      'image/png',
      Stream.value(png),
    );
  }

  Future<void> _shareFile(LabelDocument label) => LabelFiles.instance.share(
    '${fileNameFor(label.title)}.${LabelFile.extension}',
    'application/octet-stream',
    LabelFile.write(ref.read(labelStoreProvider), [label], forOthers: true),
  );

  /// Everything, to a place on this phone or to another app.
  Future<void> _saveAll() async {
    final l10n = context.l10n;
    final saved = await LabelFiles.instance.save(
      _backupFile,
      'application/octet-stream',
      _backup(),
    );
    if (saved) _say(l10n.savedFileSaved);
  }

  Future<void> _shareAll() => LabelFiles.instance.share(
    _backupFile,
    'application/octet-stream',
    _backup(),
  );

  static String get _backupFile =>
      '${backupName(DateTime.now())}.${LabelFile.extension}';

  Stream<List<int>> _backup() => LabelFile.write(
    ref.read(labelStoreProvider),
    ref.read(labelsProvider),
    motifs: ref.read(motifShelfProvider),
  );

  Future<void> _openFile() async {
    final file = await LabelFiles.instance.pick();
    if (file != null) await _add(file);
  }

  /// Files that other apps opened with this one.
  Future<void> _openArrived() async {
    final l10n = context.l10n;
    while (mounted) {
      final Stream<List<int>>? file;
      try {
        file = await LabelFiles.instance.takeOpened();
      } on PlatformException catch (error) {
        if (error.code != 'unreadable') rethrow;
        _say(l10n.savedFileUnreadable);
        continue;
      }
      if (file == null) return;
      await _add(file);
    }
  }

  Future<void> _add(Stream<List<int>> file) async {
    if (!mounted) return;
    final l10n = context.l10n;
    final store = ref.read(labelStoreProvider);
    final shelf = ref.read(motifShelfProvider.notifier);
    final LabelFileResult result;
    try {
      result = await LabelFile.read(store, file, newId: newLabelId);
    } on FormatException {
      _say(l10n.savedFileWrong);
      return;
    }
    if (result.motifs case final motifs?) await shelf.merge(motifs);
    final added = result.added;
    _say(
      [
        if (added.isNotEmpty)
          l10n.savedFileAdded(added.length)
        else if (result.damaged == 0)
          l10n.savedFileKnown,
        if (result.damaged > 0) l10n.savedFileDamaged(result.damaged),
      ].join('\n'),
      action: added.length == 1 ? l10n.savedOpen : null,
      onAction: () => _open(added.single),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final all = ref.watch(labelsProvider);
    ref.listen(fileArrivedProvider, (_, _) => _takeArrived());
    return Scaffold(
      appBar: AppBar(
        titleSpacing: Gap.screen,
        title: Text(l10n.savedTitle),
        actions: [
          PopupMenuButton<Future<void> Function()>(
            tooltip: l10n.savedMore,
            enabled: !_busy,
            onSelected: (work) => unawaited(_tryLong(work)),
            itemBuilder: (context) => [
              PopupMenuItem(value: _openFile, child: Text(l10n.savedFileOpen)),
              PopupMenuItem(
                value: _saveAll,
                enabled: all.isNotEmpty,
                child: Text(l10n.savedFileAll),
              ),
              PopupMenuItem(
                value: _shareAll,
                enabled: all.isNotEmpty,
                child: Text(l10n.savedFileShare),
              ),
            ],
          ),
          const SizedBox(width: Gap.s),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(Gap.xs),
          child: _busy
              ? LinearProgressIndicator(
                  minHeight: Gap.xs,
                  backgroundColor: context.colors.line,
                )
              : const SizedBox(height: Gap.xs),
        ),
      ),
      body: all.isEmpty
          ? Notice(
              picture: const LabelView(label: LabelDocument(id: 'empty')),
              title: l10n.savedEmptyTitle,
              text: l10n.savedEmptyText,
              action: l10n.homeNewLabel,
              onAction: () => _open(
                LabelDocument(id: newLabelId(), media: currentMedia(ref)),
              ),
            )
          : _list(all),
    );
  }

  Widget _list(List<LabelDocument> all) {
    final l10n = context.l10n;
    final sort = ref.watch(settingsProvider.select((s) => s.labelSort));
    final labels = findLabels(
      all,
      query: _search.text,
      sort: sort,
      favoritesOnly: _favoritesOnly,
    );
    final noFavorites = _favoritesOnly && !all.any((label) => label.pinned);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: l10n.savedSearch,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .clearButtonTooltip,
                      onPressed: () => setState(_search.clear),
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              Gap.screen,
              Gap.m,
              Gap.screen,
              Gap.xs,
            ),
            child: Row(
              spacing: Gap.s,
              children: [
                ChoiceKey(
                  icon: Icons.star_rounded,
                  label: l10n.savedFavorites,
                  selected: _favoritesOnly,
                  onTap: () => setState(() => _favoritesOnly = !_favoritesOnly),
                ),
                _SortKey(
                  sort: sort,
                  onChanged: (sort) => ref
                      .read(settingsProvider.notifier)
                      .change((s) => s.copyWith(labelSort: sort)),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: labels.isEmpty
              ? Notice(
                  icon: noFavorites
                      ? Icons.star_outline_rounded
                      : Icons.search_off_rounded,
                  title: noFavorites
                      ? l10n.savedNoFavoritesTitle
                      : l10n.savedNoneTitle,
                  text: noFavorites
                      ? l10n.savedNoFavoritesText
                      : l10n.savedNoneText,
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(Gap.screen),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: labels.length,
                  separatorBuilder: (_, _) => const SizedBox(height: Gap.xl),
                  itemBuilder: (context, index) => _Row(
                    key: ValueKey(labels[index].id),
                    label: labels[index],
                    onOpen: () => _open(labels[index]),
                    onAction: (action) => _act(action, labels[index]),
                  ),
                ),
        ),
      ],
    );
  }
}

class _SortKey extends StatelessWidget {
  const _SortKey({required this.sort, required this.onChanged});

  final LabelSort sort;
  final ValueChanged<LabelSort> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String name(LabelSort sort) => switch (sort) {
      LabelSort.changed => l10n.savedSortChanged,
      LabelSort.name => l10n.savedSortName,
      LabelSort.printed => l10n.savedSortPrinted,
    };
    return MenuAnchor(
      menuChildren: [
        for (final choice in LabelSort.values)
          Semantics(
            selected: choice == sort,
            child: MenuItemButton(
              onPressed: () => onChanged(choice),
              trailingIcon: choice == sort
                  ? Icon(Icons.check_rounded, color: context.colors.teal)
                  : null,
              child: Text(name(choice)),
            ),
          ),
      ],
      builder: (context, menu, _) => Semantics(
        label: l10n.savedSort,
        child: ChoiceKey(
          icon: Icons.swap_vert_rounded,
          label: name(sort),
          selected: false,
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.onOpen,
    required this.onAction,
    super.key,
  });

  final LabelDocument label;
  final VoidCallback onOpen;
  final ValueChanged<_Action> onAction;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final size = mediaName(l10n, label.media);
    final title = label.title;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(Gap.s),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: ExcludeSemantics(child: LabelThumb(label: label)),
                ),
                const SizedBox(width: Gap.l),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.isEmpty ? size : title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleMedium,
                      ),
                      if (title.isNotEmpty)
                        Text(size, style: context.text.bodySmall),
                      if (label.series.others.isNotEmpty)
                        Text(
                          l10n.severalCount(label.count),
                          style: context.text.bodySmall,
                        ),
                      if (label.pinned)
                        Icon(
                          Icons.star_rounded,
                          size: 18,
                          color: context.colors.teal,
                          semanticLabel: l10n.savedFavorite,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        PopupMenuButton<_Action>(
          tooltip: l10n.savedMore,
          onSelected: onAction,
          itemBuilder: (context) => [
            for (final (action, icon, name) in [
              (_Action.print, Icons.print_rounded, l10n.printAction),
              (
                _Action.favorite,
                label.pinned ? Icons.star_rounded : Icons.star_outline_rounded,
                label.pinned ? l10n.savedUnmark : l10n.savedMark,
              ),
              (_Action.rename, Icons.edit_rounded, l10n.savedRename),
              (_Action.copy, Icons.copy_rounded, l10n.savedCopy),
              (
                _Action.sharePicture,
                Icons.image_outlined,
                l10n.savedSharePicture,
              ),
              (_Action.shareFile, Icons.share_rounded, l10n.savedShareFile),
              (_Action.delete, Icons.delete_outline_rounded, l10n.savedDelete),
            ])
              PopupMenuItem(
                value: action,
                child: Row(
                  spacing: Gap.m,
                  children: [
                    Icon(icon, color: context.colors.inkSoft),
                    Flexible(child: Text(name)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
