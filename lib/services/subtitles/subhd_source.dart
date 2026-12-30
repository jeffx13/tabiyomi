import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:mangayomi/services/danmaku/danmaku_names.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/subtitles/subtitle_names.dart';
import 'package:mangayomi/services/subtitles/subtitle_source.dart';

class SubhdSource extends SubtitleSource {
  SubhdSource(this.net);
  final ServiceNet net;

  /// Mirrors of one site, some networks reach only one
  static const _hosts = ['subhd.tv', 'subhd.me', 'subhd.one'];
  static var _host = _hosts.first;

  @override
  SubtitleSourceId get id => SubtitleSourceId.subhd;

  @override
  Duration get limit => const Duration(seconds: 14);

  Future<List<SubtitleHit>> _search(
    String words,
    SubtitleAsk ask,
    List<String>? names,
  ) async {
    Future<List<SubtitleHit>> from(String host) async {
      final page = Uri(
        scheme: 'https',
        host: host,
        pathSegments: ['search', words],
      );
      final text = await net.text(page, within: const Duration(seconds: 6));
      return [
        for (final row in html.parse(text).querySelectorAll('.view-text'))
          ?_hit(row, page, ask, names),
      ];
    }

    try {
      return await from(_host);
    } on ServiceFailure catch (failure) {
      if (!failure.unreached) rethrow;
      final next = _hosts[(_hosts.indexOf(_host) + 1) % _hosts.length];
      final found = await from(next);
      _host = next;
      return found;
    }
  }

  SubtitleHit? _hit(
    Element name,
    Uri page,
    SubtitleAsk ask,
    List<String>? names,
  ) {
    final row = name.parent!;
    final link = name.querySelector('a')?.attributes['href'];
    final show = row.querySelector('a.align-middle')?.text.trim() ?? '';
    if (link == null) return null;
    final title = name.text.trim();
    if (names != null && !_isShow(show, title, names)) return null;
    final season = seasonIn(show).$1 ?? 1;
    final (said, _) = numbersIn(title);
    final wanted = ask.episode.film ? null : ask.episode.season;
    if (wanted != null &&
        season != wanted &&
        !seasonsIn(title).contains(wanted) &&
        said != wanted) {
      return null;
    }
    final tags = [
      for (final tag in row.querySelectorAll('.text-truncate span'))
        tag.text.trim(),
    ];
    final languages = [
      for (final wanted in ask.languages)
        if (tags.any((tag) => languageOfLabel(tag) == wanted)) wanted,
    ];
    if (languages.isEmpty) return null;
    final language = tags.contains('双语')
        ? languages.firstWhere(
            (language) => language.startsWith('zh'),
            orElse: () => languages.first,
          )
        : languages.first;
    final about = row.querySelectorAll('.align-text-top.me-3');
    return SubtitleHit(
      source: id,
      language: language,
      name: title,
      url: page.resolve(link),
      onPage: true,
      note: tags.skip(1).where((tag) => !_votes.hasMatch(tag)).join(' '),
      downloads: about.length > 1 ? int.tryParse(about[1].text.trim()) : null,
    );
  }

  static final _votes = RegExp(r'^\d*$');

  static bool _isShow(String show, String title, List<String> names) {
    final plain = seasonIn(show).$2;
    final said = {
      bareName(plain),
      for (final word in plain.split(RegExp(r'[\s:：·/]+'))) bareName(word),
    };
    final wanted = [for (final name in names) bareName(seasonIn(name).$2)];
    return wanted.any(said.contains) ||
        namesShow(title, names.where((n) => !isChineseName(n)));
  }

  @override
  Future<List<SubtitleHit>> find(SubtitleAsk ask) async {
    final q = ask.episode;
    final ids = await ask.ids;
    String two(int n) => '$n'.padLeft(2, '0');
    final latin = ids.names.where((n) => !isChineseName(n)).firstOrNull;
    final chinese = await ask.chinese;
    final (_, plain) = seasonIn(chinese ?? '');
    final asked = {
      if (latin != null && !q.film && q.episode != null)
        '${seasonIn(latin).$2} S${two(q.season)}E${two(q.episode!)}',
      if (plain.isNotEmpty)
        q.film || q.season == 1 ? plain : '$plain 第${q.season}季',
      ?ids.imdb ?? (plain.isEmpty ? latin : null),
    };
    final all = await Future.wait([
      for (final words in asked)
        _search(
          words,
          ask,
          words == ids.imdb ? null : [...ids.names, ?chinese],
        ).then<Object>((v) => v, onError: (Object e) => e),
    ]);
    final hits = all.whereType<List<SubtitleHit>>().expand((found) => found);
    final failed = all.where((found) => found is! List).firstOrNull;
    if (hits.isEmpty && failed != null) throw failed;
    return {for (final hit in hits) hit.url.path: hit}.values.toList();
  }

  static const script = r'''
const ask = window.fetch;
window.fetch = async (...args) => {
  const answer = await ask(...args);
  if (String(args[0]?.url ?? args[0]).includes('/api/sub/down')) {
    answer.clone().json().then((said) => {
      if (said.success && said.url) give(new URL(said.url, location.href).href);
    }).catch(() => {});
  }
  return answer;
};
addEventListener('load', async () => {
  const first = document.querySelector('.subtitle-prepare-download');
  if (first) {
    const answer = await ask('/api/sub/prepare-download', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ sid: first.dataset.sid }),
    });
    const said = await answer.json();
    if (said.success && said.url) location.replace(said.url);
    return;
  }
  const button = document.querySelector('.download-submit');
  if (!button) return;
  const show = () => button.scrollIntoView({ block: 'center' });
  if (!button.disabled) return button.click();
  show();
  new MutationObserver((_, seen) => {
    if (button.disabled) return show();
    seen.disconnect();
    button.click();
  }).observe(button, { attributes: true, attributeFilter: ['disabled'] });
});
''';
}
