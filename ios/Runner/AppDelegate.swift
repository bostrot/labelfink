import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var printing = UIBackgroundTaskIdentifier.invalid

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Labelfink") else { return }
    LabelFiles.shared.attach(registrar.messenger())
    // The other end is lib/printer/screen_light.dart.
    FlutterMethodChannel(name: "labelfink/screen", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        guard call.method == "keepOn", let on = call.arguments as? Bool else {
          return result(FlutterMethodNotImplemented)
        }
        UIApplication.shared.isIdleTimerDisabled = on
        result(nil)
      }
    // The other end is lib/printer/ios_device.dart.
    let channel = FlutterMethodChannel(name: "labelfink/ios", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "model":
        result(Self.model)
      case "beginPrinting":
        self?.beginPrinting()
        result(nil)
      case "endPrinting":
        self?.endPrinting()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Asks iOS for about 30 seconds after the app goes out of sight, so a
  /// label on its way is not cut in half.
  private func beginPrinting() {
    guard printing == .invalid else { return }
    printing = UIApplication.shared.beginBackgroundTask(withName: "print") { [weak self] in
      self?.endPrinting()
    }
  }

  private func endPrinting() {
    guard printing != .invalid else { return }
    UIApplication.shared.endBackgroundTask(printing)
    printing = .invalid
  }

  /// For example `iPhone17,1`.
  private static var model: String {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: &info.machine) { bytes in
      String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
  }
}
