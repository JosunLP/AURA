import Flutter
import UIKit
import UniformTypeIdentifiers

/// Folders outside of the app that somebody has added, such as one on a USB stick. The system remembers the
/// permission in a bookmark.
@MainActor
final class MusicFolders: NSObject, UIDocumentPickerDelegate {
  static let shared = MusicFolders()

  private static let key = "musicFolders"

  private var open: [String: URL] = [:]
  private var picking: FlutterResult?

  func connect(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.aura/folders", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self else { return result(nil) }
        switch call.method {
        case "list": result(self.list())
        case "add": self.pick(result)
        case "remove":
          let id = call.arguments as? String ?? ""
          self.open.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
          self.stored = self.stored.filter { $0["id"] as? String != id }
          result(self.list())
        default: result(FlutterMethodNotImplemented)
        }
      }
  }

  private var stored: [[String: Any]] {
    get { UserDefaults.standard.array(forKey: Self.key) as? [[String: Any]] ?? [] }
    set { UserDefaults.standard.set(newValue, forKey: Self.key) }
  }

  /// Without a path where a folder cannot be reached now, as when the stick has been pulled out.
  private func list() -> [[String: Any]] {
    var folders = stored
    var result: [[String: Any]] = []
    for (index, folder) in folders.enumerated() {
      guard let id = folder["id"] as? String, let name = folder["name"] as? String,
        let bookmark = folder["bookmark"] as? Data
      else { continue }
      var entry: [String: Any] = ["id": id, "name": name]
      if let url = open[id], (try? url.checkResourceIsReachable()) == true {
        entry["path"] = url.path
      } else {
        open.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
        var isStale = false
        if let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale),
          url.startAccessingSecurityScopedResource()
        {
          open[id] = url
          entry["path"] = url.path
          if isStale, let fresh = try? url.bookmarkData() { folders[index]["bookmark"] = fresh }
        }
      }
      result.append(entry)
    }
    stored = folders
    return result
  }

  private func pick(_ result: @escaping FlutterResult) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    guard picking == nil, let root = scene?.windows.first?.rootViewController else { return result(nil) }
    picking = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.delegate = self
    root.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    picking?(nil)
    picking = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer {
      picking?(list())
      picking = nil
    }
    guard let url = urls.first, !isKnown(url) else { return }
    let mayRead = url.startAccessingSecurityScopedResource()
    guard let bookmark = try? url.bookmarkData() else {
      if mayRead { url.stopAccessingSecurityScopedResource() }
      return
    }
    let id = String(UUID().uuidString.prefix(8)).lowercased()
    stored.append(["id": id, "name": url.lastPathComponent, "bookmark": bookmark])
    if mayRead { open[id] = url }
  }

  /// A folder within one the library already has would list everything twice.
  private func isKnown(_ url: URL) -> Bool {
    let path = url.resolvingSymlinksInPath().path + "/"
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
    return (documents + Array(open.values)).contains {
      path.hasPrefix($0.resolvingSymlinksInPath().path + "/")
    }
  }
}
