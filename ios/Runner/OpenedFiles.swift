import Flutter
import UIKit
import UniformTypeIdentifiers
import os

/// In-place opening is off: UIKit drops it silently under another App ID
enum OpenedFiles {
  static var channel: FlutterMethodChannel?
  static var pending: [[String: String]] = []

  static func attach(_ messenger: FlutterBinaryMessenger) {
    let openedFiles = FlutterMethodChannel(
      name: "com.kodjodevf.mangayomi.opened_files",
      binaryMessenger: messenger
    )
    openedFiles.setMethodCallHandler({ (call: FlutterMethodCall, result: @escaping FlutterResult) in
      if call.method == "take" {
        result(pending)
        pending.removeAll()
      } else if call.method == "pick", let args = call.arguments as? [String: Any] {
        pick(
          extensions: args["extensions"] as? [String] ?? [],
          inPlace: args["inPlace"] as? [String] ?? [],
          result: result
        )
      } else {
        result(FlutterMethodNotImplemented)
      }
    })
    channel = openedFiles
  }

  private static var picker: Picker?
  private static var held: [URL] = []

  private static let taken = folder("Opened"), played = folder("Played")

  private static func folder(_ name: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
  }

  private static func pick(extensions: [String], inPlace: [String], result: @escaping FlutterResult) {
    var presenter = UIApplication.shared.foremostWindow?.rootViewController
    while let shown = presenter?.presentedViewController, !shown.isBeingDismissed {
      presenter = shown
    }
    guard let presenter else {
      result([])
      return
    }
    let types = extensions.compactMap { UTType(filenameExtension: $0) }
    // Under another App ID in-place Open does nothing, so take a copy
    let copied = Signing.signedAsOtherApp != nil
    let controller = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: copied)
    controller.allowsMultipleSelection = true
    picker?.done([])
    let delegate = Picker { urls in
      picker = nil
      if urls.isEmpty {
        result([])
        return
      }
      held.forEach { $0.stopAccessingSecurityScopedResource() }
      held = []
      let described = urls.map { url -> (URL, Bool, Bool) in
        let video = inPlace.contains(url.pathExtension.lowercased())
        let scoped = url.startAccessingSecurityScopedResource()
        if video && scoped && !copied { held.append(url) }
        return (url, video, scoped)
      }
      DispatchQueue.global(qos: .userInitiated).async {
        try? FileManager.default.removeItem(at: played)
        var results: [[String: String]] = []
        for (url, video, scoped) in described {
          let stays = video && !copied
          results.append(stays ? reach(url) : copyIn(url, into: video ? played : taken))
          if scoped && !stays { url.stopAccessingSecurityScopedResource() }
          if copied { try? FileManager.default.removeItem(at: url) }
        }
        DispatchQueue.main.async { result(results) }
      }
    }
    picker = delegate
    controller.delegate = delegate
    controller.presentationController?.delegate = delegate
    presenter.present(controller, animated: true)
  }

  private static func reach(_ url: URL) -> [String: String] {
    let name = url.lastPathComponent
    var path: String?
    var refused: NSError?
    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &refused) { readable in
      path = readable.path
    }
    guard let path else {
      return ["name": name, "error": refused?.localizedDescription ?? ""]
    }
    let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber
    return ["name": name, "path": path, "size": size?.stringValue ?? "0"]
  }

  static func take(_ contexts: Set<UIOpenURLContext>) {
    take(contexts.map { (url: $0.url, inPlace: $0.options.openInPlace) })
  }

  static func take(_ opened: [(url: URL, inPlace: Bool)]) {
    let files = opened.filter { $0.url.isFileURL }
    guard !files.isEmpty else { return }
    let accessed = files.map { $0.url.startAccessingSecurityScopedResource() }
    let described = files.map { "\($0.url.path) inPlace=\($0.inPlace)" }.joined(separator: ", ")
    nativeLog.notice("[OpenedFiles] opened \(described, privacy: .public)")
    DispatchQueue.global(qos: .userInitiated).async {
      var results: [[String: String]] = []
      for (file, scoped) in zip(files, accessed) {
        results.append(copyIn(file.url, into: taken))
        if scoped { file.url.stopAccessingSecurityScopedResource() }
        if !file.inPlace {
          try? FileManager.default.removeItem(at: file.url)
        }
      }
      DispatchQueue.main.async {
        pending.append(contentsOf: results)
        channel?.invokeMethod("opened", arguments: nil)
      }
    }
  }

  /// Asking writers to save first fails for files opened from Files
  private static func copyIn(_ url: URL, into folder: URL) -> [String: String] {
    let name = url.lastPathComponent
    let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let target = dir.appendingPathComponent(name)
    var failure: Error?
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      var refused: NSError?
      NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &refused) { readable in
        do {
          try FileManager.default.copyItem(at: readable, to: target)
        } catch {
          failure = error
        }
      }
      if let refused {
        nativeLog.error("[OpenedFiles] coordination refused name=\(name, privacy: .public) error=\(refused.localizedDescription, privacy: .public)")
        try FileManager.default.copyItem(at: url, to: target)
      }
    } catch {
      failure = error
    }
    if let failure {
      nativeLog.error("[OpenedFiles] copy failed name=\(name, privacy: .public) error=\(String(describing: failure), privacy: .public)")
      return ["name": name, "error": failure.localizedDescription]
    }
    return ["name": name, "path": target.path]
  }
}

private final class Picker: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private var answer: (([URL]) -> Void)?

  init(_ answer: @escaping ([URL]) -> Void) {
    self.answer = answer
  }

  func done(_ urls: [URL]) {
    let answer = self.answer
    self.answer = nil
    answer?(urls)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    done(urls)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    done([])
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    done([])
  }
}
