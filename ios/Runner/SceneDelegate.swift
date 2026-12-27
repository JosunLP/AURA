import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene, let app = UIApplication.shared.delegate as? AppDelegate else {
      return
    }
    registerSceneLifeCycle(with: app.engine)
    // The one of an earlier window would keep the engine to itself.
    app.engine.viewController = nil
    window = UIWindow(windowScene: windowScene)
    window?.rootViewController = FlutterViewController(engine: app.engine, nibName: nil, bundle: nil)
    window?.makeKeyAndVisible()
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

/// The brightness of the screen. iOS cannot show a video of this player in a small window.
final class ScreenControl {
  static let shared = ScreenControl()

  private var channel: FlutterMethodChannel?

  /// To be restored when the video is left.
  private var original: CGFloat?

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.aura/screen", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "canFloat": result(false)
      case "float": result(nil)
      case "brightness": result(Double(UIScreen.main.brightness))
      case "setBrightness":
        self?.setBrightness((call.arguments as? Double).map { CGFloat($0) })
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setBrightness(_ value: CGFloat?) {
    if let value {
      if original == nil { original = UIScreen.main.brightness }
      UIScreen.main.brightness = value
    } else if let original {
      UIScreen.main.brightness = original
      self.original = nil
    }
  }
}
