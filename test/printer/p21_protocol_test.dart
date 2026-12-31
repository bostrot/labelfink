import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labelfink/core/model/label_media.dart';
import 'package:labelfink/core/render/mono_bitmap.dart';
import 'package:labelfink/printer/p21_protocol.dart';

Uint8List hex(String text) => Uint8List.fromList([
  for (var i = 0; i < text.length; i += 2)
    int.parse(text.substring(i, i + 2), radix: 16),
]);

void main() {
  test('reads the block of a stock roll', () {
    // As answered by several real printers; see docs/protocol.md.
    final roll = P21Protocol.parseRoll(
      hex('000c011203000301121215280f0eed03'),
    )!;
    expect(roll.status, PrinterStatus.ready);
    expect(roll.media, LabelMedia.standard);
  });

  test('the roll of cable labels is known by its number', () {
    final data = hex('000c0122470003010512154b0f0e');
    final crc = P21Protocol.crc16(data);
    final roll = P21Protocol.parseRoll(
      Uint8List.fromList([...data, crc >> 8, crc & 0xff]),
    )!.media!;
    expect(roll.kind, MediaKind.cable);
    expect((roll.widthMm, roll.lengthMm, roll.tailMm), (14, 75, 47));
    expect(LabelMedia.presets.last.fits(roll), isTrue);
  });

  test('busy with the same roll', () {
    final roll = P21Protocol.parseRoll(
      hex('200c011203000301121215280f0e0d22'),
    )!;
    expect(roll.status, PrinterStatus.busy);
  });

  test('damaged block and roll without a tag', () {
    expect(
      P21Protocol.parseRoll(hex('000c011203000301121215280f0eed04')),
      isNull,
    );
    final empty = [0, 12, for (var i = 0; i < 12; i++) 0];
    final crc = P21Protocol.crc16(empty);
    final block = Uint8List.fromList([...empty, crc >> 8, crc & 255]);
    expect(P21Protocol.parseRoll(block)!.media, isNull);
  });

  test('battery is written in decimal digits', () {
    final level = P21Protocol.parseBattery(hex('7500'))!;
    expect(level.percent, 75);
    expect(level.charging, isFalse);
    expect(P21Protocol.parseBattery(hex('9901'))!.charging, isTrue);
    expect(P21Protocol.parseBattery(hex('af00')), isNull);
  });

  test('settings and versions', () {
    final config = P21Protocol.parseConfig(hex('00cb00020204020e0201'))!;
    expect(config.dpi, 203);
    expect(config.hardware, '0.2.2');
    expect(config.firmware, '4.2.14');
    expect(config.autoOff, AutoOff.minutes30);
    expect(config.beep, isTrue);
  });

  test('a job has the lines in order and all dots', () {
    final job = P21Protocol.printJob(
      MonoBitmap(320, 96)..set(0, 0),
      LabelMedia.standard,
      density: 9,
      copies: 2,
    );
    const head =
        'SIZE 14.0 mm,40.0 mm\r\nGAP 5.0 mm,0 mm\r\nDIRECTION 1,1\r\n'
        'DENSITY 9\r\nCLS\r\nBITMAP 0,0,12,320,1,';
    const tail = '\r\nPRINT 2\r\n';
    expect(job.length, head.length + 3840 + tail.length);
    expect(ascii.decode(job.sublist(0, head.length)), head);
    expect(ascii.decode(job.sublist(job.length - tail.length)), tail);
  });

  test('refuses what the printer cannot do', () {
    final bitmap = MonoBitmap(320, 96);
    const media = LabelMedia.standard;
    expect(
      () => P21Protocol.printJob(bitmap, media, density: 16),
      throwsRangeError,
    );
    expect(
      () => P21Protocol.printJob(bitmap, media, copies: 0),
      throwsRangeError,
    );
    expect(
      () => P21Protocol.printJob(MonoBitmap(320, 80), media),
      throwsArgumentError,
    );
  });
}
