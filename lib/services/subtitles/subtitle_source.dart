import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/http/service_net.dart';

class SubtitleHit {
  SubtitleHit({
    required this.source,
    required this.language,
    required this.name,
    required this.url,
    this.headers = const {},
    this.lengthMs,
    this.downloads,
    this.hearingImpaired = false,
    this.onPage = false,
    this.note = '',
  });

  final SubtitleSourceId source;

  String language;
  final String name;
  final Uri url;
  final Map<String, String> headers;

  final int? lengthMs;
  final int? downloads;
  final bool hearingImpaired;

  final bool onPage;

  final String note;

  double score = 0;
  bool saysEpisode = false, sameRelease = false, lengthFits = false;

  bool timed = false;

  SubtitleProblem? problem;

  String get format =>
      RegExp(
        r'\.([a-z]{3})$',
        caseSensitive: false,
      ).firstMatch(name)?[1]?.toLowerCase() ??
      '';
}

enum SubtitleProblem { broken, fragment, otherLanguage, otherEpisode }

enum SubtitleSourceId {
  openSubtitles('OpenSubtitles'),
  xunlei('Xunlei'),
  gestdown('Addic7ed'),
  kitsunekko('Kitsunekko'),
  subhd('SubHD'),
  jimaku('Jimaku', key: 'https://jimaku.cc/account'),
  assrt('assrt.net', key: 'https://assrt.net/user/register.xml'),
  subdl('SubDL', key: 'https://subdl.com/panel/api');

  const SubtitleSourceId(this.label, {this.key});
  final String label;

  final String? key;
}

typedef ShowIds = ({String? imdb, List<String> names, ServiceFailure? trouble});

class SubtitleAsk {
  SubtitleAsk({
    required this.episode,
    required this.languages,
    required Future<ShowIds> Function() ids,
    Future<String?> Function(Future<ShowIds> ids)? chinese,
    this.length,
  }) : _findIds = ids,
       _findChinese = chinese;

  final EpisodeQuery episode;

  final List<String> languages;

  final Future<ShowIds> Function() _findIds;
  final Future<String?> Function(Future<ShowIds> ids)? _findChinese;
  Future<ShowIds>? _ids;

  Future<ShowIds> get ids => _ids ??= _findIds().then((found) {
    if (found.trouble != null) _ids = null;
    return found;
  });

  late final Future<String?> chinese =
      _findChinese?.call(ids) ?? Future.value();
  final Duration? length;

  bool wants(String language) => languages.contains(language);
}

abstract class SubtitleSource {
  SubtitleSourceId get id;

  Duration get limit => const Duration(seconds: 8);

  Future<List<SubtitleHit>> find(SubtitleAsk ask);
}
