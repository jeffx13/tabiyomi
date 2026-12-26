import Flutter
import Foundation
import Libmtorrentserver

enum TorrentServer {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    let torrentQueue = DispatchQueue(label: "com.kodjodevf.mangayomi.libmtorrentserver", qos: .userInitiated)
    let mChannel = FlutterMethodChannel(
      name: "com.kodjodevf.mangayomi.libmtorrentserver",
      binaryMessenger: messenger
    )
    mChannel.setMethodCallHandler({
      (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
      switch call.method {
      case "start":
        let args = call.arguments as? Dictionary<String, Any>
        let config = args?["config"] as? String
        torrentQueue.async {
          var error: NSError?
          var port = 0
          let started = LibmtorrentserverStart(config, &port, &error)
          let message = error?.localizedDescription ?? "start failed"
          DispatchQueue.main.async {
            if started {
              result(port)
            } else {
              result(FlutterError(code: "ERROR", message: message, details: nil))
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    })
  }
}
