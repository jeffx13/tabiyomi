import UIKit
import Flutter
import os

/// iOS 26 drops NSLog outside Xcode, and Logger hides values unless public
let nativeLog = Logger(subsystem: "app.tabiyomi", category: "native")

enum Signing {
  static let signedAsOtherApp: String? = {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
          let data = try? Data(contentsOf: url),
          let text = String(data: data, encoding: .isoLatin1),
          let start = text.range(of: "<?xml"),
          let end = text.range(of: "</plist>", range: start.upperBound..<text.endIndex),
          let xml = text[start.lowerBound..<end.upperBound].data(using: .isoLatin1),
          let profile = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
          let entitlements = profile["Entitlements"] as? [String: Any],
          let appId = entitlements["application-identifier"] as? String,
          let dot = appId.firstIndex(of: "."),
          let bundleId = Bundle.main.bundleIdentifier
    else { return nil }
    let signed = String(appId[appId.index(after: dot)...])
    if signed == bundleId || signed == "*" { return nil }
    if signed.hasSuffix(".*") && bundleId.hasPrefix(signed.dropLast()) { return nil }
    return signed
  }()
}

extension UIApplication {
  var foremostWindow: UIWindow? {
    return connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)
  }

  var foremostController: UIViewController? {
    var front = foremostWindow?.rootViewController
    while let shown = front?.presentedViewController, !shown.isBeingDismissed {
      front = shown
    }
    return front
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var cast: Cast?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    NewChapters.shared.register()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    nativeLog.notice("[Signing] \(Bundle.main.bundleIdentifier ?? "", privacy: .public) signed as \(Signing.signedAsOtherApp ?? "itself", privacy: .public)")
    let messenger = engineBridge.applicationRegistrar.messenger()
    NewChapters.shared.attach(messenger)
    ContinuedWork.shared.attach(messenger)
    cast = Cast(registrar: engineBridge.applicationRegistrar)

    TorrentServer.attach(messenger)
    BackgroundTime.shared.attach(messenger)
    VolumeKeys.shared.attach(messenger)
    ScreenBrightness.shared.attach(messenger)
    PhoneOrientation.shared.attach(messenger)
    NowPlaying.shared.attach(messenger)
    SavedPhotos.attach(messenger)
    OpenedFiles.attach(messenger)
    IconMenu.attach(messenger)
    AppIcon.attach(messenger)
    Lookup.attach(messenger)
    LocalDirectories.shared.attach(messenger)
    PictureText.attach(messenger)
    HeardTextChannel.shared.attach(messenger)
  }
}

