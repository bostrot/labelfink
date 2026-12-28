import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/catalog/motif.dart';
import '../../core/catalog/motif_catalog.dart';
import '../../core/catalog/motif_shelf.dart';
import '../../design/colors.dart';
import '../../design/keys.dart';
import '../../design/pieces.dart';
import '../../l10n/l10n.dart';

/// What the grid shows: everything, the user's own picks or one category.
@immutable
sealed class _Shown {
  const _Shown();
}

class _All extends _Shown {
  const _All();
}

class _Recent extends _Shown {
  const _Recent();
}

class _Favorites extends _Shown {
  const _Favorites();
}

class _Category extends _Shown {
  const _Category(this.name);

  final String name;

  @override
  bool operator ==(Object other) => other is _Category && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// Search, categories and the grid; used by the library and by the editor.
class MotifBrowser extends ConsumerStatefulWidget {
  const MotifBrowser({required this.onPick, super.key});

  final ValueChanged<String> onPick;

  @override
  ConsumerState<MotifBrowser> createState() => _MotifBrowserState();
}

class _MotifBrowserState extends ConsumerState<MotifBrowser> {
  final _search = TextEditingController();
  _Shown _shown = const _All();

  (MotifCatalog, String, String)? _foundFor;
  List<Motif> _found = const [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Searches only when something changed, not on every build.
  List<Motif> _find(MotifCatalog catalog, String query, String language) {
    final wanted = (catalog, query, language);
    if (_foundFor != wanted) {
      _foundFor = wanted;
      _found = catalog.search(query, language);
    }
    return _found;
  }

  List<Motif> _pick(List<Motif> found, List<String> ids, bool searching) {
    final byId = {for (final motif in found) motif.id: motif};
    return searching
        // Best match first.
        ? [
            for (final motif in found)
              if (ids.contains(motif.id)) motif,
          ]
        : [for (final id in ids) ?byId[id]];
  }

  void _use(String id) {
    ref.read(motifShelfProvider.notifier).used(id);
    widget.onPick(id);
  }

  Future<void> _showMore(Motif motif, String name) async {
    final use = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _MotifSheet(motif: motif, name: name),
    );
    if (use == true && mounted) _use(motif.id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final catalog = ref.watch(motifCatalogProvider);
    final shelf = ref.watch(motifShelfProvider);
    final language = Localizations.localeOf(context).languageCode;
    final query = _search.text.trim();
    final found = _find(catalog, query, language);
    final shown = _shown;
    final motifs = switch (shown) {
      _All() => found,
      _Recent() => _pick(found, shelf.recent, query.isNotEmpty),
      _Favorites() => _pick(found, shelf.favorites, query.isNotEmpty),
      _Category(:final name) => [
        for (final motif in found)
          if (motif.category == name) motif,
      ],
    };
    ChoiceKey choice(String label, _Shown what, {IconData? icon}) => ChoiceKey(
      label: label,
      icon: icon,
      selected: shown == what,
      onTap: () => setState(() => _shown = what),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.screen),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: l10n.motifsSearch,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: l10n.motifsClear,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(_search.clear),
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
              choice(l10n.motifsAll, const _All()),
              if (shelf.recent.isNotEmpty)
                choice(
                  l10n.motifsRecent,
                  const _Recent(),
                  icon: Icons.history_rounded,
                ),
              choice(
                l10n.motifsFavorites,
                const _Favorites(),
                icon: Icons.star_rounded,
              ),
              for (final category in catalog.categories)
                choice(categoryName(l10n, category), _Category(category)),
            ],
          ),
        ),
        Expanded(
          child: motifs.isEmpty
              ? _nothing(l10n, elsewhere: query.isNotEmpty && found.isNotEmpty)
              : GridView.builder(
                  // Another search or category starts at the top again.
                  key: ValueKey((shown, query)),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(Gap.screen)
                      .copyWith(bottom: context.bottomRoom),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 88,
                    mainAxisSpacing: Gap.s,
                    crossAxisSpacing: Gap.s,
                  ),
                  itemCount: motifs.length,
                  itemBuilder: (context, index) {
                    final motif = motifs[index];
                    final name = catalog.nameOf(motif.id, language);
                    return MotifTile(
                      motif: motif,
                      name: name,
                      favorite: shelf.isFavorite(motif.id),
                      onTap: () => _use(motif.id),
                      onMore: () => _showMore(motif, name),
                      onFavorite: () => ref
                          .read(motifShelfProvider.notifier)
                          .toggleFavorite(motif.id),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _nothing(AppL10n l10n, {required bool elsewhere}) {
    if (_shown is _Favorites && _search.text.trim().isEmpty) {
      return Notice(
        icon: Icons.star_outline_rounded,
        title: l10n.motifsNoFavoritesTitle,
        text: l10n.motifsNoFavoritesText,
      );
    }
    return Semantics(
      liveRegion: true,
      child: Notice(
        icon: Icons.search_off_rounded,
        title: l10n.motifsNoneTitle,
        text: l10n.motifsNoneText,
        action: elsewhere ? l10n.motifsEverywhere : null,
        onAction: () => setState(() => _shown = const _All()),
        tone: KeyTone.plain,
      ),
    );
  }

  static String categoryName(AppL10n l10n, String category) =>
      switch (category) {
        'household' => l10n.motifsHousehold,
        'kitchen' => l10n.motifsKitchen,
        'food' => l10n.motifsFood,
        'spices' => l10n.motifsSpices,
        'office' => l10n.motifsOffice,
        'cables' => l10n.motifsCables,
        'tools' => l10n.motifsTools,
        'garden' => l10n.motifsGarden,
        'moving' => l10n.motifsMoving,
        'children' => l10n.motifsChildren,
        'animals' => l10n.motifsAnimals,
        'seasons' => l10n.motifsSeasons,
        'warnings' => l10n.motifsWarnings,
        'arrows' => l10n.motifsArrows,
        'laundry' => l10n.motifsLaundry,
        'health' => l10n.motifsHealth,
        _ => category,
      };
}

class MotifTile extends StatelessWidget {
  const MotifTile({
    required this.motif,
    required this.name,
    required this.onTap,
    required this.onMore,
    required this.onFavorite,
    this.favorite = false,
    super.key,
  });

  final Motif motif;
  final String name;
  final bool favorite;
  final VoidCallback onTap;

  /// Touch and hold.
  final VoidCallback onMore;

  /// For screen readers, which have it in their menu.
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      button: true,
      label: name,
      value: favorite ? l10n.motifsFavorites : null,
      excludeSemantics: true,
      onTap: onTap,
      customSemanticsActions: {
        CustomSemanticsAction(
          label: favorite ? l10n.motifsRemoveFavorite : l10n.motifsAddFavorite,
        ): onFavorite,
      },
      child: Material(
        color: context.colors.paper,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMore,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.all(Gap.m),
                child: CustomPaint(painter: _MotifPainter(motif)),
              ),
              if (favorite)
                const PositionedDirectional(
                  top: Gap.xs / 2,
                  end: Gap.xs / 2,
                  // On white paper in both themes.
                  child: Icon(
                    Icons.star_rounded,
                    size: Gap.l,
                    color: FinkColors.print,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One motif large, with its name and what can be done with it.
class _MotifSheet extends ConsumerWidget {
  const _MotifSheet({required this.motif, required this.name});

  final Motif motif;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final favorite = ref.watch(motifShelfProvider).isFavorite(motif.id);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Gap.screen),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.m,
        children: [
          Center(
            child: ExcludeSemantics(
              child: SizedBox.square(
                dimension: 128,
                child: Material(
                  color: context.colors.paper,
                  borderRadius: BorderRadius.circular(Corner.key),
                  child: Padding(
                    padding: const EdgeInsets.all(Gap.l),
                    child: CustomPaint(painter: _MotifPainter(motif)),
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            header: true,
            child: Text(
              name,
              style: context.text.titleLarge,
              textAlign: TextAlign.center,
            ),
          ),
          KeyButton(
            label: l10n.motifsUse,
            tone: KeyTone.main,
            expand: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          KeyButton(
            label: favorite
                ? l10n.motifsRemoveFavorite
                : l10n.motifsAddFavorite,
            icon: favorite ? Icons.star_rounded : Icons.star_outline_rounded,
            expand: true,
            onPressed: () =>
                ref.read(motifShelfProvider.notifier).toggleFavorite(motif.id),
          ),
        ],
      ),
    );
  }
}

/// Only the picture, as black as it prints.
class MotifPicture extends StatelessWidget {
  const MotifPicture(this.motif, {super.key});

  final Motif motif;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _MotifPainter(motif));
}

class _MotifPainter extends CustomPainter {
  const _MotifPainter(this.motif);

  final Motif motif;

  @override
  void paint(Canvas canvas, Size size) =>
      motif.paint(canvas, size, FinkColors.print);

  @override
  bool shouldRepaint(_MotifPainter old) => old.motif != motif;
}
