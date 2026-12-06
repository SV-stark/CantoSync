// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'library_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(libraryService)
final libraryServiceProvider = LibraryServiceProvider._();

final class LibraryServiceProvider
    extends $FunctionalProvider<LibraryService, LibraryService, LibraryService>
    with $Provider<LibraryService> {
  LibraryServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryServiceHash();

  @$internal
  @override
  $ProviderElement<LibraryService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  LibraryService create(Ref ref) {
    return libraryService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LibraryService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LibraryService>(value),
    );
  }
}

String _$libraryServiceHash() => r'520d8a953f94af6bbe68722b303eb101d70e13b0';

@ProviderFor(LibrarySearchQuery)
final librarySearchQueryProvider = LibrarySearchQueryProvider._();

final class LibrarySearchQueryProvider
    extends $NotifierProvider<LibrarySearchQuery, String> {
  LibrarySearchQueryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'librarySearchQueryProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$librarySearchQueryHash();

  @$internal
  @override
  LibrarySearchQuery create() => LibrarySearchQuery();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$librarySearchQueryHash() =>
    r'0ff3f53e7149c3bd55c3bdc6ef3fb047639b8c19';

abstract class _$LibrarySearchQuery extends $Notifier<String> {
  String build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String, String>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String, String>,
              String,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(LibraryGroupingMode)
final libraryGroupingModeProvider = LibraryGroupingModeProvider._();

final class LibraryGroupingModeProvider
    extends $NotifierProvider<LibraryGroupingMode, bool> {
  LibraryGroupingModeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryGroupingModeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryGroupingModeHash();

  @$internal
  @override
  LibraryGroupingMode create() => LibraryGroupingMode();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$libraryGroupingModeHash() =>
    r'7618ee00202489c56ae91e5ee405756aa6a7e339';

abstract class _$LibraryGroupingMode extends $Notifier<bool> {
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

@ProviderFor(LibraryCollectionFilter)
final libraryCollectionFilterProvider = LibraryCollectionFilterProvider._();

final class LibraryCollectionFilterProvider
    extends $NotifierProvider<LibraryCollectionFilter, String?> {
  LibraryCollectionFilterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryCollectionFilterProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryCollectionFilterHash();

  @$internal
  @override
  LibraryCollectionFilter create() => LibraryCollectionFilter();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$libraryCollectionFilterHash() =>
    r'b0d13f35c5ca3add60f3c64d50db961ab2598a17';

abstract class _$LibraryCollectionFilter extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(LibrarySortMode)
final librarySortModeProvider = LibrarySortModeProvider._();

final class LibrarySortModeProvider
    extends $NotifierProvider<LibrarySortMode, LibrarySortOption> {
  LibrarySortModeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'librarySortModeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$librarySortModeHash();

  @$internal
  @override
  LibrarySortMode create() => LibrarySortMode();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LibrarySortOption value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LibrarySortOption>(value),
    );
  }
}

String _$librarySortModeHash() => r'077a22288e9f4dc91f388e0e85ec681ef0d2fca4';

abstract class _$LibrarySortMode extends $Notifier<LibrarySortOption> {
  LibrarySortOption build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<LibrarySortOption, LibrarySortOption>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<LibrarySortOption, LibrarySortOption>,
              LibrarySortOption,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(LibraryStatusFilterMode)
final libraryStatusFilterModeProvider = LibraryStatusFilterModeProvider._();

final class LibraryStatusFilterModeProvider
    extends $NotifierProvider<LibraryStatusFilterMode, LibraryStatusFilter> {
  LibraryStatusFilterModeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryStatusFilterModeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryStatusFilterModeHash();

  @$internal
  @override
  LibraryStatusFilterMode create() => LibraryStatusFilterMode();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LibraryStatusFilter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LibraryStatusFilter>(value),
    );
  }
}

String _$libraryStatusFilterModeHash() =>
    r'4c6dde01cb55aed2d8de0dceddd075bb9c29c22e';

abstract class _$LibraryStatusFilterMode
    extends $Notifier<LibraryStatusFilter> {
  LibraryStatusFilter build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<LibraryStatusFilter, LibraryStatusFilter>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<LibraryStatusFilter, LibraryStatusFilter>,
              LibraryStatusFilter,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Returns a stream of books filtered by search query, collection, status, and sort.
/// Note: Riverpod automatically wraps this Stream in an [AsyncValue].

@ProviderFor(libraryBooks)
final libraryBooksProvider = LibraryBooksProvider._();

/// Returns a stream of books filtered by search query, collection, status, and sort.
/// Note: Riverpod automatically wraps this Stream in an [AsyncValue].

final class LibraryBooksProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<Book>>,
          List<Book>,
          Stream<List<Book>>
        >
    with $FutureModifier<List<Book>>, $StreamProvider<List<Book>> {
  /// Returns a stream of books filtered by search query, collection, status, and sort.
  /// Note: Riverpod automatically wraps this Stream in an [AsyncValue].
  LibraryBooksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryBooksProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryBooksHash();

  @$internal
  @override
  $StreamProviderElement<List<Book>> $createElement($ProviderPointer pointer) =>
      $StreamProviderElement(pointer);

  @override
  Stream<List<Book>> create(Ref ref) {
    return libraryBooks(ref);
  }
}

String _$libraryBooksHash() => r'013b8c0588d806f63190dcb05a9264a953710d94';

@ProviderFor(libraryRecentBooks)
final libraryRecentBooksProvider = LibraryRecentBooksProvider._();

final class LibraryRecentBooksProvider
    extends $FunctionalProvider<List<Book>, List<Book>, List<Book>>
    with $Provider<List<Book>> {
  LibraryRecentBooksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryRecentBooksProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryRecentBooksHash();

  @$internal
  @override
  $ProviderElement<List<Book>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<Book> create(Ref ref) {
    return libraryRecentBooks(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<Book> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<Book>>(value),
    );
  }
}

String _$libraryRecentBooksHash() =>
    r'835e69e4d5b392abd406aec0e5a3b8a22ebe91d8';

@ProviderFor(libraryCollections)
final libraryCollectionsProvider = LibraryCollectionsProvider._();

final class LibraryCollectionsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<String>>,
          List<String>,
          Stream<List<String>>
        >
    with $FutureModifier<List<String>>, $StreamProvider<List<String>> {
  LibraryCollectionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryCollectionsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryCollectionsHash();

  @$internal
  @override
  $StreamProviderElement<List<String>> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<List<String>> create(Ref ref) {
    return libraryCollections(ref);
  }
}

String _$libraryCollectionsHash() =>
    r'6bcd95789e12a9dd9ef71fc02638db6abdfa783e';

@ProviderFor(libraryCollectionCounts)
final libraryCollectionCountsProvider = LibraryCollectionCountsProvider._();

final class LibraryCollectionCountsProvider
    extends
        $FunctionalProvider<
          AsyncValue<({Map<String, int> counts, int total})>,
          ({Map<String, int> counts, int total}),
          Stream<({Map<String, int> counts, int total})>
        >
    with
        $FutureModifier<({Map<String, int> counts, int total})>,
        $StreamProvider<({Map<String, int> counts, int total})> {
  LibraryCollectionCountsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryCollectionCountsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryCollectionCountsHash();

  @$internal
  @override
  $StreamProviderElement<({Map<String, int> counts, int total})> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<({Map<String, int> counts, int total})> create(Ref ref) {
    return libraryCollectionCounts(ref);
  }
}

String _$libraryCollectionCountsHash() =>
    r'22c0619ef8e498c5cd2c7cd2ff45dbb4895d8155';

@ProviderFor(libraryGroupedBooks)
final libraryGroupedBooksProvider = LibraryGroupedBooksProvider._();

final class LibraryGroupedBooksProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<String, List<Book>>>,
          Map<String, List<Book>>,
          FutureOr<Map<String, List<Book>>>
        >
    with
        $FutureModifier<Map<String, List<Book>>>,
        $FutureProvider<Map<String, List<Book>>> {
  LibraryGroupedBooksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'libraryGroupedBooksProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$libraryGroupedBooksHash();

  @$internal
  @override
  $FutureProviderElement<Map<String, List<Book>>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Map<String, List<Book>>> create(Ref ref) {
    return libraryGroupedBooks(ref);
  }
}

String _$libraryGroupedBooksHash() =>
    r'9fde527d6a097138008fdc58876b0abcdd274f21';
