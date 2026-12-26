// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'logs_state.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(LogsState)
final logsStateProvider = LogsStateProvider._();

final class LogsStateProvider extends $NotifierProvider<LogsState, bool> {
  LogsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'logsStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$logsStateHash();

  @$internal
  @override
  LogsState create() => LogsState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$logsStateHash() => r'a8269251c224aabd92b038ef45d40b3a3d834d7a';

abstract class _$LogsState extends $Notifier<bool> {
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
