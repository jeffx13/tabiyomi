// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'updates_last_seen_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(UpdatesLastSeenState)
final updatesLastSeenStateProvider = UpdatesLastSeenStateProvider._();

final class UpdatesLastSeenStateProvider
    extends $NotifierProvider<UpdatesLastSeenState, int> {
  UpdatesLastSeenStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updatesLastSeenStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updatesLastSeenStateHash();

  @$internal
  @override
  UpdatesLastSeenState create() => UpdatesLastSeenState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$updatesLastSeenStateHash() =>
    r'0d9ea415cbeed2217a98fb3c63a54c353a1bae69';

abstract class _$UpdatesLastSeenState extends $Notifier<int> {
  int build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
