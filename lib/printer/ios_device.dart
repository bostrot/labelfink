import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Whether iPhone and iPad rules apply. Tests can change the platform.
bool get onIos => defaultTargetPlatform == TargetPlatform.iOS;
bool get onAndroid => defaultTargetPlatform == TargetPlatform.android;

/// The few things only iOS has; the other end is AppDelegate.swift. Does
/// nothing anywhere else.
abstract final class IosDevice {
  static const channel = MethodChannel('labelfink/ios');

  /// iOS stops an app about 30 seconds after it went out of sight. The label
  /// that is being printed then needs up to ten of them, and the last look at
  /// the roll four.
  static const backgroundTime = Duration(seconds: 15);

  /// For example `iPhone17,1`; empty when nobody knows.
  static Future<String> model() async => await _call<String>('model') ?? '';

  /// Keeps the app awake for a while when it goes out of sight.
  static Future<void> beginPrinting() => _call<void>('beginPrinting');

  static Future<void> endPrinting() => _call<void>('endPrinting');

  /// The page of this app in the Settings, where a refused permission can be
  /// changed. iOS asks only once.
  static Future<void> openSettings() async {
    try {
      await launchUrl(Uri.parse('app-settings:'));
    } on Object catch (error) {
      debugPrint('Settings did not open: $error');
    }
  }

  static Future<T?> _call<T>(String method) async {
    if (!onIos) return null;
    try {
      return await channel.invokeMethod<T>(method);
    } on Object catch (error) {
      debugPrint('$method: $error');
      return null;
    }
  }
}
