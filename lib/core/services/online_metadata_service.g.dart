// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'online_metadata_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(onlineMetadataService)
final onlineMetadataServiceProvider = OnlineMetadataServiceProvider._();

final class OnlineMetadataServiceProvider
    extends
        $FunctionalProvider<
          OnlineMetadataService,
          OnlineMetadataService,
          OnlineMetadataService
        >
    with $Provider<OnlineMetadataService> {
  OnlineMetadataServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'onlineMetadataServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$onlineMetadataServiceHash();

  @$internal
  @override
  $ProviderElement<OnlineMetadataService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  OnlineMetadataService create(Ref ref) {
    return onlineMetadataService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OnlineMetadataService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OnlineMetadataService>(value),
    );
  }
}

String _$onlineMetadataServiceHash() =>
    r'79fd633fe62abc633b4012b9995fa66ac15a8f11';
