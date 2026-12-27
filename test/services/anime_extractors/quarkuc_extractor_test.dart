import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/anime_extractors/quarkuc_extractor.dart';

Item _item(String name, String id, {String token = 'tok'}) => Item()
  ..cloudDriveType = CloudDriveType.quark
  ..fileId = id
  ..name = name
  ..size = '0'
  ..shareId = 'share'
  ..shareToken = 'st+/='
  ..shareFileToken = token;

void main() {
  group('__puus refresh', () {
    test('takes __puus even when another cookie comes first', () {
      expect(
        extractPuus(
          'other=1; Path=/, __puus=new; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Secure',
        ),
        '__puus=new',
      );
      expect(extractPuus('other=1; Path=/'), isNull);
    });

    test('replaces or appends only the __puus pair', () {
      expect(
        replacePuus('a=1; __puus=old; b=2', '__puus=new'),
        'a=1; __puus=new; b=2',
      );
      expect(replacePuus('a=1', '__puus=new'), 'a=1; __puus=new');
    });
  });

  group('episode list', () {
    final extractor = QuarkUcExtractor()..cloudDriveType = CloudDriveType.quark;

    test(
      'keeps names with delimiter characters and attaches matching subtitles',
      () async {
        final eps = await extractor.getVodFile(
          [_item(r'C++ $1.mkv', 'v1')],
          [_item(r'C++ $1.srt', 's1', token: 'subtok')],
        );
        expect(eps.single['name'], contains(r'C++ $1'));
        final parts = eps.single['url']!.split('++');
        expect(parts.sublist(0, 2), ['quark', 'v1']);
        expect(Uri.decodeComponent(parts[4]), 'st+/=');
        final sub = parts[5].split('@@@');
        expect(Uri.decodeComponent(sub[0]), r'C++ $1');
        expect(sub.sublist(2), ['s1', 'subtok']);
      },
    );

    test('E1 is not given what belongs to E10', () async {
      final eps = await extractor.getVodFile(
        [_item('Show E1.mkv', 'v1'), _item('Show E10.mkv', 'v10')],
        [_item('Show E1.zh.srt', 's1'), _item('Show E10.srt', 's10')],
      );
      expect(
        [
          for (final ep in eps)
            for (final sub in ep['url']!.split('++')[5].split('+'))
              sub.split('@@@')[2],
        ],
        ['s1', 's10'],
      );
    });

    test('attaches no subtitle that does not match the episode', () async {
      final eps = await extractor.getVodFile(
        [_item('ep1.mkv', 'v1')],
        [_item('other.srt', 's1')],
      );
      expect(eps.single['url']!.split('++'), hasLength(5));
    });
  });

  test('a share is read out of its address, with its password', () {
    final quark = QuarkUcExtractor()..cloudDriveType = CloudDriveType.quark;
    final uc = QuarkUcExtractor()..cloudDriveType = CloudDriveType.uc;
    expect(quark.getShareData('https://pan.quark.cn/s/ab12?pwd=x%2By#/list'), {
      'shareId': 'ab12',
      'folderId': '0',
      'sharePwd': 'x+y',
    });
    expect(uc.getShareData('https://drive.uc.cn/s/cd34?public=1'), {
      'shareId': 'cd34',
      'folderId': '0',
    });
    expect(uc.getShareData('https://pan.quark.cn/s/ab12'), isNull);
  });

  group('share token', () {
    test('a token the drive rejects is fetched again once', () async {
      final extractor = _FakeDrive(rejected: {'old'});
      final videos = [];
      await extractor.getFilesByShareUrl(
        {'shareId': 'share', 'folderId': '0'},
        videos,
        [],
      );
      expect(extractor.tokensFetched, 2);
      expect(videos.single.name, 'ep1.mkv');
      expect(videos.single.shareToken, 'new');
    });

    test('a token rejected again is not fetched a third time', () async {
      final extractor = _FakeDrive(rejected: {'old', 'new'});
      await expectLater(
        extractor.getFilesByShareUrl(
          {'shareId': 'share', 'folderId': '0'},
          [],
          [],
        ),
        throwsA(isA<QuarkUcException>()),
      );
      expect(extractor.tokensFetched, 2);
    });
  });
}

class _FakeDrive extends QuarkUcExtractor {
  _FakeDrive({required this.rejected}) {
    cloudDriveType = CloudDriveType.quark;
  }

  final Set<String> rejected;
  int tokensFetched = 0;

  @override
  Future<Map<String, dynamic>> api(
    String url,
    dynamic data,
    String method,
  ) async {
    if (url.startsWith('share/sharepage/token')) {
      return {
        'data': {'stoken': tokensFetched++ == 0 ? 'old' : 'new'},
      };
    }
    final token = Uri.parse(url).queryParameters['stoken'];
    if (rejected.contains(token)) throw QuarkUcException('stoken expired');
    return {
      'data': {
        'list': [
          {
            'fid': 'v1',
            'file': true,
            'obj_category': 'video',
            'size': 10 * 1024 * 1024,
            'file_name': 'ep1.mkv',
          },
        ],
      },
      'metadata': {'_total': 1},
    };
  }
}
