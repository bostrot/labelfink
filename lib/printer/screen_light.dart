import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the screen from going dark by itself. The other ends are
/// AppDelegate.swift and MainActivity.kt; no permission is needed.
abstract final class ScreenLight {
  static const channel = MethodChannel('labelfink/screen');

  static Future<void> keepOn({required bool on}) async {
    try {
      await channel.invokeMethod<void>('keepOn', on);
    } on Object catch (error) {
      // Printing works without it.
      debugPrint('Screen: $error');
    }
  }
}
