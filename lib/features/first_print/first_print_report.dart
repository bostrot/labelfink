import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../printer/bluetooth/phone.dart';
import '../../printer/ios_device.dart';

/// App and phone, as far as the report needs them.
@immutable
class PhoneFacts {
  const PhoneFacts({
    this.app = 'unknown',
    this.system = 'System: unknown',
    this.model = 'unknown',
  });

  final String app;

  /// For example `Android: 17 (API 37)`.
  final String system;
  final String model;

  static Future<PhoneFacts> read() async {
    var app = 'unknown';
    try {
      final info = await PackageInfo.fromPlatform();
      app = '${info.version}+${info.buildNumber}';
    } on Object {
      // The report is still worth sending.
    }
    if (onIos) {
      final model = await IosDevice.model();
      return PhoneFacts(
        app: app,
        // "Version 26.4 (Build 23E254a)"
        system: 'iOS: ${Platform.operatingSystemVersion}',
        model: model.isEmpty ? 'unknown' : model,
      );
    }
    final [release, level, maker, model] = await Future.wait([
      phoneProperty('ro.build.version.release'),
      phoneProperty('ro.build.version.sdk'),
      phoneProperty('ro.product.manufacturer'),
      phoneProperty('ro.product.model'),
    ]);
    return PhoneFacts(
      app: app,
      system:
          'Android: ${release.isEmpty ? 'unknown' : '$release (API $level)'}',
      model: model.isEmpty ? 'unknown' : '$maker $model'.trim(),
    );
  }
}

/// Writes the report. English on purpose: it is read by whoever works on the
/// app, not by the one who prints.
abstract final class FirstPrintReport {
  static final _address = RegExp(
    r'(?<![0-9A-Fa-f])(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f])',
  );

  static const hidden = '[hidden]';

  /// `P21_0042` becomes `P21 + 5 more characters`: the ending can be part of
  /// the address.
  static String printerName(String name) {
    final clean = name.trim();
    if (!RegExp('^P2[12]', caseSensitive: false).hasMatch(clean)) {
      return 'another name';
    }
    final rest = clean.length - 3;
    final start = clean.substring(0, 3).toUpperCase();
    return rest == 0 ? start : '$start + $rest more characters';
  }

  static String hex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ');

  static String time(Duration at) =>
      '+${(at.inMilliseconds / 1000).toStringAsFixed(3).padLeft(7)}';

  /// The last gate before the screen: takes out everything that looks like
  /// an address, and the device id and name ending in any form the printer
  /// could have put them into an answer.
  static String clean(
    String report, {
    String deviceId = '',
    String printerName = '',
  }) {
    var out = report.replaceAll(_address, hidden);
    void hide(String secret) {
      if (secret.isEmpty) return;
      out = out.replaceAll(
        RegExp(RegExp.escape(secret), caseSensitive: false),
        hidden,
      );
    }

    hide(deviceId);
    final digits = deviceId.replaceAll(RegExp('[^0-9A-Fa-f]'), '');
    if (digits.length == 12) {
      final bytes = [
        for (var i = 0; i < 12; i += 2)
          int.parse(digits.substring(i, i + 2), radix: 16),
      ];
      hide(hex(bytes));
      hide(hex(bytes.reversed.toList()));
      hide(digits);
      for (final text in [digits, deviceId]) {
        hide(hex(ascii.encode(text.toUpperCase())));
        hide(hex(ascii.encode(text.toLowerCase())));
      }
    }
    final name = printerName.trim();
    if (name.length > 3) {
      hide(name);
      hide(hex(utf8.encode(name)));
      final ending = name.substring(3).replaceAll(RegExp(r'^[\s_\-:]+'), '');
      // Shorter ones would also hit harmless answers.
      if (ending.length >= 4) {
        hide(ending);
        hide(hex(utf8.encode(ending)));
      }
    }
    return out;
  }
}
