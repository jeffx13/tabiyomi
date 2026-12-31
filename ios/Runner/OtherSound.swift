import AVFoundation
import CallKit
import UIKit

final class OtherSound {
  static let shared = OtherSound()

  private static let over = 3
  private static let sleep = 20

  var tell: (String) -> Void = { _ in }

  private(set) var beside = false

  private var waiting = false
  private var stopped = false
  private var heard = false
  private var main = false
  private var quiet = 0
  private var waited = 0
  private var timer: Timer?
  private var silence: AVAudioPlayer?
  private var time = UIBackgroundTaskIdentifier.invalid
  private let calls = CXCallObserver()

  private var inCall: Bool { calls.calls.contains { !$0.hasEnded } }

  func began() {
    if waiting { listenAnew() }
  }

  func wait() {
    guard !waiting else { return }
    waiting = true
    beside = false
    stopped = !AudioSession.shared.playing
    heard = false
    main = false
    listenAnew()
  }

  func ended(advised: Bool) {
    guard waiting else { return tell(advised ? "resume" : "interruptionEnded") }
    if advised, silence == nil { return goOn() }
    heard = true
    listenAnew()
    if let silence, AudioSession.shared.playBeside() { silence.play() }
  }

  func recommended() {
    if waiting { ended(advised: false) }
  }

  func giveUp() {
    waiting = false
    beside = false
    timer?.invalidate()
    timer = nil
    silence?.stop()
    silence = nil
    letSleep()
  }

  func updated(plays: Bool) {
    if !plays { stopped = true }
    guard plays, !waiting || stopped else { return }
    if waiting { giveUp() }
    letSleep()
    guard AudioSession.shared.mixing,
          !beside || UIApplication.shared.applicationState == .active else { return }
    take()
  }

  private func listenAnew() {
    quiet = 0
    waited = 0
    holdAwake()
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      self?.listen()
    }
  }

  private func listen() {
    let session = AVAudioSession.sharedInstance()
    let first = session.secondaryAudioShouldBeSilencedHint
    main = main || first
    let other = inCall || session.isOtherAudioPlaying && (first || !main)
    guard waiting else {
      guard beside else { return giveUp() }
      if other, AudioSession.shared.playing { tell("interrupted") }
      return
    }
    waited += 1
    heard = heard || other
    quiet = other || !heard ? 0 : quiet + 1
    if quiet == Self.over {
      goOn()
    } else if waited == Self.sleep {
      stayAwake()
    }
  }

  private func goOn() {
    nativeLog.notice("sound: goes on after \(self.waited, privacy: .public) s")
    waiting = false
    holdAwake()
    take()
    tell("resume")
    silence?.stop()
    silence = nil
    if !beside { timer?.invalidate(); timer = nil }
  }

  private func take() {
    beside = !AudioSession.shared.takeBack()
    nativeLog.notice("sound: beside others \(self.beside, privacy: .public)")
    if beside { listenAnew() }
  }

  private func stayAwake() {
    defer { letSleep() }
    guard heard, !inCall, AudioSession.shared.playBeside() else { return }
    silence = silence ?? (try? AVAudioPlayer(data: Self.nothing))
    silence?.numberOfLoops = -1
    let plays = silence?.play() ?? false
    nativeLog.notice("sound: listens on, awake \(plays, privacy: .public)")
  }

  private func holdAwake() {
    guard time == .invalid else { return }
    time = UIApplication.shared.beginBackgroundTask(withName: "sound") { [weak self] in
      self?.letSleep()
    }
  }

  private func letSleep() {
    guard time != .invalid else { return }
    UIApplication.shared.endBackgroundTask(time)
    time = .invalid
  }

  private static let nothing: Data = {
    let rate: UInt32 = 8000
    let bytes = rate * 2
    var file = Data()
    func add<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) }
    }
    file.append(contentsOf: "RIFF".utf8)
    add(36 + bytes)
    file.append(contentsOf: "WAVEfmt ".utf8)
    add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(rate); add(bytes)
    add(UInt16(2)); add(UInt16(16))
    file.append(contentsOf: "data".utf8)
    add(bytes)
    file.append(Data(count: Int(bytes)))
    return file
  }()
}
