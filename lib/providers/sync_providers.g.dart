// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(Synching)
final synchingProvider = SynchingFamily._();

final class SynchingProvider
    extends $NotifierProvider<Synching, SyncPreference> {
  SynchingProvider._({
    required SynchingFamily super.from,
    required int? super.argument,
  }) : super(
         retry: null,
         name: r'synchingProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$synchingHash();

  @override
  String toString() {
    return r'synchingProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  Synching create() => Synching();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SyncPreference value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SyncPreference>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SynchingProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$synchingHash() => r'daf2ee4373713a889059f56fa620f3e81cefd165';

final class SynchingFamily extends $Family
    with
        $ClassFamilyOverride<
          Synching,
          SyncPreference,
          SyncPreference,
          SyncPreference,
          int?
        > {
  SynchingFamily._()
    : super(
        retry: null,
        name: r'synchingProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  SynchingProvider call({required int? syncId}) =>
      SynchingProvider._(argument: syncId, from: this);

  @override
  String toString() => r'synchingProvider';
}

abstract class _$Synching extends $Notifier<SyncPreference> {
  late final _$args = ref.$arg as int?;
  int? get syncId => _$args;

  SyncPreference build({required int? syncId});
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SyncPreference, SyncPreference>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SyncPreference, SyncPreference>,
              SyncPreference,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(syncId: _$args));
  }
}

@ProviderFor(RestoreSyncGuard)
final restoreSyncGuardProvider = RestoreSyncGuardProvider._();

final class RestoreSyncGuardProvider
    extends $NotifierProvider<RestoreSyncGuard, bool> {
  RestoreSyncGuardProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'restoreSyncGuardProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$restoreSyncGuardHash();

  @$internal
  @override
  RestoreSyncGuard create() => RestoreSyncGuard();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$restoreSyncGuardHash() => r'8c485395cf7900577bcc36f5db29b9a7794ad807';

abstract class _$RestoreSyncGuard extends $Notifier<bool> {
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
