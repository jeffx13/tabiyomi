// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'add_torrent.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(addTorrentFromUrlOrFromFile)
final addTorrentFromUrlOrFromFileProvider =
    AddTorrentFromUrlOrFromFileFamily._();

final class AddTorrentFromUrlOrFromFileProvider
    extends $FunctionalProvider<AsyncValue<dynamic>, dynamic, FutureOr<dynamic>>
    with $FutureModifier<dynamic>, $FutureProvider<dynamic> {
  AddTorrentFromUrlOrFromFileProvider._({
    required AddTorrentFromUrlOrFromFileFamily super.from,
    required (Manga?, {String? url}) super.argument,
  }) : super(
         retry: null,
         name: r'addTorrentFromUrlOrFromFileProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$addTorrentFromUrlOrFromFileHash();

  @override
  String toString() {
    return r'addTorrentFromUrlOrFromFileProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<dynamic> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<dynamic> create(Ref ref) {
    final argument = this.argument as (Manga?, {String? url});
    return addTorrentFromUrlOrFromFile(ref, argument.$1, url: argument.url);
  }

  @override
  bool operator ==(Object other) {
    return other is AddTorrentFromUrlOrFromFileProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$addTorrentFromUrlOrFromFileHash() =>
    r'ed41029df10ab600639fd7fa0b6152c6c9f460af';

final class AddTorrentFromUrlOrFromFileFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<dynamic>, (Manga?, {String? url})> {
  AddTorrentFromUrlOrFromFileFamily._()
    : super(
        retry: null,
        name: r'addTorrentFromUrlOrFromFileProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  AddTorrentFromUrlOrFromFileProvider call(Manga? mManga, {String? url}) =>
      AddTorrentFromUrlOrFromFileProvider._(
        argument: (mManga, url: url),
        from: this,
      );

  @override
  String toString() => r'addTorrentFromUrlOrFromFileProvider';
}
