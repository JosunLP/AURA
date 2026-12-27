import Flutter
import UIKit

/// Hands files that other apps want to have played to Dart.
final class OpenedFiles {
  static let shared = OpenedFiles()

  private let worker = DispatchQueue(label: "app.aura.opened", qos: .userInitiated)
  private var channel: FlutterMethodChannel?
  private var waiting: (url: URL, inPlace: Bool)?

  /// The file AURA has been allowed to read last. Only used by the worker.
  private var current: URL?

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.aura/opened", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      guard call.method == "take" else { return result(FlutterMethodNotImplemented) }
      guard let self, let file = self.waiting else { return result(nil) }
      self.waiting = nil
      self.worker.async {
        let path = self.prepare(file.url, inPlace: file.inPlace).path
        DispatchQueue.main.async { result(["path": path]) }
      }
    }
  }

  func offer(_ contexts: Set<UIOpenURLContext>) {
    guard let context = contexts.first(where: { $0.url.isFileURL }) else { return }
    waiting = (context.url, context.options.openInPlace)
    channel?.invokeMethod("arrived", arguments: nil)
  }

  /// Returns where the file can be read. If it cannot, the player will notice and say so.
  private func prepare(_ url: URL, inPlace: Bool) -> URL {
    current?.stopAccessingSecurityScopedResource()
    current = nil
    let files = FileManager.default
    let copies = files.temporaryDirectory.appendingPathComponent("opened")
    try? files.removeItem(at: copies)
    if !inPlace && isInInbox(url) {
      // The system has put a copy among the music, where it would stay forever.
      let copy = copies.appendingPathComponent(url.lastPathComponent)
      do {
        try files.createDirectory(at: copies, withIntermediateDirectories: true)
        try files.moveItem(at: url, to: copy)
        return copy
      } catch {
        return url
      }
    }
    if url.startAccessingSecurityScopedResource() { current = url }
    // Waits until a file from a cloud has been loaded.
    var readable = url
    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: nil) { readable = $0 }
    return readable
  }

  /// Anything else is the only copy, whatever the system says about it, and has to stay where it is.
  private func isInInbox(_ url: URL) -> Bool {
    guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
      return false
    }
    let inbox = documents.appendingPathComponent("Inbox").resolvingSymlinksInPath().path
    return url.deletingLastPathComponent().resolvingSymlinksInPath().path == inbox
  }
}
