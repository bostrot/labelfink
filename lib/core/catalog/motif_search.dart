import 'dart:math' as math;

/// The search words of all motifs in one language, ready to be searched.
class MotifIndex {
  /// [words] is motif id to words, split by commas; the first is the name.
  MotifIndex(Map<String, String> words) {
    for (final MapEntry(key: id, value: text) in words.entries) {
      final terms = foldForSearch(text).split(',');
      _names[id] = terms.first.trim();
      for (final (index, term) in terms.indexed) {
        for (final word in term.split(' ')) {
          if (word.isEmpty) continue;
          final places = _places[word] ??= {};
          places[id] = index == 0 || (places[id] ?? false);
        }
      }
    }
  }

  final Map<String, String> _names = {};

  /// Word to the motifs that have it, and whether it is part of their name.
  /// Many motifs share words, so each word is compared only once.
  final Map<String, Map<String, bool>> _places = {};

  /// Points for every motif that has [part]; more is better. Only words that
  /// start with it count unless [inside] is set.
  Map<String, int> find(QueryPart part, {required bool inside}) {
    final points = <String, int>{};
    for (final MapEntry(key: word, value: motifs) in _places.entries) {
      var base = 0;
      for (final form in part.forms) {
        if (word == form) {
          base = 12;
          break;
        }
        if (word.startsWith(form)) {
          base = math.max(base, 6);
        } else if (inside && form.length >= part.insideFrom) {
          if (word.contains(form)) base = math.max(base, 1);
        }
      }
      if (base > 0) _give(points, motifs, base);
    }
    return points;
  }

  /// Like [find], for words that differ from [part] by a typing mistake.
  Map<String, int> findSimilar(QueryPart part) {
    final points = <String, int>{};
    final typed = part.forms.first;
    if (part.isChinese) return _withAllCharacters(typed);
    final allowed = _allowedMistakes(typed);
    if (allowed == 0) return points;
    for (final MapEntry(key: word, value: motifs) in _places.entries) {
      if (word.length < typed.length - allowed) continue;
      final (whole, start) = _distance(typed, word, allowed);
      if (whole <= allowed) {
        _give(points, motifs, 12 - 4 * whole);
      } else if (start <= allowed && typed.length >= 5) {
        _give(points, motifs, 9 - 4 * start);
      }
    }
    return points;
  }

  /// Chinese has no small typing mistakes, but words are put together freely:
  /// 红苹果 finds what has 红色 and 苹果.
  Map<String, int> _withAllCharacters(String typed) {
    Set<String>? motifs;
    for (final char in typed.runes.map(String.fromCharCode)) {
      final having = {
        for (final MapEntry(key: word, value: ids) in _places.entries)
          if (word.contains(char)) ...ids.keys,
      };
      motifs = motifs == null ? having : motifs.intersection(having);
    }
    return {for (final id in motifs ?? const <String>{}) id: 1};
  }

  bool isNamed(String id, String query) => _names[id] == query;

  static void _give(
    Map<String, int> points,
    Map<String, bool> motifs,
    int base,
  ) {
    for (final MapEntry(key: id, value: inName) in motifs.entries) {
      final now = base + (inName ? 3 : 0);
      if (now > (points[id] ?? 0)) points[id] = now;
    }
  }

  static int _allowedMistakes(String word) => switch (word.length) {
    < 4 => 0,
    < 8 => 1,
    _ => 2,
  };
}

/// One word of what the user typed.
class QueryPart {
  QueryPart(String word, String language)
    : forms = {
        word,
        // "Moehre" on a keyboard without umlauts.
        if (language == 'de')
          word.replaceAllMapped(RegExp('([aou])e'), (match) => match[1]!),
        // Arabic words come with and without the article.
        if (word.startsWith('ال') && word.length > 4) word.substring(2),
      }.toList(growable: false),
      isChinese = _han.hasMatch(word),
      _isLatin = _latin.hasMatch(word);

  /// As typed first, then other ways to write it.
  final List<String> forms;

  final bool isChinese;
  final bool _isLatin;

  /// From this length on it may also be in the middle of a word.
  int get insideFrom => isChinese ? 1 : (_isLatin ? 3 : 2);

  static final _han = RegExp(r'[\u3400-\u9fff]');
  static final _latin = RegExp('[a-z]');
}

const _plain = {
  'a': 'áàâãäåāăą',
  'c': 'çćč',
  'e': 'éèêëēęě',
  'i': 'íìîïīı',
  'n': 'ñńň',
  'o': 'óòôõöøō',
  's': 'śšş',
  'u': 'úùûüūů',
  'y': 'ýÿ',
  'z': 'źżž',
  'ae': 'æ',
  'oe': 'œ',
  'ss': 'ß',
  // Arabic: letters that people swap when typing.
  'ا': 'أإآٱ',
  'ي': 'ىئ',
  'و': 'ؤ',
  'ه': 'ة',
  // Hindi: with and without the dot below, both signs for a nasal.
  'क': '\u0958',
  'ख': '\u0959',
  'ग': '\u095a',
  'ज': '\u095b',
  'ड': '\u095c',
  'ढ': '\u095d',
  'फ': '\u095e',
  'य': '\u095f',
  '\u0902': '\u0901',
  ',': '，、،',
  ' ': '-–_/’\'"“”„«»().!?;:&·।\t\n\u00a0\u3000',
};

final Map<int, String> _folds = {
  for (final MapEntry(key: to, value: from) in _plain.entries)
    for (final char in from.runes) char: to,
};

bool _isMark(int char) =>
    (char >= 0x300 && char <= 0x36f) || // accents written on their own
    (char >= 0x64b && char <= 0x65f) || // Arabic short vowels
    char == 0x670 ||
    char == 0x640 || // Arabic stretching
    char == 0x93c || // Hindi dot below
    (char >= 0x200b && char <= 0x200f) || // joiners, direction
    (char >= 0xfe00 && char <= 0xfe0f);

final _hindiNasal = RegExp('[ङञणनम]\u094d(?=[क-म])');

/// Small letters without accents, so that words can be compared.
String foldForSearch(String text) {
  final out = StringBuffer();
  for (final char in text.toLowerCase().runes) {
    if (_isMark(char)) continue;
    final to = _folds[char];
    if (to == null) {
      out.writeCharCode(char);
    } else {
      out.write(to);
    }
  }
  // हिन्दी and हिंदी are the same word.
  return out.toString().replaceAll(_hindiNasal, '\u0902');
}

/// Mistakes between [typed] and all of [word], and between [typed] and the
/// best start of [word]. Missing, extra, wrong and swapped letters count one
/// each. Stops early above [limit].
(int, int) _distance(String typed, String word, int limit) {
  final width = math.min(word.length, typed.length + limit);
  var before = List.filled(width + 1, 0);
  var last = List.generate(width + 1, (index) => index);
  var now = List.filled(width + 1, 0);
  for (var i = 1; i <= typed.length; i++) {
    now[0] = i;
    var best = i;
    final a = typed.codeUnitAt(i - 1);
    for (var j = 1; j <= width; j++) {
      final b = word.codeUnitAt(j - 1);
      var cost = math.min(
        last[j - 1] + (a == b ? 0 : 1),
        math.min(last[j], now[j - 1]) + 1,
      );
      if (i > 1 &&
          j > 1 &&
          a == word.codeUnitAt(j - 2) &&
          b == typed.codeUnitAt(i - 2)) {
        cost = math.min(cost, before[j - 2] + 1);
      }
      now[j] = cost;
      if (cost < best) best = cost;
    }
    if (best > limit) return (limit + 1, limit + 1);
    (before, last, now) = (last, now, before);
  }
  return (width < word.length ? limit + 1 : last[width], last.reduce(math.min));
}
