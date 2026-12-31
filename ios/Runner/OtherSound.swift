import AVFoundation
import CallKit
import UIKit

final class OtherSound {
  static let shared = OtherSound()

  private static let over = 3
  private static let sleep = 20
  private static let patience = 600.0

  var tell: (String) -> Void = { _ in }

  private var waiting = false
  private var stopped = false
  private var heard = false
  private var main = false
  private var quiet = 0
  private var waited = 0
  private var until = Date.distantFuture
  private var timer: Timer?
  private var silence: AVAudioPlayer?
  private var time = UIBackgroundTaskIdentifier.invalid
  private let calls = CXCallObserver()

  private var outOfSight: Bool { UIApplication.shared.applicationState == .background }
  private var inCall: Bool { calls.calls.contains { !$0.hasEnded } }

  func began() {
    if waiting { listenAnew() }
  }

  func wait() {
    guard !waiting else { return }
    waiting = true
    until = Date() + Self.patience
    stopped = !AudioSession.shared.playing
    heard = false
    main = false
    listenAnew()
  }

  func ended(advised: Bool) {
    guard waiting else { return tell(advised ? "resume" : "interruptionEnded") }
    if Date() > until { return stayPaused() }
    if advised, silence == nil { return goOn(advised: true) }
    heard = true
    listenAnew()
    if let silence, AudioSession.shared.mix() { silence.play() }
  }

  func recommended() {
    if waiting { ended(advised: false) }
  }

  func giveUp() {
    waiting = false
    timer?.invalidate()
    timer = nil
    silence?.stop()
    silence = nil
    AudioSession.shared.stopMixing()
    letSleep()
  }

  private func stayPaused() {
    giveUp()
    tell("interruptionEnded")
  }

  func updated(plays: Bool) {
    if !plays { stopped = true }
    guard plays, !waiting || stopped else { return }
    if AudioSession.shared.mixing { _ = AudioSession.shared.takeBack() }
    giveUp()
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
    if inCall {
      until = .distantFuture
    } else if until == .distantFuture {
      until = Date() + Self.patience
    }
    if Date() > until { return stayPaused() }
    waited += 1
    heard = heard || other
    quiet = other || !heard ? 0 : quiet + 1
    if quiet == Self.over {
      goOn(advised: false)
    } else if waited >= Self.sleep, silence == nil, outOfSight {
      stayAwake()
    }
  }

  private func goOn(advised: Bool) {
    if !advised, !outOfSight { return stayPaused() }
    holdAwake()
    let awake = silence != nil
    silence?.stop()
    silence = nil
    let ours = AudioSession.shared.takeBack()
    nativeLog.notice(
      "sound: after \(self.waited, privacy: .public) s, kept awake \(awake, privacy: .public), goes on \(ours, privacy: .public)")
    guard ours else { return stayPaused() }
    waiting = false
    timer?.invalidate()
    timer = nil
    tell("resume")
  }

  private func stayAwake() {
    defer { letSleep() }
    guard heard, !inCall, AudioSession.shared.mix() else { return }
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
