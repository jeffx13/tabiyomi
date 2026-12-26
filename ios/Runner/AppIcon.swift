import Flutter
import UIKit

enum AppIcon {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    let appIcon = FlutterMethodChannel(
      name: "com.kodjodevf.mangayomi.app_icon",
      binaryMessenger: messenger
    )
    appIcon.setMethodCallHandler({ (call: FlutterMethodCall, result: @escaping FlutterResult) in
      switch call.method {
      case "get":
        let name = UIApplication.shared.alternateIconName
        result(name.map { String($0.dropFirst("AppIcon-".count)) } ?? "blue")
      case "set":
        guard let color = call.arguments as? String else {
          result(FlutterError(code: "arguments", message: "no color", details: nil))
          return
        }
        UIApplication.shared.setAlternateIconName(color == "blue" ? nil : "AppIcon-\(color)") { error in
          DispatchQueue.main.async {
            if let error {
              result(FlutterError(code: "icon", message: error.localizedDescription, details: nil))
            } else {
              result(nil)
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    })
  }
}
