import Flutter
import Photos
import os

enum SavedPhotos {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    let photos = FlutterMethodChannel(
      name: "com.kodjodevf.mangayomi.photos",
      binaryMessenger: messenger
    )
    photos.setMethodCallHandler({ (call: FlutterMethodCall, result: @escaping FlutterResult) in
      guard call.method == "save", let bytes = call.arguments as? FlutterStandardTypedData else {
        result(FlutterMethodNotImplemented)
        return
      }
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
          DispatchQueue.main.async { result("denied") }
          return
        }
        PHPhotoLibrary.shared().performChanges({
          PHAssetCreationRequest.forAsset().addResource(with: .photo, data: bytes.data, options: nil)
        }) { ok, error in
          if let error { nativeLog.error("[photos] save failed: \(error.localizedDescription, privacy: .public)") }
          DispatchQueue.main.async { result(ok ? "saved" : "failed") }
        }
      }
    })
  }
}
