import Flutter
import UIKit

/// Saves a file where the user wants it, and takes files that other apps open
/// with this one. The other end is lib/features/saved/label_files.dart; on
/// Android LabelFiles.kt does the same.
final class LabelFiles: NSObject, UIDocumentPickerDelegate {
  static let shared = LabelFiles()

  private var channel: FlutterMethodChannel?
  private var saving: FlutterResult?

  /// Files to open are copied here; Dart deletes each after reading. Nil
  /// stands for one that could not be read.
  private var arrived: [URL?] = []
  private let worker = DispatchQueue(label: "labelfink.files")

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "labelfink/files", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    self.channel = channel
    // The app was started by opening a file.
    if !arrived.isEmpty { channel.invokeMethod("arrived", arguments: nil) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "save":
      guard let path = (call.arguments as? [String: Any])?["path"] as? String else {
        return result(FlutterError(code: "arguments", message: nil, details: nil))
      }
      save(URL(fileURLWithPath: path), result)
    case "take":
      // One after the other; null when there is none.
      if arrived.isEmpty { return result(nil) }
      if let file = arrived.removeFirst() {
        result(file.path)
      } else {
        result(FlutterError(code: "unreadable", message: nil, details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func save(_ file: URL, _ result: @escaping FlutterResult) {
    guard saving == nil else {
      return result(FlutterError(code: "busy", message: nil, details: nil))
    }
    guard let screen = Self.topScreen else {
      return result(FlutterError(code: "unsupported", message: nil, details: nil))
    }
    saving = result
    let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    picker.delegate = self
    screen.present(picker, animated: true)
  }

  func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
    finish(false)
  }

  private func finish(_ saved: Bool) {
    saving?(saved)
    saving = nil
  }

  /// Another app opens a file with this one. iOS puts a copy into the inbox of
  /// this app, where it would stay for ever.
  func open(_ source: URL) {
    worker.async {
      let manager = FileManager.default
      let folder = manager.temporaryDirectory.appendingPathComponent("opened")
      let copy = folder.appendingPathComponent(UUID().uuidString)
      let scoped = source.startAccessingSecurityScopedResource()
      defer { if scoped { source.stopAccessingSecurityScopedResource() } }
      var file: URL?
      do {
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try manager.copyItem(at: source, to: copy)
        file = copy
      } catch {
        file = nil
      }
      if source.deletingLastPathComponent().lastPathComponent == "Inbox" {
        try? manager.removeItem(at: source)
      }
      DispatchQueue.main.async {
        self.arrived.append(file)
        self.channel?.invokeMethod("arrived", arguments: nil)
      }
    }
  }

  private static var topScreen: UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }
}
