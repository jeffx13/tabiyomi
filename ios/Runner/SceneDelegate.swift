import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    OpenedFiles.take(connectionOptions.urlContexts)
    IconMenu.follow(connectionOptions.shortcutItem)
    #if targetEnvironment(simulator)
    let environment = ProcessInfo.processInfo.environment
    if let path = environment["MANGAYOMI_OPEN_FILE"] {
      OpenedFiles.take([(url: URL(fileURLWithPath: path), inPlace: true)])
    }
    if environment["MANGAYOMI_ICON_MENU"] != nil {
      IconMenu.follow(UIApplication.shared.shortcutItems?.first)
    }
    #endif
  }

  override func windowScene(
    _ windowScene: UIWindowScene,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    IconMenu.follow(shortcutItem)
    completionHandler(true)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    OpenedFiles.take(URLContexts)
    let links = URLContexts.filter { !$0.url.isFileURL }
    if !links.isEmpty {
      super.scene(scene, openURLContexts: links)
    }
  }
}
