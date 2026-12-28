import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../core/model/label_media.dart';
import '../core/render/mono_bitmap.dart';

/// What the printer reports about itself. See docs/protocol.md.
enum PrinterStatus {
  ready(0x00),
  lidOpen(0x01),
  feeding(0x02),
  paperError(0x03),
  noPaper(0x04),
  paused(0x10),
  busy(0x20),
  outOfPaper(0x24),
  lowBattery(0x30),
  overheated(0x80),
  noPower(0x90),
  unknown(-1);

  const PrinterStatus(this.code);

  final int code;

  static PrinterStatus fromCode(int code) =>
      values.firstWhere((status) => status.code == code, orElse: () => unknown);

  /// Goes away by itself; everything else needs a hand.
  bool get isWorking => this == busy || this == feeding;
}

@immutable
class BatteryLevel {
  const BatteryLevel(this.percent, {required this.charging});

  final int percent;
  final bool charging;
}

enum AutoOff {
  never,
  minutes15,
  minutes30,
  minutes60;

  int? get minutes => switch (this) {
    never => null,
    minutes15 => 15,
    minutes30 => 30,
    minutes60 => 60,
  };
}

@immutable
class PrinterConfig {
  const PrinterConfig({
    required this.dpi,
    required this.hardware,
    required this.firmware,
    required this.autoOff,
    required this.beep,
  });

  final int dpi;
  final String hardware;
  final String firmware;
  final AutoOff autoOff;
  final bool beep;
}

/// Answer to the roll question: status plus what the tag in the roll says.
@immutable
class RollReport {
  const RollReport(this.status, this.media);

  final PrinterStatus status;

  /// Null without a readable tag; printing still works then.
  final LabelMedia? media;
}

/// Builds commands and reads answers. No connection, no state.
abstract final class P21Protocol {
  static const int minDensity = 1;
  static const int maxDensity = 15;

  static final Uint8List statusQuery = Uint8List.fromList([
    0x1b,
    0x21,
    0x3f,
    0x0d,
    0x0a,
  ]);
  static final Uint8List rollQuery = Uint8List.fromList([
    0x1b,
    0x21,
    0x6f,
    0x0d,
    0x0a,
  ]);
  static final Uint8List batteryQuery = ascii.encode('BATTERY?\r\n');
  static final Uint8List configQuery = ascii.encode('CONFIG?\r\n');

  static Uint8List setBeep({required bool on}) =>
      Uint8List.fromList([...ascii.encode('BEEP '), on ? 1 : 0, 0x0d, 0x0a]);

  static Uint8List setAutoOff(AutoOff value) =>
      Uint8List.fromList([...ascii.encode('TIMER '), value.index, 0x0d, 0x0a]);

  static Uint8List printJob(
    MonoBitmap bitmap,
    LabelMedia media, {
    int density = 12,
    int copies = 1,
  }) {
    if (bitmap.height != LabelMedia.headDots) {
      throw ArgumentError.value(bitmap.height, 'bitmap.height');
    }
    RangeError.checkValueInInterval(density, minDensity, maxDensity, 'density');
    RangeError.checkValueInInterval(copies, 1, 99, 'copies');
    final head =
        'SIZE ${_mm(media.widthMm)} mm,${_mm(media.lengthMm)} mm\r\n'
        'GAP ${_mm(media.gapMm)} mm,0 mm\r\n'
        'DIRECTION 1,1\r\n'
        'DENSITY $density\r\n'
        'CLS\r\n'
        'BITMAP 0,0,${bitmap.height ~/ 8},${bitmap.width},1,';
    return (BytesBuilder(copy: false)
          ..add(ascii.encode(head))
          ..add(bitmap.packForHead())
          ..add(ascii.encode('\r\nPRINT $copies\r\n')))
        .takeBytes();
  }

  static BatteryLevel? parseBattery(Uint8List payload) {
    if (payload.length < 2) return null;
    final tens = payload[0] >> 4;
    final ones = payload[0] & 0x0f;
    if (tens > 9 || ones > 9) return null;
    return BatteryLevel(tens * 10 + ones, charging: payload[1] != 0);
  }

  static PrinterConfig? parseConfig(Uint8List payload) {
    if (payload.length < 10) return null;
    final timer = payload[8];
    return PrinterConfig(
      dpi: payload[0] << 8 | payload[1],
      hardware: payload.sublist(2, 5).join('.'),
      firmware: payload.sublist(5, 8).join('.'),
      autoOff: timer < AutoOff.values.length
          ? AutoOff.values[timer]
          : AutoOff.never,
      beep: payload[9] != 0,
    );
  }

  /// Null when the block is damaged.
  static RollReport? parseRoll(Uint8List block) {
    if (block.length < 16 ||
        crc16(block.sublist(0, 14)) != (block[14] << 8 | block[15])) {
      return null;
    }
    final status = PrinterStatus.fromCode(block[0]);
    final width = block[13];
    final length = block[11];
    if (width == 0 || length == 0) return RollReport(status, null);
    final format = block[3] >> 4;
    // Old tags keep the width one byte earlier and 15 in the last one.
    final realWidth = format == 0 && block[12] != 0 ? block[12] : width;
    // The one roll of cable labels in the public list of rolls. Its tag does
    // not say "cable", only its number tells.
    final flag = block[3] == 0x22 && block[4] == 0x47 && length == 75;
    final kind = switch (block[7] & 0x0f) {
      _ when flag => MediaKind.cable,
      0 => MediaKind.continuous,
      2 => MediaKind.blackMark,
      _ => MediaKind.gapped,
    };
    return RollReport(
      status,
      LabelMedia(
        widthMm: realWidth.toDouble(),
        lengthMm: length.toDouble(),
        gapMm: kind == MediaKind.continuous ? 0 : 5,
        kind: kind,
        tailMm: flag ? 47 : 0,
        color: switch (block[4]) {
          _ when flag => MediaColor.white,
          2 => MediaColor.transparent,
          3 => MediaColor.white,
          4 => MediaColor.pink,
          5 => MediaColor.blue,
          6 => MediaColor.yellow,
          _ => MediaColor.unknown,
        },
      ),
    );
  }

  /// CRC-16/MODBUS.
  static int crc16(List<int> data) {
    var crc = 0xffff;
    for (final byte in data) {
      crc ^= byte;
      for (var i = 0; i < 8; i++) {
        crc = crc & 1 == 1 ? crc >> 1 ^ 0xa001 : crc >> 1;
      }
    }
    return crc;
  }

  static String _mm(double value) => value.toStringAsFixed(1);
}
