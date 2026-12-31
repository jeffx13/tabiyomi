import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/learning_options.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/lookup/book_lookup.dart';
import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/utils/subtitle_auto.dart';
import 'package:media_kit/media_kit.dart';

import '../../support/player_page.dart';
import '../../support/test_paths.dart';

class _Mpv implements LinesMpv {
  _Mpv(this.tracks);

  final List<Map<String, Object>> tracks;
  final properties = <String, String>{'current-tracks/sub/id': '1'};
  final added = <String>[];

  @override
  Future<String> get(String property) async => property == 'track-list'
      ? jsonEncode(tracks)
      : properties[property] ?? '';

  @override
  Future<void> set(String property, String value) async {
    properties[property] = value;
    if (property == 'sid') properties['current-tracks/sub/id'] = value;
  }

  @override
  Future<void> command(List<String> command) async {
    added.add(command[1]);
    tracks.add({
      'type': 'sub',
      'id': tracks.length + 1,
      'title': command[3],
      'lang': command[4],
      'external': true,
      'external-filename': command[1],
    });
  }
}

void main() {
  late FakeMpv fake;
  late LearningOptions options;

  setUp(() {
    fake = FakeMpv()..plays(Duration.zero);
    options = LearningOptions();
  });

  PlayerLines lines(_Mpv mpv, {SeriesPicks? picks}) => PlayerLines(
    player: Player(platformPlayer: fake),
    picks: picks ?? SeriesPicks(),
    useLibass: true,
    learning: () => options,
    mpv: mpv,
  );

  Map<String, Object> track(int id, String language) => {
    'type': 'sub',
    'id': id,
    'lang': language,
  };

  Future<void> follow(PlayerLines lines, [List<vid.Track> sources = const []]) {
    lines.follow(
      episode: 1,
      video: vid.Video('', '', '', subtitles: sources),
      inPip: false,
      soundOnly: false,
    );
    return lines.update();
  }

  test('a host that keeps its subtitle back holds nobody up', () async {
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    var asked = 0;
    host.listen((_) => asked++);
    final own = lines(_Mpv([]));
    await follow(own, [
      vid.Track(file: 'http://127.0.0.1:${host.port}/en.srt', label: 'English'),
    ]);
    final watch = Stopwatch()..start();
    expect(await Future.wait([own.ownLines(), own.ownLines()]), [[], []]);
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    expect(asked, 1);
  });

  test('with everything off, mpv is left alone', () async {
    final mpv = _Mpv([track(1, 'eng'), track(2, 'chi')]);
    final own = lines(mpv);
    await follow(own);
    expect(mpv.properties.keys, ['current-tracks/sub/id']);
    expect(own.appDraws, isFalse);
  });

  test('the language set picks the second line, and the app draws both, '
      'but not in picture-in-picture', () async {
    final mpv = _Mpv([track(1, 'eng'), track(2, 'chi')]);
    options.secondSubtitle = 'zh';
    final own = lines(mpv);
    await follow(own);
    expect(mpv.properties['secondary-sid'], '2');
    expect(mpv.properties['sub-visibility'], 'no');
    expect(own.appDraws, isTrue);

    own.follow(
      episode: 1,
      video: vid.Video('', '', ''),
      inPip: true,
      soundOnly: false,
    );
    await own.update();
    expect(own.appDraws, isFalse);
    expect(mpv.properties['sub-visibility'], 'yes');
  });

  test("a source's file is given to mpv once, and Off stays", () async {
    final mpv = _Mpv([track(1, 'eng')]);
    options.secondSubtitle = 'ja';
    final picks = SeriesPicks();
    final own = lines(mpv, picks: picks);
    final japanese = vid.Track(file: 'https://s.test/ja.vtt', label: 'ja');
    await follow(own, [japanese]);
    await follow(own, [japanese]);
    expect(mpv.added, ['https://s.test/ja.vtt']);
    expect(mpv.properties['secondary-sid'], '2');

    await own.pickSecond(null);
    expect(picks.second!.off, isTrue);
    expect(mpv.properties['secondary-sid'], 'no');
  });

  test(
    'another file for the second line takes the place of the first',
    () async {
      final folder = testFolder();
      await SeriesPicks.load(File('${folder.path}/picks.json'));
      final mpv = _Mpv([track(1, 'eng')]);
      final own = lines(mpv, picks: SeriesPicks.of(1));
      await follow(own);
      Future<String> onLine(String words) async {
        final file = File('${folder.path}/found.srt')..writeAsStringSync(words);
        await own.addSecond(SubtitleTrack.uri(file.path, title: 'Found'));
        return File(own.second!.file!).readAsStringSync();
      }

      expect(await onLine('the first'), 'the first');
      expect(await onLine('the second'), 'the second');
      expect(mpv.properties['secondary-sid'], '3');
      expect(
        Directory('${folder.path}/added_subtitles').listSync(),
        hasLength(1),
      );
      await SeriesPicks.flush();
    },
  );

  test('a second file from an earlier visit has its lines', () async {
    final folder = testFolder();
    await SeriesPicks.load(File('${folder.path}/picks.json'));
    final file = File('${folder.path}/kept.srt')
      ..writeAsStringSync(
        '1\n00:00:01,000 --> 00:00:02,000\nOne\n\n'
        '2\n00:00:03,000 --> 00:00:04,000\nTwo\n',
      );
    final picks = SeriesPicks.of(2);
    final found = SubtitleTrack.uri(file.path, title: 'Found');
    await lines(_Mpv([]), picks: picks).addSecond(found);
    await picks.keepSubtitle(1, file.readAsBytesSync(), found, second: true);

    final own = lines(_Mpv([track(1, 'eng')]), picks: picks);
    await follow(own);
    expect(own.around('Two', second: true), 'One\nTwo');
    await SeriesPicks.flush();
  });

  test('a tap on a word alone has the app draw the first line', () async {
    final mpv = _Mpv([track(1, 'eng')]);
    options.tapSubtitle = true;
    final own = lines(mpv);
    await follow(own);
    expect(own.appDraws, isTrue);
    expect(mpv.properties['sub-visibility'], 'no');

    options.tapSubtitle = false;
    await own.update();
    expect(mpv.properties['sub-visibility'], 'yes');
  });

  test('the track on the second line can be taken for the first', () async {
    final mpv = _Mpv([track(1, 'eng'), track(2, 'chi')]);
    options.secondSubtitle = 'zh';
    final player = Player(platformPlayer: fake);
    final own = PlayerLines(
      player: player,
      picks: SeriesPicks(),
      useLibass: true,
      learning: () => options,
      mpv: mpv,
    );
    await follow(own);
    expect(mpv.properties['secondary-sid'], '2');

    await player.setSubtitleTrack(const SubtitleTrack('2', null, 'chi'));
    await own.update();
    expect(mpv.properties['sid'], '2');
    expect(mpv.properties['secondary-sid'], 'no');
  });

  test('a line picked by hand is not replaced by a searched one', () {
    final picks = SeriesPicks()
      ..keepSearched('subtitles', {
        'language': 'zh-CN',
        'second': {'language': 'ja'},
      });
    bool wants({bool second = false}) =>
        wantsFoundSubtitle(picks, 1, const [], second: second);
    expect((wants(), wants(second: true)), (true, true));
    picks.second = const TrackPick(language: 'zh');
    expect((wants(), wants(second: true)), (true, false));
    picks.subtitle = const TrackPick(title: '简体中文');
    expect(wants(), isTrue);
    picks.subtitle = const TrackPick(title: 'English');
    expect(wants(), isFalse);
    picks.subtitle = const TrackPick(off: true);
    expect(wants(), isFalse);
  });

  test('headphones taken out over a word card keep the video paused', () async {
    final player = Player(platformPlayer: fake);
    await player.play();
    final own = PlayerLines(
      player: player,
      picks: SeriesPicks(),
      useLibass: false,
      learning: () => options,
      mpv: null,
    );
    own.open(BookLookup.typed('word'));
    expect(player.state.playing, isFalse);
    own.close();
    expect(player.state.playing, isTrue);
    own
      ..open(BookLookup.typed('word'))
      ..stayPaused()
      ..close();
    expect(player.state.playing, isFalse);
  });

  test('lines that are pictures stay with mpv', () async {
    final mpv = _Mpv([
      {'type': 'sub', 'id': 1, 'codec': 'hdmv_pgs_subtitle'},
    ]);
    options.tapSubtitle = true;
    final own = lines(mpv);
    await follow(own);
    expect(own.firstByMpv, isTrue);
    expect(mpv.properties['sub-visibility'], isNull);
  });
}
