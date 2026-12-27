import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  /// There from the start and independent of any window, as a car or the widget may start the app without one.
  private(set) lazy var engine = FlutterEngine(name: "aura")

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    engine.run()
    GeneratedPluginRegistrant.register(with: engine)
    let messenger = engine.binaryMessenger
    OpenedFiles.shared.connect(messenger)
    HiddenPreview.shared.connect(messenger)
    ScreenControl.shared.connect(messenger)
    MusicFolders.shared.connect(messenger)
    PlayerWidget.shared.connect(messenger)
    CarLibrary.shared.connect(messenger)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    PlayerWidget.shared.stop()
    super.applicationWillTerminate(application)
  }
}
