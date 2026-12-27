// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'track_state_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(TrackState)
final trackStateProvider = TrackStateFamily._();

final class TrackStateProvider extends $NotifierProvider<TrackState, Track> {
  TrackStateProvider._({
    required TrackStateFamily super.from,
    required ({Track? track, ItemType? itemType, dynamic widgetRef})
    super.argument,
  }) : super(
         retry: null,
         name: r'trackStateProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$trackStateHash();

  @override
  String toString() {
    return r'trackStateProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  TrackState create() => TrackState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Track value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Track>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TrackStateProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$trackStateHash() => r'c5b9d10c786d770a0b1015958971e2566cc824ac';

final class TrackStateFamily extends $Family
    with
        $ClassFamilyOverride<
          TrackState,
          Track,
          Track,
          Track,
          ({Track? track, ItemType? itemType, dynamic widgetRef})
        > {
  TrackStateFamily._()
    : super(
        retry: null,
        name: r'trackStateProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  TrackStateProvider call({
    Track? track,
    required ItemType? itemType,
    required dynamic widgetRef,
  }) => TrackStateProvider._(
    argument: (track: track, itemType: itemType, widgetRef: widgetRef),
    from: this,
  );

  @override
  String toString() => r'trackStateProvider';
}

abstract class _$TrackState extends $Notifier<Track> {
  late final _$args =
      ref.$arg as ({Track? track, ItemType? itemType, dynamic widgetRef});
  Track? get track => _$args.track;
  ItemType? get itemType => _$args.itemType;
  dynamic get widgetRef => _$args.widgetRef;

  Track build({
    Track? track,
    required ItemType? itemType,
    required dynamic widgetRef,
  });
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Track, Track>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Track, Track>,
              Track,
              Object?,
              Object?
            >;
    return element.handleCreate(
      ref,
      () => build(
        track: _$args.track,
        itemType: _$args.itemType,
        widgetRef: _$args.widgetRef,
      ),
    );
  }
}

/// The tracker whose lists were looked at last.

@ProviderFor(LastTracker)
final lastTrackerProvider = LastTrackerProvider._();

final class LastTrackerProvider extends $NotifierProvider<LastTracker, int?> {
  LastTrackerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lastTrackerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lastTrackerHash();

  @$internal
  @override
  LastTracker create() => LastTracker();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$lastTrackerHash() => r'655848285e989d8061404d3e2142ea4d6a64db85';

abstract class _$LastTracker extends $Notifier<int?> {
  int? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int?, int?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int?, int?>,
              int?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
