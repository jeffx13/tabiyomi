import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:mangayomi/services/anime_extractors/dood_extractor.dart';

void main() {
  test('a Doodstream video plays from its file, not its page', () async {
    final client = MockClient(
      (request) async => switch (request.url.path) {
        '/e/abc' => Response(
          "\$.get('/pass_md5/12-34/secret', function(data) {",
          200,
          request: request,
        ),
        '/pass_md5/12-34/secret' => Response('https://cdn.test/v/', 200),
        _ => Response('', 404),
      },
    );
    final video = (await DoodExtractor(
      client: client,
    ).videosFromUrl('https://dood.test/e/abc')).single;
    expect(video.url, startsWith('https://cdn.test/v/'));
    expect(video.url, contains('?token=secret&expiry='));
    expect(video.headers?['Referer'], 'https://dood.test/');
  });
}
