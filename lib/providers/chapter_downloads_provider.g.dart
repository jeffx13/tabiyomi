// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'chapter_downloads_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(downloadedChapterIds)
final downloadedChapterIdsProvider = DownloadedChapterIdsProvider._();

final class DownloadedChapterIdsProvider
    extends
        $FunctionalProvider<AsyncValue<Set<int>>, Set<int>, Stream<Set<int>>>
    with $FutureModifier<Set<int>>, $StreamProvider<Set<int>> {
  DownloadedChapterIdsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'downloadedChapterIdsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$downloadedChapterIdsHash();

  @$internal
  @override
  $StreamProviderElement<Set<int>> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<Set<int>> create(Ref ref) {
    return downloadedChapterIds(ref);
  }
}

String _$downloadedChapterIdsHash() =>
    r'65a652cb30e42b989e2e67eb9dae24992afe26f1';

@ProviderFor(pendingDownloads)
final pendingDownloadsProvider = PendingDownloadsProvider._();

final class PendingDownloadsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<int, Download>>,
          Map<int, Download>,
          Stream<Map<int, Download>>
        >
    with
        $FutureModifier<Map<int, Download>>,
        $StreamProvider<Map<int, Download>> {
  PendingDownloadsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pendingDownloadsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pendingDownloadsHash();

  @$internal
  @override
  $StreamProviderElement<Map<int, Download>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<Map<int, Download>> create(Ref ref) {
    return pendingDownloads(ref);
  }
}

String _$pendingDownloadsHash() => r'b6c4e53a2a2d06ddf3c085809bb432f031d35474';
