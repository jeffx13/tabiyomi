// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'read_aloud.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(ReadAloud)
final readAloudProvider = ReadAloudProvider._();

final class ReadAloudProvider extends $NotifierProvider<ReadAloud, Spoken?> {
  ReadAloudProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'readAloudProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$readAloudHash();

  @$internal
  @override
  ReadAloud create() => ReadAloud();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Spoken? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Spoken?>(value),
    );
  }
}

String _$readAloudHash() => r'bf35a100463e80c0f8e762c82bed27927713e3d6';

abstract class _$ReadAloud extends $Notifier<Spoken?> {
  Spoken? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Spoken?, Spoken?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Spoken?, Spoken?>,
              Spoken?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
