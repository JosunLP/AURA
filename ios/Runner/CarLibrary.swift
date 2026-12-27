import CarPlay
import Flutter

/// Shows the library in a car. What is in it comes from `car_library.dart`, as for Android Auto.
@MainActor
final class CarLibrary {
  static let shared = CarLibrary()

  private var channel: FlutterMethodChannel?

  /// Dart says so once it can be asked.
  private var isReady = false
  private weak var car: CPInterfaceController?

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.aura/car", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "ready":
        self?.isReady = true
        self?.showRoot()
      case "changed": self?.showRoot()
      default: break
      }
      result(nil)
    }
  }

  func connect(_ car: CPInterfaceController) {
    self.car = car
    showRoot()
  }

  func disconnect() {
    car = nil
  }

  private func children(_ id: String, _ use: @escaping ([[String: Any]]) -> Void) {
    channel?.invokeMethod("children", arguments: id) { use($0 as? [[String: Any]] ?? []) }
  }

  private func showRoot() {
    // Whoever is somewhere in the lists is not thrown out of them.
    guard isReady, let car, car.templates.count <= 1 else { return }
    children("root") { [weak self] tabs in
      guard let self else { return }
      let symbols = ["mixes": "shuffle", "playlists": "music.note.list", "library": "music.note.house", "spoken": "book"]
      let lists = tabs.prefix(CPTabBarTemplate.maximumTabCount).map { tab -> CPListTemplate in
        let id = tab["id"] as? String ?? ""
        let list = CPListTemplate(title: tab["title"] as? String, sections: [])
        list.tabTitle = tab["title"] as? String
        list.tabImage = UIImage(systemName: symbols[id] ?? "music.note")
        self.fill(list, id)
        return list
      }
      car.setRootTemplate(CPTabBarTemplate(templates: Array(lists)), animated: false, completion: nil)
    }
  }

  private func fill(_ list: CPListTemplate, _ id: String) {
    children(id) { [weak self] entries in
      guard let self else { return }
      let items = entries.prefix(Int(CPListTemplate.maximumItemCount)).map { entry -> CPListItem in
        let id = entry["id"] as? String ?? ""
        let title = entry["title"] as? String ?? ""
        let isFolder = entry["folder"] as? Bool ?? false
        let item = CPListItem(
          text: title,
          detailText: entry["subtitle"] as? String,
          image: UIImage(systemName: isFolder ? "folder" : "music.note"),
          accessoryImage: nil,
          accessoryType: isFolder ? .disclosureIndicator : .none
        )
        item.handler = { [weak self] _, done in
          if isFolder {
            self?.open(id, title, done)
          } else {
            self?.play(id, done)
          }
        }
        return item
      }
      list.updateSections([CPListSection(items: Array(items))])
      self.loadCovers(Array(zip(items, entries)))
    }
  }

  /// One after another, as nobody sees more than a few at once.
  private func loadCovers(_ rest: [(CPListItem, [String: Any])]) {
    guard car != nil, let (item, entry) = rest.first else { return }
    channel?.invokeMethod("cover", arguments: entry["id"]) { [weak self] answer in
      if let data = (answer as? FlutterStandardTypedData)?.data {
        item.setImage(UIImage(data: data)?.preparingThumbnail(of: CPListItem.maximumImageSize))
      }
      self?.loadCovers(Array(rest.dropFirst()))
    }
  }

  private func open(_ id: String, _ title: String, _ done: @escaping () -> Void) {
    let list = CPListTemplate(title: title, sections: [])
    fill(list, id)
    guard let car else { return done() }
    car.pushTemplate(list, animated: true) { _, _ in done() }
  }

  private func play(_ id: String, _ done: @escaping () -> Void) {
    channel?.invokeMethod("play", arguments: id) { [weak self] _ in
      done()
      guard let car = self?.car, car.topTemplate != CPNowPlayingTemplate.shared else { return }
      car.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }
  }
}

final class CarSceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didConnect interfaceController: CPInterfaceController
  ) {
    CarLibrary.shared.connect(interfaceController)
  }

  func templateApplicationScene(
    _ templateApplicationScene: CPTemplateApplicationScene,
    didDisconnectInterfaceController interfaceController: CPInterfaceController
  ) {
    CarLibrary.shared.disconnect()
  }
}
