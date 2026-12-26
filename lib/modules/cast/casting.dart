library;

class CastDevice {
  const CastDevice({
    required this.id,
    required this.name,
    required this.host,
    this.port = 8009,
    this.model,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String? model;

  @override
  bool operator ==(Object other) =>
      other is CastDevice &&
      other.id == id &&
      other.name == name &&
      other.host == host &&
      other.port == port;

  @override
  int get hashCode => Object.hash(id, name, host, port);
}

class CastTextTrack {
  const CastTextTrack({required this.url, required this.name});

  final String url;
  final String name;
}

class CastLoad {
  const CastLoad({
    required this.url,
    required this.contentType,
    this.title = '',
    this.subtitle = '',
    this.fragmentedMp4 = false,
    this.tracks = const [],
    this.track,
    this.sound = false,
  });

  final String url;
  final String contentType;
  final String title;
  final String subtitle;

  final bool fragmentedMp4;

  final List<CastTextTrack> tracks;

  final int? track;

  final bool sound;

  CastLoad asFragmentedMp4() => CastLoad(
    url: url,
    contentType: contentType,
    title: title,
    subtitle: subtitle,
    fragmentedMp4: true,
    tracks: tracks,
    track: track,
    sound: sound,
  );
}

class CastStatus {
  const CastStatus({
    this.position = Duration.zero,
    this.duration,
    this.playing = false,
    this.buffering = false,
  });

  final Duration position;
  final Duration? duration;
  final bool playing;
  final bool buffering;
}

sealed class CastEvent {
  const CastEvent();
}

class CastProgress extends CastEvent {
  const CastProgress(this.status);
  final CastStatus status;
}

class CastFinished extends CastEvent {
  const CastFinished();
}

class CastVolumeChanged extends CastEvent {
  const CastVolumeChanged();
}

enum CastEnd { stopped, lost, unplayable }

class CastEnded extends CastEvent {
  const CastEnded(this.reason);
  final CastEnd reason;
}

class CastException implements Exception {
  const CastException(this.message, {this.unplayable = false});
  final String message;

  final bool unplayable;

  @override
  String toString() => 'CastException: $message';
}

abstract interface class CastTarget {
  String get name;
  Stream<CastEvent> get events;

  Future<void> load(
    CastLoad load, {
    Duration start = Duration.zero,
    bool play = true,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);

  Future<void> setRate(double rate);

  bool get takesRate;

  double? get volume;
  Future<void> setVolume(double volume);

  Future<void> showTrack(int? index);

  Future<void> close({bool stopPlayback = true});
}

abstract interface class RemotePlayback {
  bool get playing;
  Duration get position;
  Duration? get duration;
  double get rate;
  void play();
  void pause();
  void toggle();
  void seek(Duration to);
  void skip(Duration by);
  void setSpeed(double speed);
}
