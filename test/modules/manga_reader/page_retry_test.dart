import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/subsampling_scale_image_view.dart'
    as ssiv;
import 'package:mangayomi/modules/manga_reader/widgets/reader_page_states.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';

import '../../support/pump_until.dart';
import '../../support/test_paths.dart';

class _CountingProvider extends ImageProvider<Object> {
  int resolved = 0;

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) =>
      Future.value(this);

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) {
    resolved++;
    scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.error(StateError('no page')),
    );
  }
}

void main() {
  testWidgets('retrying a failed page fetches it again rather than reusing the '
      'path of a file that is gone', (tester) async {
    useTestFolders();
    final provider = _CountingProvider();
    final data = UChapDataPreload(null, null, null, null, null, null, null)
      ..resolvedFilePath = '/gone/page.jpg';
    ssiv.SubsamplingImageState? state;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ssiv.SubsamplingScaleImageView(
          image: provider,
          resolvedFilePath: data.resolvedFilePath,
          preloadData: data,
          loadStateChanged: (s) {
            state = s;
            return const SizedBox();
          },
        ),
      ),
    );
    await pumpUntil(tester, () => state?.loadState == ssiv.LoadState.failed);
    expect(state?.loadState, ssiv.LoadState.failed);
    expect(provider.resolved, 0);

    state!.reLoadImage();
    await pumpUntil(tester, () => provider.resolved > 0);

    expect(provider.resolved, 1);
    expect(data.resolvedFilePath, isNull);
  });

  testWidgets('a failed page loads again when the reader comes back to it, and '
      'shows no card while the reader has a new link to try', (tester) async {
    final provider = _CountingProvider();
    final data = UChapDataPreload(null, null, null, null, null, null, null);
    var renewed = true;
    var card = false;
    ssiv.SubsamplingImageState? state;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ReaderPageRecovery(
          recover: (page, error, url) async {
            final again = renewed;
            renewed = false;
            return again;
          },
          retry: (_) {},
          reload: null,
          child: ssiv.SubsamplingScaleImageView(
            image: provider,
            preloadData: data,
            loadStateChanged: (s) {
              state = s;
              card |=
                  s.loadState == ssiv.LoadState.failed && provider.resolved < 2;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => state?.loadState == ssiv.LoadState.failed);
    expect(provider.resolved, 2);
    expect(card, isFalse);
    expect(data.failure, isNotNull);

    data.loadAgain();
    await pumpUntil(tester, () => provider.resolved > 2);
    expect(provider.resolved, 3);
    await pumpUntil(tester, () => state?.loadState == ssiv.LoadState.failed);
  });
}
