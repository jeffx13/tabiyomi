// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'isar_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(getMangaDetailStream)
final getMangaDetailStreamProvider = GetMangaDetailStreamFamily._();

final class GetMangaDetailStreamProvider
    extends $FunctionalProvider<AsyncValue<Manga?>, Manga?, Stream<Manga?>>
    with $FutureModifier<Manga?>, $StreamProvider<Manga?> {
  GetMangaDetailStreamProvider._({
    required GetMangaDetailStreamFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'getMangaDetailStreamProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$getMangaDetailStreamHash();

  @override
  String toString() {
    return r'getMangaDetailStreamProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<Manga?> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<Manga?> create(Ref ref) {
    final argument = this.argument as int;
    return getMangaDetailStream(ref, mangaId: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is GetMangaDetailStreamProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$getMangaDetailStreamHash() =>
    r'03dc6231218ca8c0f8bef31ae9b06270b0d242e9';

final class GetMangaDetailStreamFamily extends $Family
    with $FunctionalFamilyOverride<Stream<Manga?>, int> {
  GetMangaDetailStreamFamily._()
    : super(
        retry: null,
        name: r'getMangaDetailStreamProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  GetMangaDetailStreamProvider call({required int mangaId}) =>
      GetMangaDetailStreamProvider._(argument: mangaId, from: this);

  @override
  String toString() => r'getMangaDetailStreamProvider';
}

@ProviderFor(getChaptersStream)
final getChaptersStreamProvider = GetChaptersStreamFamily._();

final class GetChaptersStreamProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<Chapter>>,
          List<Chapter>,
          Stream<List<Chapter>>
        >
    with $FutureModifier<List<Chapter>>, $StreamProvider<List<Chapter>> {
  GetChaptersStreamProvider._({
    required GetChaptersStreamFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'getChaptersStreamProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$getChaptersStreamHash();

  @override
  String toString() {
    return r'getChaptersStreamProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<List<Chapter>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<Chapter>> create(Ref ref) {
    final argument = this.argument as int;
    return getChaptersStream(ref, mangaId: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is GetChaptersStreamProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$getChaptersStreamHash() => r'c66f2dd4e71b1dce03bdc89986f692f021d2b824';

final class GetChaptersStreamFamily extends $Family
    with $FunctionalFamilyOverride<Stream<List<Chapter>>, int> {
  GetChaptersStreamFamily._()
    : super(
        retry: null,
        name: r'getChaptersStreamProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  GetChaptersStreamProvider call({required int mangaId}) =>
      GetChaptersStreamProvider._(argument: mangaId, from: this);

  @override
  String toString() => r'getChaptersStreamProvider';
}

@ProviderFor(chapterChanges)
final chapterChangesProvider = ChapterChangesFamily._();

final class ChapterChangesProvider
    extends $FunctionalProvider<AsyncValue<int>, int, Stream<int>>
    with $FutureModifier<int>, $StreamProvider<int> {
  ChapterChangesProvider._({
    required ChapterChangesFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'chapterChangesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$chapterChangesHash();

  @override
  String toString() {
    return r'chapterChangesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<int> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<int> create(Ref ref) {
    final argument = this.argument as int;
    return chapterChanges(ref, mangaId: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ChapterChangesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$chapterChangesHash() => r'10c8c489142bfbd5ab8dac37c06bf21d3e808969';

final class ChapterChangesFamily extends $Family
    with $FunctionalFamilyOverride<Stream<int>, int> {
  ChapterChangesFamily._()
    : super(
        retry: null,
        name: r'chapterChangesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  ChapterChangesProvider call({required int mangaId}) =>
      ChapterChangesProvider._(argument: mangaId, from: this);

  @override
  String toString() => r'chapterChangesProvider';
}

@ProviderFor(historyChanges)
final historyChangesProvider = HistoryChangesFamily._();

final class HistoryChangesProvider
    extends $FunctionalProvider<AsyncValue<int>, int, Stream<int>>
    with $FutureModifier<int>, $StreamProvider<int> {
  HistoryChangesProvider._({
    required HistoryChangesFamily super.from,
    required int super.argument,
  }) : super(
         retry: null,
         name: r'historyChangesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$historyChangesHash();

  @override
  String toString() {
    return r'historyChangesProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $StreamProviderElement<int> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<int> create(Ref ref) {
    final argument = this.argument as int;
    return historyChanges(ref, mangaId: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is HistoryChangesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$historyChangesHash() => r'23de755b72c56e1f84e42e6c300fdc1da85d3142';

final class HistoryChangesFamily extends $Family
    with $FunctionalFamilyOverride<Stream<int>, int> {
  HistoryChangesFamily._()
    : super(
        retry: null,
        name: r'historyChangesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  HistoryChangesProvider call({required int mangaId}) =>
      HistoryChangesProvider._(argument: mangaId, from: this);

  @override
  String toString() => r'historyChangesProvider';
}
