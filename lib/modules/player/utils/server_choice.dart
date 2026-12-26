import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/download_manager/video_choice.dart';
import 'package:mangayomi/utils/connectivity.dart';

typedef VideoLabel = ({String server, int? height, String? language});

final _detail = RegExp(
  r'\d+(\.\d+)?\s*[kmg]i?b(ps)?\b|(about\s*)?\d+(\.\d+)?\s*% missing',
);
final _height = RegExp(
  r'\b(?:(2160|1440|1080|960|720|576|540|480|360|240|144)\s*[pi]?|([248])k)\b',
);
final _stream = RegExp(
  r'\b(avc|hevc|av1|h\.?26[45]|vp9|hls|dash|mp4|m3u8|hdr|f?hd|sd|auto)\b',
);
final _punctuation = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

VideoLabel videoLabel(String quality) {
  final text = quality.toLowerCase().replaceAll(_detail, ' ');
  final height = _height.firstMatch(text);
  return (
    server: text
        .replaceAll(_height, ' ')
        .replaceAll(languageMark, ' ')
        .replaceAll(_stream, ' ')
        .replaceAll(_punctuation, ''),
    height: switch (height) {
      null => null,
      final m when m.group(1) != null => int.parse(m.group(1)!),
      final m => const {'2': 1440, '4': 2160, '8': 4320}[m.group(2)],
    },
    language: languageMark.firstMatch(text)?.group(1),
  );
}

String serverOf(String quality) => videoLabel(quality).server;

vid.Video? otherServer(
  List<vid.Video> videos,
  String? current, {
  Set<String> stalled = const {},
  Set<String> failed = const {},
}) {
  if (videos.isEmpty) return null;
  final at = videos.indexWhere((v) => v.quality == current);
  final now = videoLabel(current ?? videos.first.quality);
  final others = [
    for (final video in [
      ...videos.skip(at + 1),
      ...videos.take(at < 0 ? 0 : at),
    ])
      if (videoLabel(video.quality) case final label
          when label.server != now.server &&
              label.language == now.language &&
              !stalled.contains(label.server) &&
              !failed.contains(video.url))
        video,
  ];
  return others
          .where((v) => videoLabel(v.quality).height == now.height)
          .firstOrNull ??
      others.firstOrNull;
}

Future<int> mobileHeightCap() async {
  final cap = settingsRepository.current.mobileDataHeight ?? 0;
  return cap > 0 && await onMobileData() ? cap : 0;
}

vid.Video videoWithin(List<vid.Video> videos, vid.Video chosen, int height) {
  final now = videoLabel(chosen.quality);
  if (height <= 0 || (now.height ?? 0) <= height) return chosen;
  vid.Video? best;
  var score = -1;
  for (final video in videos) {
    final label = videoLabel(video.quality);
    final lines = label.height;
    if (lines == null || lines > height || label.language != now.language) {
      continue;
    }
    final its = (label.server == now.server ? 10000 : 0) + lines;
    if (its > score) {
      best = video;
      score = its;
    }
  }
  return best ?? chosen;
}
