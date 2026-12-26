import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ids of the fonts picked last, the newest first.
class RecentFonts extends AsyncNotifier<List<String>> {
  static const _key = 'recentFonts';
  static const _most = 4;

  @override
  Future<List<String>> build() async =>
      (await SharedPreferences.getInstance()).getStringList(_key) ?? const [];

  Future<void> add(String id) async {
    final before = await future;
    final now = [id, ...before.where((other) => other != id)];
    final ids = now.take(_most).toList();
    state = AsyncData(ids);
    await (await SharedPreferences.getInstance()).setStringList(_key, ids);
  }
}

final recentFontsProvider = AsyncNotifierProvider<RecentFonts, List<String>>(
  RecentFonts.new,
);
