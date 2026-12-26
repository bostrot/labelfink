import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The motifs the user keeps at hand, as ids. An id may belong to a motif that
/// is not in the catalog any more.
@immutable
class MotifShelf {
  const MotifShelf({this.recent = const [], this.favorites = const []});

  /// Last used first.
  final List<String> recent;

  /// Last added first.
  final List<String> favorites;

  bool isFavorite(String id) => favorites.contains(id);
}

class MotifShelfController extends Notifier<MotifShelf> {
  static const recentKey = 'motifsRecent';
  static const favoritesKey = 'motifsFavorites';
  static const maxRecent = 24;

  late Future<SharedPreferences> _loaded;

  @override
  MotifShelf build() {
    _loaded = _load();
    return const MotifShelf();
  }

  Future<SharedPreferences> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (ref.mounted) {
      state = MotifShelf(
        recent: prefs.getStringList(recentKey) ?? const [],
        favorites: prefs.getStringList(favoritesKey) ?? const [],
      );
    }
    return prefs;
  }

  /// Puts [id] first among the recent motifs.
  Future<void> used(String id) async {
    final prefs = await _loaded;
    if (!ref.mounted) return;
    final recent = [
      id,
      ...state.recent.where((other) => other != id),
    ].take(maxRecent).toList(growable: false);
    state = MotifShelf(recent: recent, favorites: state.favorites);
    await prefs.setStringList(recentKey, recent);
  }

  /// Adds what a backup had, after what is here already.
  Future<void> merge(MotifShelf other) async {
    final prefs = await _loaded;
    if (!ref.mounted) return;
    state = MotifShelf(
      recent: {
        ...state.recent,
        ...other.recent,
      }.take(maxRecent).toList(growable: false),
      favorites: {...state.favorites, ...other.favorites}.toList(),
    );
    await prefs.setStringList(recentKey, state.recent);
    await prefs.setStringList(favoritesKey, state.favorites);
  }

  Future<void> toggleFavorite(String id) async {
    final prefs = await _loaded;
    if (!ref.mounted) return;
    final favorites = state.isFavorite(id)
        ? [...state.favorites.where((other) => other != id)]
        : [id, ...state.favorites];
    state = MotifShelf(recent: state.recent, favorites: favorites);
    await prefs.setStringList(favoritesKey, favorites);
  }
}

final motifShelfProvider = NotifierProvider<MotifShelfController, MotifShelf>(
  MotifShelfController.new,
);
