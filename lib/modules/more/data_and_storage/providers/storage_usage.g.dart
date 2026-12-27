// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'storage_usage.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(storageUsage)
final storageUsageProvider = StorageUsageProvider._();

final class StorageUsageProvider
    extends
        $FunctionalProvider<
          AsyncValue<StorageUsage>,
          StorageUsage,
          FutureOr<StorageUsage>
        >
    with $FutureModifier<StorageUsage>, $FutureProvider<StorageUsage> {
  StorageUsageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'storageUsageProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$storageUsageHash();

  @$internal
  @override
  $FutureProviderElement<StorageUsage> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<StorageUsage> create(Ref ref) {
    return storageUsage(ref);
  }
}

String _$storageUsageHash() => r'238a4d05c9d6c5c66c7533c524452f7b9591b6d5';
