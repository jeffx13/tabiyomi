import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/download_manager/subtitle_download.dart';

import '../../support/test_paths.dart';

void main() {
  test('names are safe, keep the extension and stay apart', () {
    expect(
      subtitleFileNames([
        Track(label: 'English / CC', file: 'https://a.test/en.vtt?x=1'),
        Track(label: 'English', file: 'https://a.test/en'),
        Track(label: 'english', file: 'https://a.test/en2'),
        Track(label: 'Spanish: LatAm', file: 'WEBVTT\n\n'),
        Track(label: '', file: 'https://a.test/x.ass'),
      ]),
      [
        'English _ CC.vtt',
        'English.srt',
        'english 2.srt',
        'Spanish_ LatAm.srt',
        'subtitle.ass',
      ],
    );
  });

  test(
    'a failing track does not stop the others and no folder is nested',
    () async {
      final dir = testFolder();
      final logs = <String>[];
      final all = await downloadSubtitles(
        [Track(label: 'a/b', file: 'bad'), Track(label: 'good', file: 'ok')],
        dir.path,
        (file) async {
          if (file == 'bad') throw StateError('offline');
          return [1, 2, 3];
        },
        logs.add,
        wanted: () => true,
      );
      expect(dir.listSync().map((e) => e.uri.pathSegments.last), ['good.srt']);
      expect(logs, hasLength(2));
      expect(all, isFalse);
    },
  );

  test('nothing is written once the download was deleted', () async {
    final dir = testFolder();
    var wanted = true;
    final all = await downloadSubtitles(
      [Track(label: 'one', file: '1'), Track(label: 'two', file: '2')],
      '${dir.path}/film_subtitles',
      (file) async {
        wanted = file == '1';
        return [1, 2, 3];
      },
      (_) {},
      wanted: () => wanted,
    );
    expect(all, isFalse);
    expect(
      Directory('${dir.path}/film_subtitles')
          .listSync()
          .map((e) => e.uri.pathSegments.last),
      ['one.srt'],
    );
  });
}
