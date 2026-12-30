import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/subtitles/subtitle_names.dart';
import 'package:mangayomi/services/subtitles/subtitle_source.dart';
import 'package:mangayomi/services/subtitles/subtitle_text.dart';

class XunleiSource extends SubtitleSource {
  XunleiSource(this.net);
  final ServiceNet net;

  @override
  SubtitleSourceId get id => SubtitleSourceId.xunlei;

  /// Xunlei's servers are far, a handshake alone can take 10 s
  @override
  Duration get limit => const Duration(seconds: 16);

  static String queryOf(String name, int season, int? episode, bool film) {
    final plain = seasonIn(name).$2;
    final head = plain.split(RegExp(r'[:：]')).first.trim();
    final short = RegExp(r'^[ -~]{0,3}$').hasMatch(head) ? plain : head;
    if (film || episode == null) return short;
    final number = '$episode'.padLeft(2, '0');
    if (season <= 1) return '$short $number';
    return RegExp(r'[一-鿿]').hasMatch(short)
        ? '$short 第$season季 $number'
        : '$short Season $season $number';
  }

  @override
  Future<List<SubtitleHit>> find(SubtitleAsk ask) async {
    final q = ask.episode;
    final typed = _ask(ask, q.title);
    final other = ask.chinese.then(
      (name) => name == null || squashed(name) == squashed(q.title)
          ? Future.value(const <SubtitleHit>[])
          : _ask(ask, name),
    );
    final answers = await Future.wait([typed, other]);
    return [...answers[0], ...answers[1]];
  }

  Future<List<SubtitleHit>> _ask(SubtitleAsk ask, String name) async {
    final q = ask.episode;
    final j = await net.json(
      Uri.https('api-shoulei-ssl.xunlei.com', '/oracle/subtitle', {
        'name': queryOf(name, q.season, q.episode, q.film),
      }),
      within: limit,
    );
    final names = [...(await ask.ids).names, ?await ask.chinese];
    return [
      for (final r in j['data'] as List? ?? const [])
        if (subtitleFileName.hasMatch('${r['name']}') &&
            namesShow('${r['name']}', names))
          SubtitleHit(
            source: id,
            language: languageOfLabel(
              '${(r['languages'] as List?)?.firstOrNull ?? ''}',
              '${r['name']}',
            ),
            name: '${r['name']}',
            url: Uri.parse('${r['url']}'),
            lengthMs: switch (r['duration']) {
              final int ms when ms > 0 && ms < 86400000 => ms,
              _ => null,
            },
          ),
    ];
  }
}
