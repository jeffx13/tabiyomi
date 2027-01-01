import Flutter
import UIKit
import UniformTypeIdentifiers
import os

final class LocalDirectories: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  static let shared = LocalDirectories()

  private let localDirectoryBookmarksKey =
    "com.kodjodevf.mangayomi.local_directory_bookmarks"
  private var localDirectoryPickerResult: FlutterResult?
  private weak var localDirectoryPickerController: UIDocumentPickerViewController?
  private var activeSecurityScopedUrls: [String: URL] = [:]

  func attach(_ messenger: FlutterBinaryMessenger) {
    let localDirectoryChannel = FlutterMethodChannel(
      name: "com.kodjodevf.mangayomi.local_directory_access",
      binaryMessenger: messenger
    )
    localDirectoryChannel.setMethodCallHandler({
      [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
      switch call.method {
      case "pickDirectory":
        self?.pickLocalDirectory(result: result)
      case "listDirectory":
        guard let args = call.arguments as? Dictionary<String, Any>,
              let path = args["path"] as? String else {
          result(FlutterError(code: "invalid_args", message: "Missing path", details: nil))
          return
        }
        guard let self else {
          result([])
          return
        }
        self.listLocalDirectory(path: path, result: result)
      case "ensureDownloaded":
        guard let args = call.arguments as? Dictionary<String, Any>,
              let path = args["path"] as? String else {
          result(false)
          return
        }
        self?.ensureDownloaded(path: path, result: result)
      case "cancelDownload":
        if let args = call.arguments as? Dictionary<String, Any>,
           let path = args["path"] as? String {
          self?.cancelDownload(path: path)
        }
        result(nil)
      case "fileSize":
        guard let args = call.arguments as? Dictionary<String, Any>,
              let path = args["path"] as? String else {
          result(nil)
          return
        }
        result(self?.localFileSize(path: path))
      case "resolvedPath":
        guard let args = call.arguments as? Dictionary<String, Any>,
              let path = args["path"] as? String else {
          result(nil)
          return
        }
        result(self?.resolvedLocalPath(path: path))
      case "releaseDirectory":
        guard let args = call.arguments as? Dictionary<String, Any>,
              let path = args["path"] as? String else {
          result(nil)
          return
        }
        self?.releaseLocalDirectory(path: path, keeping: args["keeping"] as? [String] ?? [])
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    })
  }

  private func pickLocalDirectory(result: @escaping FlutterResult) {
    if let signed = Signing.signedAsOtherApp {
      let bundleId = Bundle.main.bundleIdentifier ?? ""
      nativeLog.notice("[LocalDirectoryAccess] no picker: signed as \(signed, privacy: .public), not \(bundleId, privacy: .public)")
      result(FlutterError(
        code: "signed_as_other_app",
        message: "Signed as \(signed), not \(bundleId)",
        details: ["signed": signed, "bundle": bundleId]
      ))
      return
    }
    if localDirectoryPickerResult != nil {
      result(FlutterError(code: "multiple_request", message: "A directory picker is already open", details: nil))
      return
    }

    localDirectoryPickerResult = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.folder], asCopy: false)
    picker.allowsMultipleSelection = false
    picker.delegate = self
    picker.presentationController?.delegate = self
    localDirectoryPickerController = picker
    guard let presenter = UIApplication.shared.foremostController else {
      localDirectoryPickerResult = nil
      localDirectoryPickerController = nil
      result(FlutterError(
        code: "presentation_failed",
        message: "No active iOS window is available",
        details: nil
      ))
      return
    }
    nativeLog.notice("[LocalDirectoryAccess] picker shown over \(String(describing: type(of: presenter)), privacy: .public)")
    presenter.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let picked = urls.map(\.path).joined(separator: ", ")
    nativeLog.notice("[LocalDirectoryAccess] picked \(picked, privacy: .public)")
    guard controller === localDirectoryPickerController else { return }
    defer {
      localDirectoryPickerController = nil
      localDirectoryPickerResult = nil
    }
    guard let result = localDirectoryPickerResult,
          let url = urls.first else {
      localDirectoryPickerResult?(nil)
      return
    }
    result(registerSecurityScopedDirectory(url: url))
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    nativeLog.notice("[LocalDirectoryAccess] picker cancelled")
    guard controller === localDirectoryPickerController else { return }
    localDirectoryPickerResult?(nil)
    localDirectoryPickerController = nil
    localDirectoryPickerResult = nil
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    nativeLog.notice("[LocalDirectoryAccess] picker swiped away")
    localDirectoryPickerResult?(nil)
    localDirectoryPickerController = nil
    localDirectoryPickerResult = nil
  }

  private func registerSecurityScopedDirectory(url: URL) -> Any {
    let accessed = url.startAccessingSecurityScopedResource()
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
          isDirectory.boolValue else {
      if accessed {
        url.stopAccessingSecurityScopedResource()
      }
      return FlutterError(code: "not_directory", message: "The selected item is not a directory", details: url.path)
    }

    if !accessed {
      nativeLog.error("[LocalDirectoryAccess] selected directory did not grant security scope path=\(url.path, privacy: .public)")
    }

    if let failure = keep(url, accessed: accessed) {
      return failure
    }
    return url.path
  }

  func keep(file url: URL, accessed: Bool) {
    _ = keep(url, accessed: accessed)
  }

  private func keep(_ url: URL, accessed: Bool) -> FlutterError? {
    let key = Self.canonicalPath(url.path)
    do {
      let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
      var bookmarks = localDirectoryBookmarks()
      bookmarks[key] = bookmark
      UserDefaults.standard.set(bookmarks, forKey: localDirectoryBookmarksKey)
    } catch {
      nativeLog.error("[LocalDirectoryAccess] bookmark save failed path=\(url.path, privacy: .public) error=\(Self.describe(error), privacy: .public)")
      if accessed { url.stopAccessingSecurityScopedResource() }
      return FlutterError(code: "bookmark_failed", message: error.localizedDescription, details: url.path)
    }
    if let held = activeSecurityScopedUrls[key] {
      // Stop the old access, each start needs exactly one stop
      if accessed {
        for (alias, kept) in activeSecurityScopedUrls where kept == held {
          activeSecurityScopedUrls[alias] = url
        }
        held.stopAccessingSecurityScopedResource()
      }
    } else {
      activeSecurityScopedUrls[key] = url
    }
    return nil
  }

  private func listLocalDirectory(path: String, result: @escaping FlutterResult) {
    let access = securityScopedUrl(for: path)
    if access.bookmarkLost {
      result(FlutterError(code: "list_failed", message: "The folder's access was lost", details: path))
      return
    }
    let url = access.url
    DispatchQueue.global(qos: .userInitiated).async {
      let reply = Self.listEntries(path: path, url: url, keepAccessing: access.keepAccessing)
      DispatchQueue.main.async { result(reply) }
    }
  }

  private static func listEntries(path: String, url: URL, keepAccessing: Bool) -> Any {
    // Picked folders stay open, starting access again leaks a grant
    let accessed = !keepAccessing && url.startAccessingSecurityScopedResource()
    defer {
      if accessed { url.stopAccessingSecurityScopedResource() }
    }

    do {
      let keys: [URLResourceKey] = [
        .isDirectoryKey, .isRegularFileKey, .ubiquitousItemDownloadingStatusKey,
      ]
      let children = try FileManager.default.contentsOfDirectory(
        at: url,
        includingPropertiesForKeys: keys,
        options: []
      )
      let base = (canonicalPath(url.path) == canonicalPath(path) ? path : url.path) as NSString
      let entries: [[String: String]] = children.map { child in
        // iCloud lists a file not downloaded as .Name.ext.icloud
        let name = child.lastPathComponent
        if name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > 8 {
          let real = String(name.dropFirst().dropLast(".icloud".count))
          return [
            "path": base.appendingPathComponent(real),
            "type": "file",
            "downloaded": "no",
          ]
        }
        var type = "other"
        var downloaded = "yes"
        if let values = try? child.resourceValues(forKeys: Set(keys)) {
          if values.isDirectory == true {
            type = "directory"
          } else if values.isRegularFile == true {
            type = "file"
          }
          if values.ubiquitousItemDownloadingStatus == .notDownloaded {
            downloaded = "no"
          }
        }
        return ["path": base.appendingPathComponent(name), "type": type, "downloaded": downloaded]
      }
      return entries
    } catch {
      nativeLog.error("[LocalDirectoryAccess] list failed path=\(path, privacy: .public) resolved=\(url.path, privacy: .public) scoped=\(keepAccessing, privacy: .public) error=\(describe(error), privacy: .public)")
      return FlutterError(code: "list_failed", message: error.localizedDescription, details: path)
    }
  }

  private func ensureDownloaded(path: String, result: @escaping FlutterResult) {
    let access = securityScopedUrl(for: path)
    let file = access.url
    let coordinator = NSFileCoordinator()
    downloadLock.lock()
    downloadCoordinators[path] = coordinator
    downloadLock.unlock()
    DispatchQueue.global(qos: .userInitiated).async {
      defer {
        self.downloadLock.lock()
        self.downloadCoordinators[path] = nil
        self.downloadLock.unlock()
      }
      let accessed = !access.keepAccessing && file.startAccessingSecurityScopedResource()
      defer {
        if accessed { file.stopAccessingSecurityScopedResource() }
      }
      try? FileManager.default.startDownloadingUbiquitousItem(at: file)
      var readable = false
      var coordinationError: NSError?
      coordinator.coordinate(readingItemAt: file, options: .withoutChanges, error: &coordinationError) { url in
        readable = FileManager.default.isReadableFile(atPath: url.path)
      }
      if let coordinationError {
        nativeLog.error("[LocalDirectoryAccess] download failed path=\(path, privacy: .public) error=\(coordinationError.localizedDescription, privacy: .public)")
      }
      DispatchQueue.main.async { result(readable) }
    }
  }

  private var downloadCoordinators: [String: NSFileCoordinator] = [:]
  private let downloadLock = NSLock()

  private func cancelDownload(path: String) {
    downloadLock.lock()
    let coordinator = downloadCoordinators[path]
    downloadLock.unlock()
    coordinator?.cancel()
  }

  private func localFileSize(path: String) -> Int? {
    let access = securityScopedUrl(for: path)
    let file = access.url
    let accessed = !access.keepAccessing && file.startAccessingSecurityScopedResource()
    defer {
      if accessed { file.stopAccessingSecurityScopedResource() }
    }
    if let values = try? file.resourceValues(forKeys: [.fileSizeKey, .totalFileSizeKey]),
       let size = values.totalFileSize ?? values.fileSize {
      return size
    }
    let placeholder = file.deletingLastPathComponent()
      .appendingPathComponent("." + file.lastPathComponent + ".icloud")
    if let data = try? Data(contentsOf: placeholder),
       let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
       let size = plist["NSURLFileSizeKey"] as? Int {
      return size
    }
    return nil
  }

  private func resolvedLocalPath(path: String) -> String? {
    let normalized = Self.canonicalPath(path)
    let covered = longestMatchingPrefix(normalized, in: activeSecurityScopedUrls.keys) != nil
      || longestMatchingPrefix(normalized, in: localDirectoryBookmarks().keys) != nil
    guard covered else { return nil }
    let access = securityScopedUrl(for: path)
    return access.bookmarkLost ? nil : access.url.standardizedFileURL.path
  }

  private func releaseLocalDirectory(path: String, keeping: [String]) {
    let normalized = Self.canonicalPath(path)
    let kept = Set(keeping.map(Self.canonicalPath))
    func within(_ inner: String) -> Bool {
      return inner == normalized || inner.hasPrefix(normalized + "/")
    }
    var bookmarks = localDirectoryBookmarks()
    var keys = Set(activeSecurityScopedUrls.keys).union(bookmarks.keys).filter(within)
    for (key, data) in bookmarks where !keys.contains(key) && !kept.contains(key) {
      if let url = resolveBookmark(data, key: key)?.url, within(Self.canonicalPath(url.path)) {
        keys.insert(key)
      }
    }
    keys.subtract(kept)
    // A renamed file is stored under its old and new path
    let shared = Set(activeSecurityScopedUrls.filter { kept.contains($0.key) }.values.map { Self.canonicalPath($0.path) })
    var stopped = Set<String>()
    for key in keys {
      bookmarks[key] = nil
      guard let url = activeSecurityScopedUrls.removeValue(forKey: key) else { continue }
      let file = Self.canonicalPath(url.path)
      if !shared.contains(file), stopped.insert(file).inserted {
        url.stopAccessingSecurityScopedResource()
      }
    }
    for (alias, url) in activeSecurityScopedUrls where stopped.contains(Self.canonicalPath(url.path)) {
      activeSecurityScopedUrls[alias] = nil
      bookmarks[alias] = nil
    }
    UserDefaults.standard.set(bookmarks, forKey: localDirectoryBookmarksKey)
    nativeLog.notice("[LocalDirectoryAccess] released path=\(path, privacy: .public) keys=\(keys.count, privacy: .public)")
  }

  private func securityScopedUrl(for path: String) -> (url: URL, keepAccessing: Bool, bookmarkLost: Bool) {
    let normalizedPath = Self.canonicalPath(path)
    if let key = longestMatchingPrefix(normalizedPath, in: activeSecurityScopedUrls.keys),
       let rootUrl = activeSecurityScopedUrls[key] {
      return (appendSuffix(from: key, to: normalizedPath, rootUrl: rootUrl), true, false)
    }

    let bookmarks = localDirectoryBookmarks()
    if let key = longestMatchingPrefix(normalizedPath, in: bookmarks.keys),
       let bookmark = bookmarks[key] {
      guard let resolved = resolveBookmark(bookmark, key: key) else {
        return (URL(fileURLWithPath: path), false, true)
      }
      let rootUrl = resolved.url
      guard rootUrl.startAccessingSecurityScopedResource() else {
        nativeLog.error("[LocalDirectoryAccess] bookmark gave no access path=\(key, privacy: .public) resolved=\(rootUrl.path, privacy: .public)")
        return (appendSuffix(from: key, to: normalizedPath, rootUrl: rootUrl), false, false)
      }
      nativeLog.notice("[LocalDirectoryAccess] bookmark opened path=\(key, privacy: .public) resolved=\(rootUrl.path, privacy: .public) stale=\(resolved.stale, privacy: .public)")
      let rootKey = Self.canonicalPath(rootUrl.path)
      if resolved.stale || rootKey != key {
        let fresh = (try? rootUrl.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) ?? bookmark
        var saved = bookmarks
        saved[key] = fresh
        saved[rootKey] = fresh
        UserDefaults.standard.set(saved, forKey: localDirectoryBookmarksKey)
      }
      activeSecurityScopedUrls[key] = rootUrl
      activeSecurityScopedUrls[rootKey] = rootUrl
      return (appendSuffix(from: key, to: normalizedPath, rootUrl: rootUrl), true, false)
    }

    return (URL(fileURLWithPath: path), false, false)
  }

  private func appendSuffix(from rootPath: String, to path: String, rootUrl: URL) -> URL {
    guard path != rootPath else { return rootUrl }
    let suffix = path.dropFirst(rootPath.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard !suffix.isEmpty else { return rootUrl }
    return rootUrl.appendingPathComponent(suffix)
  }

  private func longestMatchingPrefix(_ path: String, in keys: Dictionary<String, URL>.Keys) -> String? {
    return keys.filter { path == $0 || path.hasPrefix($0 + "/") }.max { $0.count < $1.count }
  }

  private func longestMatchingPrefix(_ path: String, in keys: Dictionary<String, Data>.Keys) -> String? {
    return keys.filter { path == $0 || path.hasPrefix($0 + "/") }.max { $0.count < $1.count }
  }

  private func resolveBookmark(_ data: Data, key: String) -> (url: URL, stale: Bool)? {
    var stale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data,
        options: [],
        relativeTo: nil,
        bookmarkDataIsStale: &stale
      )
      if stale {
        nativeLog.notice("[LocalDirectoryAccess] bookmark is stale path=\(url.path, privacy: .public)")
      }
      return (url, stale)
    } catch {
      nativeLog.error("[LocalDirectoryAccess] bookmark resolve failed path=\(key, privacy: .public) error=\(Self.describe(error), privacy: .public)")
      return nil
    }
  }

  private func localDirectoryBookmarks() -> [String: Data] {
    return UserDefaults.standard.dictionary(forKey: localDirectoryBookmarksKey) as? [String: Data] ?? [:]
  }

  private static func describe(_ error: Error) -> String {
    let e = error as NSError
    return "\(e.domain) \(e.code): \(e.localizedDescription)"
  }

  /// standardized only drops /private for paths the app can already see
  private static func canonicalPath(_ path: String) -> String {
    let standard = URL(fileURLWithPath: path).standardized.path
    return standard.hasPrefix("/private/") ? String(standard.dropFirst("/private".count)) : standard
  }
}
