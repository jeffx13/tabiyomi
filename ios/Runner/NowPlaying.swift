import AVFoundation
import Flutter
import MediaPlayer
import UIKit

final class NowPlaying {
  static let shared = NowPlaying()

  private var channel: FlutterMethodChannel?
  private var nowPlayingTargets: [(MPRemoteCommand, Any)] = []
  private var nowPlayingCommandsKey = ""
  private var nowPlayingArtworkKey: String?
  private var nowPlayingArtwork: MPMediaItemArtwork?
  private var audioSessionObservers: [NSObjectProtocol] = []

  func attach(_ messenger: FlutterBinaryMessenger) {
    let nowPlaying = FlutterMethodChannel(
      name: "com.kodjodevf.mangayomi.now_playing",
      binaryMessenger: messenger
    )
    channel = nowPlaying
    nowPlaying.setMethodCallHandler({
      [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
      switch call.method {
      case "update":
        self?.updateNowPlaying(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "clear":
        self?.clearNowPlaying()
        result(nil)
      case "wait":
        OtherSound.shared.wait()
        result(nil)
      case "take":
        result(AudioSession.shared.takeBack())
      case "video":
        AudioSession.shared.videoOn = call.arguments as? Bool ?? false
        AudioSession.shared.apply()
        result(nil)
      case "spokenAudio":
        AudioSession.shared.spokenAudioOn = call.arguments as? Bool ?? false
        if AudioSession.shared.spokenAudioOn { Lookup.stop() }
        AudioSession.shared.apply()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    })
    observeAudioSession()
  }

  private func updateNowPlaying(_ args: [String: Any]) {
    let plays = (args["rate"] as? Double ?? 0) > 0
    AudioSession.shared.soundOn = args["sound"] as? Bool ?? false
    AudioSession.shared.playing = plays
    AudioSession.shared.keepPlayerMode()
    if args["remote"] as? Bool ?? false {
      AudioSession.shared.showCast()
    } else {
      OtherSound.shared.updated(plays: plays)
    }
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: args["title"] as? String ?? "",
      MPNowPlayingInfoPropertyElapsedPlaybackTime: args["position"] as? Double ?? 0,
      MPNowPlayingInfoPropertyPlaybackRate: args["rate"] as? Double ?? 0,
      MPNowPlayingInfoPropertyMediaType: (args["video"] as? Bool ?? false)
        ? MPNowPlayingInfoMediaType.video.rawValue
        : MPNowPlayingInfoMediaType.audio.rawValue,
    ]
    if let artist = args["artist"] as? String {
      info[MPMediaItemPropertyArtist] = artist
    }
    if let duration = args["duration"] as? Double, duration > 0 {
      info[MPMediaItemPropertyPlaybackDuration] = duration
    }
    let key = args["artworkKey"] as? String
    if key != nowPlayingArtworkKey {
      nowPlayingArtworkKey = key
      nowPlayingArtwork = nil
      if let data = (args["artwork"] as? FlutterStandardTypedData)?.data,
         let image = UIImage(data: data) {
        nowPlayingArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
      }
    }
    if let artwork = nowPlayingArtwork {
      info[MPMediaItemPropertyArtwork] = artwork
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    setNowPlayingCommands(
      args["commands"] as? [String] ?? [],
      skip: args["skip"] as? Double ?? 10
    )
  }

  private func clearNowPlaying() {
    AudioSession.shared.playing = false
    OtherSound.shared.giveUp()
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    nowPlayingArtworkKey = nil
    nowPlayingArtwork = nil
    setNowPlayingCommands([], skip: 10)
  }

  private func setNowPlayingCommands(_ names: [String], skip: Double) {
    let key = names.joined(separator: ",") + "|\(skip)"
    guard key != nowPlayingCommandsKey else { return }
    nowPlayingCommandsKey = key
    let center = MPRemoteCommandCenter.shared()
    for (command, target) in nowPlayingTargets {
      command.removeTarget(target)
    }
    nowPlayingTargets.removeAll()
    for command in [
      center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
      center.skipForwardCommand, center.skipBackwardCommand,
      center.changePlaybackPositionCommand, center.nextTrackCommand,
      center.previousTrackCommand,
    ] {
      command.isEnabled = false
    }
    func on(_ command: MPRemoteCommand, _ name: String, _ value: ((MPRemoteCommandEvent) -> Double?)? = nil) {
      command.isEnabled = true
      let target = command.addTarget { [weak self] event in
        if name == "pause" { OtherSound.shared.giveUp() }
        let argument: Any = value?(event) ?? NSNull()
        self?.channel?.invokeMethod("command", arguments: ["name": name, "value": argument])
        return .success
      }
      nowPlayingTargets.append((command, target))
    }
    if names.contains("play") { on(center.playCommand, "play") }
    if names.contains("pause") { on(center.pauseCommand, "pause") }
    if names.contains("toggle") { on(center.togglePlayPauseCommand, "toggle") }
    if names.contains("skip") {
      center.skipForwardCommand.preferredIntervals = [NSNumber(value: skip)]
      center.skipBackwardCommand.preferredIntervals = [NSNumber(value: skip)]
      on(center.skipForwardCommand, "skipForward") { ($0 as? MPSkipIntervalCommandEvent)?.interval }
      on(center.skipBackwardCommand, "skipBackward") { ($0 as? MPSkipIntervalCommandEvent)?.interval }
    }
    if names.contains("seek") {
      on(center.changePlaybackPositionCommand, "seek") {
        ($0 as? MPChangePlaybackPositionCommandEvent)?.positionTime
      }
    }
    if names.contains("next") { on(center.nextTrackCommand, "next") }
    if names.contains("previous") { on(center.previousTrackCommand, "previous") }
  }

  private func observeAudioSession() {
    let center = NotificationCenter.default
    let other = OtherSound.shared
    other.tell = { [weak self] name in
      self?.channel?.invokeMethod("command", arguments: ["name": name, "value": NSNull()])
    }
    audioSessionObservers.append(center.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { note in
      guard let info = note.userInfo,
            let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
      if type == .began {
        nativeLog.notice(
          "sound: taken, reason \(info[AVAudioSessionInterruptionReasonKey] as? UInt ?? 0, privacy: .public)")
        if Self.isUnplugged(info) { return Self.unplugged() }
        other.began()
        other.tell("interrupted")
      } else {
        let options = AVAudioSession.InterruptionOptions(
          rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        other.ended(advised: options.contains(.shouldResume))
      }
    })
    if let name = Self.recommendation {
      audioSessionObservers.append(center.addObserver(
        forName: name, object: nil, queue: .main
      ) { _ in other.recommended() })
    }
    audioSessionObservers.append(center.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
    ) { note in
      AudioSession.shared.keepPlayerMode()
      guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
            AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
      else { return }
      Self.unplugged()
    })
  }

  private static func unplugged() {
    OtherSound.shared.giveUp()
    OtherSound.shared.tell("routeLost")
  }

  private static func isUnplugged(_ info: [AnyHashable: Any]) -> Bool {
    guard #available(iOS 17.0, *),
          let raw = info[AVAudioSessionInterruptionReasonKey] as? UInt else { return false }
    return AVAudioSession.InterruptionReason(rawValue: raw) == .routeDisconnected
  }

  private static let recommendation: Notification.Name? = {
    let symbol = "AVAudioSessionResumptionRecommendationNotification"
    guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), symbol) else { return nil }
    let name = found.assumingMemoryBound(to: Optional<NSString>.self).pointee
    return name.map { Notification.Name($0 as String) }
  }()
}
