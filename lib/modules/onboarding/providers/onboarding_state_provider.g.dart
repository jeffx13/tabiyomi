// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'onboarding_state_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(OnboardingCompletedState)
final onboardingCompletedStateProvider = OnboardingCompletedStateProvider._();

final class OnboardingCompletedStateProvider
    extends $NotifierProvider<OnboardingCompletedState, bool> {
  OnboardingCompletedStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'onboardingCompletedStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$onboardingCompletedStateHash();

  @$internal
  @override
  OnboardingCompletedState create() => OnboardingCompletedState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$onboardingCompletedStateHash() =>
    r'762854e31b6c411f43c26cc3ab7a42275cacd4dd';

abstract class _$OnboardingCompletedState extends $Notifier<bool> {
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
