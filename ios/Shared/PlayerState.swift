import AppIntents
import Foundation

/// What the app tells the widget. Both can read the folder of their group.
struct PlayerState: Codable {
  var title: String?
  var artist: String?
  var playing = false
  /// Audiobooks and podcasts jump some seconds instead of to another file.
  var spoken = false
  var hasCover = false

  static let widget = "AuraPlayer"

  private static var folder: URL? {
    // AltStore and SideStore give the group another name when they sign the app, and leave it here.
    let renamed = (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String])?.first
    return FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: renamed ?? "group.app.aura.player"
    )
  }
  private static var file: URL? { folder?.appendingPathComponent("player.json") }
  static var cover: URL? { folder?.appendingPathComponent("cover.jpg") }

  static func load() -> PlayerState {
    guard let file, let data = try? Data(contentsOf: file) else { return PlayerState() }
    return (try? JSONDecoder().decode(PlayerState.self, from: data)) ?? PlayerState()
  }

  func save() {
    guard let file = Self.file, let data = try? JSONEncoder().encode(self) else { return }
    try? data.write(to: file, options: .atomic)
  }
}

@available(iOS 16.0, *)
enum PlayerCommand: String, AppEnum {
  case play, pause, previous, next, back, forward

  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Command"
  static let caseDisplayRepresentations: [PlayerCommand: DisplayRepresentation] = [
    .play: "Play",
    .pause: "Pause",
    .previous: "Previous",
    .next: "Next",
    .back: "Back 15 seconds",
    .forward: "Forward 30 seconds",
  ]
}

/// A button of the widget. The system runs it within the app, and starts that if need be.
@available(iOS 17.0, *)
struct PlayerIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Control AURA"
  static let isDiscoverable = false

  @Parameter(title: "Command")
  var command: PlayerCommand

  init() {}

  init(_ command: PlayerCommand) {
    self.command = command
  }

  func perform() async throws -> some IntentResult {
    #if !AURA_WIDGET
      await PlayerWidget.shared.run(command)
    #endif
    return .result()
  }
}
