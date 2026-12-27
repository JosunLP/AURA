import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    OpenedFiles.shared.offer(connectionOptions.urlContexts)
  }

  override func sceneWillResignActive(_ scene: UIScene) {
    super.sceneWillResignActive(scene)
    HiddenPreview.shared.cover(window)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    HiddenPreview.shared.uncover()
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    OpenedFiles.shared.offer(URLContexts)
  }
}

/// Covers the app while it is not in use, because the system takes a picture of it for the app switcher then.
final class HiddenPreview {
  static let shared = HiddenPreview()

  private var channel: FlutterMethodChannel?
  private var wanted = false
  private var curtain: UIView?

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.aura/privacy", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      self?.wanted = call.arguments as? Bool ?? false
      result(nil)
    }
  }

  func cover(_ window: UIWindow?) {
    guard wanted, curtain == nil, let window else { return }
    let view = UIView(frame: window.bounds)
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.backgroundColor = .systemBackground
    window.addSubview(view)
    curtain = view
  }

  func uncover() {
    curtain?.removeFromSuperview()
    curtain = nil
  }
}
