import Flutter
import UIKit
import WidgetKit

/// Keeps the widget up to date, and passes on what is pressed there.
@MainActor
final class PlayerWidget {
  static let shared = PlayerWidget()

  private var channel: FlutterMethodChannel?

  /// Dart has reported something, so it listens as well.
  private var isReady = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.aura/widget", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      if call.method == "show", let state = call.arguments as? [String: Any?] {
        self?.show(state)
      }
      result(nil)
    }
  }

  @available(iOS 16.0, *)
  func run(_ command: PlayerCommand) async {
    if !isReady {
      await withCheckedContinuation { waiting.append($0) }
    }
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      channel?.invokeMethod(command.rawValue, arguments: nil) { _ in done.resume() }
    }
  }

  private func show(_ arguments: [String: Any?]) {
    var state = PlayerState()
    state.title = arguments["title"] as? String
    state.artist = arguments["artist"] as? String
    state.playing = arguments["playing"] as? Bool ?? false
    state.spoken = arguments["spoken"] as? Bool ?? false
    if let target = PlayerState.cover {
      try? FileManager.default.removeItem(at: target)
      if let path = arguments["cover"] as? String, let image = small(path) {
        state.hasCover = (try? image.write(to: target, options: .atomic)) != nil
      }
    }
    state.save()
    WidgetCenter.shared.reloadTimelines(ofKind: PlayerState.widget)
    isReady = true
    waiting.forEach { $0.resume() }
    waiting.removeAll()
  }

  /// Without the app nothing plays any more.
  func stop() {
    var state = PlayerState.load()
    guard state.playing else { return }
    state.playing = false
    state.save()
    WidgetCenter.shared.reloadTimelines(ofKind: PlayerState.widget)
  }

  /// Widgets may not use much memory.
  private func small(_ path: String) -> Data? {
    let size = CGSize(width: 256, height: 256)
    return UIImage(contentsOfFile: path)?.preparingThumbnail(of: size)?.jpegData(compressionQuality: 0.85)
  }
}
