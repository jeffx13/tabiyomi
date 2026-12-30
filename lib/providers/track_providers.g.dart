// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'track_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(UpdateProgressAfterReadingState)
final updateProgressAfterReadingStateProvider =
    UpdateProgressAfterReadingStateProvider._();

final class UpdateProgressAfterReadingStateProvider
    extends $NotifierProvider<UpdateProgressAfterReadingState, bool> {
  UpdateProgressAfterReadingStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updateProgressAfterReadingStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updateProgressAfterReadingStateHash();

  @$internal
  @override
  UpdateProgressAfterReadingState create() => UpdateProgressAfterReadingState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$updateProgressAfterReadingStateHash() =>
    r'637b5b373d7716a885af549e36bc4306f57ef2fe';

abstract class _$UpdateProgressAfterReadingState extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
