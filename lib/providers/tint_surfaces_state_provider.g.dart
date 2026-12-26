// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'tint_surfaces_state_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(TintSurfacesState)
final tintSurfacesStateProvider = TintSurfacesStateProvider._();

final class TintSurfacesStateProvider
    extends $NotifierProvider<TintSurfacesState, bool> {
  TintSurfacesStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tintSurfacesStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tintSurfacesStateHash();

  @$internal
  @override
  TintSurfacesState create() => TintSurfacesState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tintSurfacesStateHash() => r'bca6656dcad0a184880f3d91d2813e3e7cb1f63d';

abstract class _$TintSurfacesState extends $Notifier<bool> {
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
