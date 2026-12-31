import AVFoundation

final class AudioSession {
  static let shared = AudioSession()

  private var recordingOn = false
  var spokenAudioOn = false
  var videoOn = false
  var soundOn = false
  var playing = false
  var volumeKeysOn = false
  private(set) var mixing = false
  private var sessionBefore: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
  private let audioSessionQueue = DispatchQueue(label: "com.kodjodevf.mangayomi.audio_session")

  func apply(endingDuck: Bool = false) {
    let session = AVAudioSession.sharedInstance()
    let recording = recordingOn, spoken = spokenAudioOn, video = videoOn
    mixing = false
    guard recording || spoken || video || volumeKeysOn else {
      guard let (category, mode, options) = sessionBefore else { return }
      sessionBefore = nil
      audioSessionQueue.async {
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(category, mode: mode, options: options)
      }
      return
    }
    let configure: () -> Void = { [self] in
      if sessionBefore == nil {
        sessionBefore = (session.category, session.mode, session.categoryOptions)
      }
      if recording {
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
      } else if spoken {
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
      } else if video {
        try? session.setCategory(.playback, mode: playerMode, options: [])
        return
      } else {
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
      }
      try? session.setActive(true)
    }
    guard endingDuck, !(video && playing) else {
      audioSessionQueue.sync(execute: configure)
      return
    }
    audioSessionQueue.async {
      try? session.setActive(false, options: .notifyOthersOnDeactivation)
      configure()
    }
  }

  private var playerMode: AVAudioSession.Mode { soundOn ? .spokenAudio : .moviePlayback }

  func keepPlayerMode() {
    guard videoOn, !recordingOn, !spokenAudioOn else { return }
    let mode = playerMode
    audioSessionQueue.async {
      let session = AVAudioSession.sharedInstance()
      if session.mode != mode { try? session.setMode(mode) }
    }
  }

  func takeBack() -> Bool {
    guard videoOn || spokenAudioOn else { return true }
    stopMixing()
    return activate()
  }

  func mix() -> Bool {
    guard videoOn || spokenAudioOn else { return false }
    setUp([.mixWithOthers])
    mixing = true
    return activate()
  }

  func stopMixing() {
    guard mixing else { return }
    mixing = false
    // Deactivate or the app keeps Control Center
    if !playing {
      audioSessionQueue.sync { try? AVAudioSession.sharedInstance().setActive(false) }
    }
    setUp([])
  }

  private func setUp(_ options: AVAudioSession.CategoryOptions) {
    let mode = spokenAudioOn ? .spokenAudio : playerMode
    audioSessionQueue.sync {
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: mode, options: options)
    }
  }

  private func activate() -> Bool {
    audioSessionQueue.sync {
      do {
        try AVAudioSession.sharedInstance().setActive(true)
        return true
      } catch {
        nativeLog.notice("sound: refused \((error as NSError).code, privacy: .public)")
        return false
      }
    }
  }

  func setRecording(_ on: Bool) {
    guard on != recordingOn else { return }
    recordingOn = on
    apply(endingDuck: !on)
  }
}
