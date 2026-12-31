import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/model/label_document.dart';
import '../../core/render/label_pages.dart';
import '../../core/render/label_renderer.dart';

/// Works out the labels of a list for a screen. With 200 of them that takes a
/// while: the last call counts, and the one before ends at once.
class PageWork extends ChangeNotifier {
  /// The labels as they come out; those from before the last change until the
  /// new ones are ready.
  List<LabelPage> get pages => _pages;
  List<LabelPage> _pages = const [];

  /// The new ones on their way; null when [pages] are up to date.
  Future<List<LabelPage>>? get running => _running;
  Future<List<LabelPage>>? _running;

  /// Whether that takes long enough to say so.
  bool get isSlow => _slow;
  bool _slow = false;

  Timer? _patience;
  int _turn = 0;
  bool _gone = false;

  /// For [label], or for [parts] made from it.
  void start(
    LabelRenderer renderer,
    LabelDocument label, {
    List<LabelDocument>? parts,
  }) {
    final turn = ++_turn;
    _patience ??= Timer(const Duration(milliseconds: 300), () {
      _slow = true;
      notifyListeners();
    });
    _running = _work(renderer, label, parts, turn)..ignore();
    notifyListeners();
  }

  Future<List<LabelPage>> _work(
    LabelRenderer renderer,
    LabelDocument label,
    List<LabelDocument>? parts,
    int turn,
  ) async {
    void look() {
      if (turn != _turn) throw const OldWork();
    }

    try {
      final pages = await settle(renderer, label, pages: parts, look: look);
      look();
      _pages = pages;
      return pages;
    } finally {
      if (turn == _turn) _end();
    }
  }

  void _end() {
    _patience?.cancel();
    _patience = null;
    _slow = false;
    _running = null;
    if (!_gone) notifyListeners();
  }

  /// There is nothing to work out.
  void clear() {
    _turn++;
    _pages = const [];
    _end();
  }

  @override
  void dispose() {
    _gone = true;
    _turn++;
    _patience?.cancel();
    super.dispose();
  }
}
