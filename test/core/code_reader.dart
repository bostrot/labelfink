import 'dart:convert';
import 'dart:typed_data';

import 'package:labelfink/core/render/mono_bitmap.dart';

/// Reads codes back from finished dots, for tests only. Written from the
/// standards and independent of the package that draws them. It wants an
/// upright code without anything else near it, but checks everything a
/// scanner checks: format, repair data, check digits.
String readQr(MonoBitmap dots) {
  final ink = _Ink(dots);
  // The top edge of the first finder pattern is 7 modules long.
  var run = 0;
  while (dots.isInk(ink.left + run, ink.top)) {
    run++;
  }
  _need(run % 7 == 0, 'finder pattern');
  final module = run ~/ 7;
  _need(ink.width == ink.height && ink.width % module == 0, 'square');
  final size = ink.width ~/ module;
  _need(size >= 21 && (size - 17) % 4 == 0, 'size $size');
  final version = (size - 17) ~/ 4;
  bool dark(int x, int y) => dots.isInk(
    ink.left + x * module + module ~/ 2,
    ink.top + y * module + module ~/ 2,
  );

  var format = 0;
  for (final (x, y) in [
    for (var i = 0; i < 6; i++) (i, 8),
    (7, 8),
    (8, 8),
    (8, 7),
    for (var i = 5; i >= 0; i--) (8, i),
  ]) {
    format = format << 1 | (dark(x, y) ? 1 : 0);
  }
  format ^= 0x5412;
  final level = const {1: 0, 0: 1, 3: 2, 2: 3}[format >> 13]!;
  final mask = format >> 10 & 7;
  _need(_bch(format >> 10) == format, 'format');

  final centres = _alignment(version, size);
  bool reserved(int x, int y) {
    if (x == 6 || y == 6) return true;
    if (y < 9 && (x < 9 || x >= size - 8) || x < 9 && y >= size - 8) {
      return true;
    }
    if (version >= 7 && (y < 6 && x >= size - 11 || x < 6 && y >= size - 11)) {
      return true;
    }
    for (final a in centres) {
      for (final b in centres) {
        final finder =
            a == 6 && b == 6 ||
            a == 6 && b == size - 7 ||
            a == size - 7 && b == 6;
        if (!finder && (x - a).abs() <= 2 && (y - b).abs() <= 2) return true;
      }
    }
    return false;
  }

  bool masked(int x, int y) => switch (mask) {
    0 => (x + y) % 2 == 0,
    1 => y % 2 == 0,
    2 => x % 3 == 0,
    3 => (x + y) % 3 == 0,
    4 => (x ~/ 3 + y ~/ 2) % 2 == 0,
    5 => x * y % 2 + x * y % 3 == 0,
    6 => (x * y % 2 + x * y % 3) % 2 == 0,
    _ => ((x + y) % 2 + x * y % 3) % 2 == 0,
  };

  final bits = <int>[];
  var up = true;
  for (var right = size - 1; right > 0; right -= 2) {
    if (right == 6) right--;
    for (var i = 0; i < size; i++) {
      final y = up ? size - 1 - i : i;
      for (final x in [right, right - 1]) {
        if (!reserved(x, y)) bits.add(dark(x, y) != masked(x, y) ? 1 : 0);
      }
    }
    up = !up;
  }
  final words = [
    for (var i = 0; i + 8 <= bits.length; i += 8)
      bits.skip(i).take(8).fold(0, (word, bit) => word << 1 | bit),
  ];

  final blocks = _blockCount[level][version - 1];
  final repair = _repairWords[level][version - 1];
  final short = words.length ~/ blocks;
  final shortBlocks = blocks - words.length % blocks;
  final data = List.generate(blocks, (_) => <int>[]);
  var next = 0;
  for (var i = 0; i <= short - repair; i++) {
    for (var b = 0; b < blocks; b++) {
      if (i < short - repair || b >= shortBlocks) data[b].add(words[next++]);
    }
  }
  final whole = [
    for (final block in data) [...block],
  ];
  for (var i = 0; i < repair; i++) {
    for (final block in whole) {
      block.add(words[next++]);
    }
  }
  for (final block in whole) {
    _need(_isRepaired(block, repair), 'repair data');
  }

  final stream = [
    for (final block in data)
      for (final word in block)
        for (var bit = 7; bit >= 0; bit--) word >> bit & 1,
  ];
  var at = 0;
  int take(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = value << 1 | stream[at++];
    }
    return value;
  }

  final out = BytesBuilder();
  while (stream.length - at >= 4) {
    final mode = take(4);
    if (mode == 0) break;
    _need(mode == 4, 'mode $mode');
    final length = take(version < 10 ? 8 : 16);
    for (var i = 0; i < length; i++) {
      out.addByte(take(8));
    }
  }
  return utf8.decode(out.takeBytes());
}

/// Bars of one row, as text of 1 and 0 per module.
String _modules(MonoBitmap dots, int modules) {
  final ink = _Ink(dots, firstRowOnly: true);
  _need(ink.width % modules == 0, '${ink.width} dots for $modules');
  final module = ink.width ~/ modules;
  return [
    for (var i = 0; i < modules; i++)
      dots.isInk(ink.left + i * module + module ~/ 2, ink.top) ? '1' : '0',
  ].join();
}

String readEan13(MonoBitmap dots) {
  final modules = _modules(dots, 95);
  _need(modules.startsWith('101') && modules.endsWith('101'), 'ends');
  _need(modules.substring(45, 50) == '01010', 'middle');
  String flip(String code) =>
      code.split('').map((bit) => bit == '1' ? '0' : '1').join();
  final odd = _eanOdd;
  final right = odd.map(flip).toList();
  final even = [for (final code in right) code.split('').reversed.join()];
  var parity = '';
  var digits = '';
  for (var i = 0; i < 6; i++) {
    final code = modules.substring(3 + i * 7, 10 + i * 7);
    final isOdd = odd.contains(code);
    parity += isOdd ? 'L' : 'G';
    digits += '${(isOdd ? odd : even).indexOf(code)}';
  }
  for (var i = 0; i < 6; i++) {
    digits += '${right.indexOf(modules.substring(50 + i * 7, 57 + i * 7))}';
  }
  final all = '${_eanParity.indexOf(parity)}$digits';
  _need(!all.contains('-'), 'digit');
  final sum = [
    for (final (i, digit) in all.split('').indexed)
      int.parse(digit) * (i.isOdd ? 3 : 1),
  ].reduce((a, b) => a + b);
  _need(sum % 10 == 0, 'check digit');
  return all;
}

String readCode128(MonoBitmap dots) {
  final ink = _Ink(dots, firstRowOnly: true);
  final runs = <int>[];
  for (var x = ink.left; x < ink.left + ink.width; x++) {
    final same =
        x > ink.left && dots.isInk(x, ink.top) == dots.isInk(x - 1, ink.top);
    same ? runs.last++ : runs.add(1);
  }
  // Every start pattern begins with a bar of two modules.
  _need(runs.first.isEven, 'start');
  final module = runs.first ~/ 2;
  final widths = runs.map((run) => run / module).toList();
  _need(widths.every((width) => width == width.roundToDouble()), 'widths');
  _need((widths.length - 7) % 6 == 0, 'length');
  final values = [
    for (var i = 0; i < widths.length - 7; i += 6)
      _code128.indexOf(
        widths.skip(i).take(6).map((width) => width.round()).join(),
      ),
  ];
  _need(!values.contains(-1), 'pattern');
  _need(
    widths.skip(widths.length - 7).map((w) => w.round()).join() == '2331112',
    'stop',
  );
  final check = values.removeLast();
  var sum = values.first;
  for (var i = 1; i < values.length; i++) {
    sum += i * values[i];
  }
  _need(sum % 103 == check, 'check sum');
  var table = const {103: 'A', 104: 'B', 105: 'C'}[values.first]!;
  final out = StringBuffer();
  for (final value in values.skip(1)) {
    if (table == 'C' && value < 100) {
      out.write('$value'.padLeft(2, '0'));
    } else if (value == 99) {
      table = 'C';
    } else if (value == 100) {
      table = 'B';
    } else if (value == 101) {
      table = 'A';
    } else {
      _need(value < 96, 'function $value');
      out.writeCharCode(table == 'A' && value >= 64 ? value - 64 : value + 32);
    }
  }
  return out.toString();
}

void _need(bool ok, String what) {
  if (!ok) throw FormatException('cannot read the code: $what');
}

/// Where the ink is.
class _Ink {
  _Ink(MonoBitmap dots, {bool firstRowOnly = false}) {
    var (x0, y0, x1, y1) = (dots.width, dots.height, -1, -1);
    for (var y = 0; y < dots.height; y++) {
      if (firstRowOnly && y1 >= 0) break;
      for (var x = 0; x < dots.width; x++) {
        if (!dots.isInk(x, y)) continue;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        y1 = y;
      }
    }
    _need(x1 >= 0, 'nothing printed');
    left = x0;
    top = y0;
    width = x1 - x0 + 1;
    height = y1 - y0 + 1;
  }

  late final int left;
  late final int top;
  late final int width;
  late final int height;
}

int _bch(int data) {
  var rest = data << 10;
  for (var bit = 14; bit >= 10; bit--) {
    if (rest >> bit & 1 == 1) rest ^= 0x537 << (bit - 10);
  }
  return data << 10 | rest;
}

List<int> _alignment(int version, int size) {
  if (version == 1) return const [];
  final count = version ~/ 7 + 2;
  final step = count == 2
      ? size - 13
      : ((size - 13) / (count - 1) / 2).ceil() * 2;
  return [6, for (var i = count - 2; i >= 0; i--) size - 7 - i * step];
}

/// True when the block is a multiple of the generator: no fault anywhere.
bool _isRepaired(List<int> block, int repair) {
  int times(int a, int b) {
    var result = 0;
    for (var bit = 7; bit >= 0; bit--) {
      result = result << 1 ^ (result >> 7) * 0x11d;
      if (b >> bit & 1 == 1) result ^= a;
    }
    return result;
  }

  var root = 1;
  for (var i = 0; i < repair; i++) {
    final sum = block.fold(0, (sum, word) => times(sum, root) ^ word);
    if (sum != 0) return false;
    root = times(root, 2);
  }
  return true;
}

/// Versions 1 to 10 for low, medium, quartile and high.
const _repairWords = [
  [7, 10, 15, 20, 26, 18, 20, 24, 30, 18],
  [10, 16, 26, 18, 24, 16, 18, 22, 22, 26],
  [13, 22, 18, 26, 18, 24, 18, 22, 20, 24],
  [17, 28, 22, 16, 22, 28, 26, 26, 24, 28],
];
const _blockCount = [
  [1, 1, 1, 1, 1, 2, 2, 2, 2, 4],
  [1, 1, 1, 2, 2, 4, 4, 4, 5, 5],
  [1, 1, 2, 2, 4, 4, 6, 6, 8, 8],
  [1, 1, 2, 4, 4, 4, 5, 6, 8, 8],
];

const _eanOdd = [
  '0001101', '0011001', '0010011', '0111101', '0100011', //
  '0110001', '0101111', '0111011', '0110111', '0001011',
];
const _eanParity = [
  'LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', //
  'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL',
];

/// Widths of bars and gaps for the values 0 to 105.
const _code128 = [
  '212222', '222122', '222221', '121223', '121322', '131222', '122213', //
  '122312', '132212', '221213', '221312', '231212', '112232', '122132',
  '122231', '113222', '123122', '123221', '223211', '221132', '221231',
  '213212', '223112', '312131', '311222', '321122', '321221', '312212',
  '322112', '322211', '212123', '212321', '232121', '111323', '131123',
  '131321', '112313', '132113', '132311', '211313', '231113', '231311',
  '112133', '112331', '132131', '113123', '113321', '133121', '313121',
  '211331', '231131', '213113', '213311', '213131', '311123', '311321',
  '331121', '312113', '312311', '332111', '314111', '221411', '431111',
  '111224', '111422', '121124', '121421', '141122', '141221', '112214',
  '112412', '122114', '122411', '142112', '142211', '241211', '221114',
  '413111', '241112', '134111', '111242', '121142', '121241', '114212',
  '124112', '124211', '411212', '421112', '421211', '212141', '214121',
  '412121', '111143', '111341', '131141', '114113', '114311', '411113',
  '411311', '113141', '114131', '311141', '411131', '211412', '211214',
  '211232',
];
