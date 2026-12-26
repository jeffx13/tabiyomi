import AVFoundation
import Flutter
import NaturalLanguage
import UIKit
import os

enum Lookup {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    let lookup = FlutterMethodChannel(
      name: "com.kodjodevf.mangayomi.lookup",
      binaryMessenger: messenger
    )
    lookup.setMethodCallHandler({ (call: FlutterMethodCall, result: @escaping FlutterResult) in
      switch call.method {
      case "hasDefinition":
        guard let term = call.arguments as? String else { return result(false) }
        Lookup.hasDefinition(term, result: result)
      case "canDefine":
        result(Lookup.canDefine)
      case "definitions":
        guard let term = call.arguments as? String else { return result(nil) }
        Lookup.definitions(term, result: result)
      case "showDefinition":
        guard let term = call.arguments as? String, let top = Lookup.top() else { return result(nil) }
        let controller = UIReferenceLibraryViewController(term: term)
        controller.modalPresentationStyle = .pageSheet
        if let sheet = controller.sheetPresentationController {
          sheet.detents = [.medium(), .large()]
          sheet.prefersGrabberVisible = true
        }
        top.present(controller, animated: true)
        result(nil)
      case "excludeFromBackup":
        guard let path = call.arguments as? String else { return result(false) }
        var url = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        result((try? url.setResourceValues(values)) != nil)
      case "readings":
        guard let args = call.arguments as? [String: Any],
              let text = args["text"] as? String else { return result(nil) }
        result(Lookup.reading(text, lang: args["lang"] as? String ?? ""))
      case "script":
        guard let args = call.arguments as? [String: Any],
              let text = args["text"] as? String else { return result(nil) }
        let transform = args["to"] as? String == "Hant" ? "Hans-Hant" : "Hant-Hans"
        result(text.applyingTransform(StringTransform(rawValue: transform), reverse: false))
      case "wordAt":
        guard let args = call.arguments as? [String: Any],
              let text = args["text"] as? String,
              let at = args["at"] as? Int, at >= 0, at < text.utf16.count else { return result(nil) }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        result(String(text[tokenizer.tokenRange(at: String.Index(utf16Offset: at, in: text))]))
      case "translate":
        guard #available(iOS 18.0, *),
              let args = call.arguments as? [String: Any],
              let text = args["text"] as? String,
              let target = args["target"] as? String else { return result(["status": "unsupported"]) }
        AppleTranslation.translate(
          text: text,
          lang: args["lang"] as? String ?? "",
          target: target,
          result: result
        )
      case "download":
        guard #available(iOS 18.0, *),
              let args = call.arguments as? [String: Any],
              let source = args["source"] as? String,
              let target = args["target"] as? String else { return result(false) }
        AppleTranslation.download(
          source: source,
          target: target,
          title: args["title"] as? String ?? "",
          result: result
        )
      case "languages":
        guard #available(iOS 18.0, *) else { return result([]) }
        AppleTranslation.languages(source: call.arguments as? String ?? "", result: result)
      case "play":
        guard let url = (call.arguments as? String).flatMap(URL.init(string:)) else { return result(false) }
        Lookup.play(url, result: result)
      case "askAvailability":
        result(DeviceAsk.availability)
      case "explain":
        guard let args = call.arguments as? [String: Any],
              let word = args["word"] as? String,
              let sentence = args["sentence"] as? String else { return result(nil) }
        DeviceAsk.explain(
          word: word,
          sentence: sentence,
          target: args["target"] as? String ?? "",
          lang: args["lang"] as? String ?? "",
          result: result
        )
      case "log":
        nativeLog.notice("\(call.arguments as? String ?? "", privacy: .public)")
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    })

    FlutterEventChannel(
      name: "com.kodjodevf.mangayomi.lookup.ask",
      binaryMessenger: messenger
    ).setStreamHandler(DeviceAsk())
  }

  static func top() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }

  private static var defined: Set<String> = []
  private static var checking: [String: [FlutterResult]] = [:]

  static func hasDefinition(_ term: String, result: @escaping FlutterResult) {
    if defined.contains(term) { return result(true) }
    if checking[term] != nil {
      checking[term]?.append(result)
      return
    }
    checking[term] = [result]
    DispatchQueue.global(qos: .userInitiated).async {
      let has = UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: term)
      DispatchQueue.main.async {
        if has { defined.insert(term) }
        for waiting in checking.removeValue(forKey: term) ?? [] { waiting(has) }
      }
    }
  }

  // Private UIKit class, same on iOS 10 to 26.1, looked up by name
  private static let managerClass: AnyClass? = NSClassFromString("_UIDictionaryManager")
  private static let makeManager = NSSelectorFromString("assetManager")
  private static let valuesForTerm = NSSelectorFromString("_definitionValuesForTerm:")
  private typealias MakeManager = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?

  static var canDefine: Bool {
    guard let type = managerClass else { return false }
    return class_getClassMethod(type, makeManager) != nil
      && class_getInstanceMethod(type, valuesForTerm) != nil
  }

  private static var manager: NSObject?
  private static let dictionaryQueue = DispatchQueue(
    label: "com.kodjodevf.mangayomi.lookup.dictionary", qos: .userInitiated
  )

  static func definitions(_ term: String, result: @escaping FlutterResult) {
    guard canDefine, let type = managerClass else { return result(nil) }
    let started = Date()
    dictionaryQueue.async {
      if manager == nil, let method = class_getClassMethod(type, makeManager) {
        let make = unsafeBitCast(method_getImplementation(method), to: MakeManager.self)
        manager = make(type, makeManager)?.takeUnretainedValue() as? NSObject
      }
      let current = manager
      DispatchQueue.main.async {
        guard let current, current.responds(to: valuesForTerm) else {
          nativeLog.notice("[lookup] definitions: the dictionaries can't be read")
          return result(nil)
        }
        let values = current.perform(valuesForTerm, with: term)?.takeUnretainedValue() as? [NSObject] ?? []
        let entries: [[String: Any]] = values.compactMap { value in
          guard let text = property(value, "definition") as? NSAttributedString, text.length > 0 else {
            return nil
          }
          return [
            "name": property(value, "localizedDictionaryName") as? String ?? "",
            "runs": runs(of: text),
          ]
        }
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        nativeLog.notice("[lookup] definitions: \(entries.count, privacy: .public) in \(ms, privacy: .public) ms")
        result(entries)
      }
    }
  }

  private static func property(_ object: NSObject, _ name: String) -> Any? {
    object.responds(to: NSSelectorFromString(name)) ? object.value(forKey: name) : nil
  }

  static func runs(of text: NSAttributedString) -> [[String: Any]] {
    let all = NSRange(location: 0, length: text.length)
    var sizes: [CGFloat: Int] = [:]
    text.enumerateAttribute(.font, in: all) { value, range, _ in
      if let font = value as? UIFont { sizes[font.pointSize, default: 0] += range.length }
    }
    let body = sizes.max { $0.value < $1.value }?.key ?? UIFont.systemFontSize
    let string = text.string as NSString
    var out: [[String: Any]] = []
    text.enumerateAttribute(.font, in: all) { value, range, _ in
      var run: [String: Any] = ["t": string.substring(with: range)]
      if let font = value as? UIFont {
        let traits = font.fontDescriptor.symbolicTraits
        if traits.contains(.traitBold) { run["b"] = true }
        if traits.contains(.traitItalic) { run["i"] = true }
        if abs(font.pointSize - body) > 0.5 { run["s"] = Double(font.pointSize / body) }
      }
      out.append(run)
    }
    return out
  }

  static func reading(_ text: String, lang: String) -> String? {
    let han = text.unicodeScalars.contains {
      (0x3400...0x9FFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value)
        || (0x20000...0x2FA1F).contains($0.value)
    }
    guard han else { return nil }
    let kana = text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
    if lang.lowercased().hasPrefix("ja") || kana {
      let string = text as NSString
      let tokenizer = CFStringTokenizerCreate(
        nil, text as CFString, CFRange(location: 0, length: string.length),
        kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja") as CFLocale
      )
      var out = ""
      while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
        let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
        let token = string.substring(with: NSRange(location: range.location, length: range.length))
        if let latin = CFStringTokenizerCopyCurrentTokenAttribute(
             tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String,
           let hiragana = latin.applyingTransform(.latinToHiragana, reverse: false) {
          out += hiragana
        } else {
          out += token
        }
      }
      return out.isEmpty || out == text ? nil : out
    }
    return text.applyingTransform(.mandarinToLatin, reverse: false)
  }

  private static var player: AVPlayer?
  private static var status: NSKeyValueObservation?
  private static var ended: NSObjectProtocol?
  private static var pending: Once?

  static func play(_ url: URL, result: @escaping FlutterResult) {
    pending?(true)
    silence()
    let answer = Once(result)
    pending = answer
    let item = AVPlayerItem(url: url)
    let current = AVPlayer(playerItem: item)
    player = current
    status = item.observe(\.status, options: [.initial, .new]) { item, _ in
      DispatchQueue.main.async {
        guard player === current else { return }
        switch item.status {
        case .readyToPlay:
          AudioSession.shared.setRecording(true)
          current.play()
          answer(true)
        case .failed:
          stopPlaying()
          answer(false)
        default:
          break
        }
      }
    }
    ended = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
    ) { _ in
      if player === current { stopPlaying() }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
      if player === current, item.status != .readyToPlay {
        stopPlaying()
        answer(false)
      }
    }
  }

  static func stop() {
    pending?(true)
    pending = nil
    stopPlaying()
  }

  private static func stopPlaying() {
    silence()
    AudioSession.shared.setRecording(false)
  }

  private static func silence() {
    player?.pause()
    player = nil
    status = nil
    if let observer = ended { NotificationCenter.default.removeObserver(observer) }
    ended = nil
  }
}

final class Once {
  private var result: FlutterResult?
  init(_ result: @escaping FlutterResult) { self.result = result }
  func callAsFunction(_ value: Any?) {
    DispatchQueue.main.async { [self] in
      result?(value)
      result = nil
    }
  }
}
