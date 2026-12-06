import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/library/data/library_service.dart';
import 'package:canto_sync/core/services/playback_state.dart';
import 'package:canto_sync/core/services/playback_sync_service.dart';
import 'package:canto_sync/core/services/app_settings_service.dart';
import 'package:canto_sync/features/library/ui/metadata_editor.dart';
import 'package:canto_sync/features/library/ui/book_info_dialog.dart';
import 'package:canto_sync/core/constants/app_constants.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:canto_sync/core/data/keyboard_shortcuts.dart';
import 'package:canto_sync/core/services/keyboard_shortcuts_service.dart';
import 'package:canto_sync/core/ui/theme/semantic_colors.dart';

part 'library_screen.g.dart';

@riverpod
class LibraryViewMode extends _$LibraryViewMode {
  @override
  bool build() => true;
  void toggle() => state = !state;
}

@riverpod
class LibrarySelection extends _$LibrarySelection {
  @override
  ({bool enabled, Set<String> paths}) build() =>
      (enabled: false, paths: const {});

  void toggleMode() {
    state = (enabled: !state.enabled, paths: const {});
  }

  void togglePath(String path) {
    final next = Set<String>.from(state.paths);
    if (!next.add(path)) {
      next.remove(path);
    }
    state = (enabled: state.enabled, paths: next);
  }

  void clear() {
    state = (enabled: false, paths: const {});
  }
}

class LibraryScreen extends HookConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booksAsync = ref.watch(libraryBooksProvider);
    final viewMode = ref.watch(libraryViewModeProvider);
    final isGroupingEnabled = ref.watch(libraryGroupingModeProvider);
    final selectedCollection = ref.watch(libraryCollectionFilterProvider);
    final collectionsAsync = ref.watch(libraryCollectionsProvider);
    final sortOption = ref.watch(librarySortModeProvider);
    final statusFilter = ref.watch(libraryStatusFilterModeProvider);
    final hasMiniPlayer =
        ref.watch(playbackStateProvider.select((s) => s.currentPath)) != null;
    final selection = ref.watch(librarySelectionProvider);
    final collectionStats = ref.watch(libraryCollectionCountsProvider).value;
    final isSidebarCollapsed = useState(false);
    final isDragHovering = useState(false);

    final sortedCollections = collectionsAsync.maybeWhen(
      data: (c) => c,
      orElse: () => <String>[],
    );

    // Watch first, then seed the controller from the watched value. Reading
    // the query with ref.read here and re-watching immediately after gave two
    // sources of truth and violated the no-read-in-build rule.
    final searchQuery = ref.watch(librarySearchQueryProvider);
    final searchController = useTextEditingController(text: searchQuery);
    useEffect(() {
      if (searchController.text != searchQuery) {
        searchController.text = searchQuery;
      }
      return null;
    }, [searchQuery]);

    final searchFocusNode = useFocusNode();
    useEffect(() {
      // Held in a local so the dispose path is guaranteed to unregister the
      // exact closures that were registered. The previous effect captured
      // fresh closures on every rebuild while the cleanup list was empty, so
      // each rebuild appended another live callback and leaked the old ones.
      final callbacks = ref.read(shortcutActionCallbacksProvider);

      void onFocusSearch() => searchFocusNode.requestFocus();
      void onToggleViewMode() {
        ref.read(libraryViewModeProvider.notifier).toggle();
      }

      callbacks.register(ShortcutAction.focusSearch, onFocusSearch);
      callbacks.register(ShortcutAction.toggleViewMode, onToggleViewMode);

      return () {
        callbacks.unregister(ShortcutAction.focusSearch, onFocusSearch);
        callbacks.unregister(ShortcutAction.toggleViewMode, onToggleViewMode);
      };
    }, const []);

    Future<void> pickFolder() async {
      final selectedUri = await FilePicker.pickDirectory();
      final selectedDirectory = selectedUri?.toFilePath();
      if (selectedDirectory != null) {
        ref
            .read(appSettingsProvider.notifier)
            .addLibraryPath(selectedDirectory);
      }
    }

    final isScanning = useState(false);

    Future<void> rescanLibrary() async {
      if (isScanning.value) return;
      isScanning.value = true;
      displayInfoBar(
        context,
        builder: (context, close) => InfoBar(
          title: const Text('Scanning Library...'),
          content: const Text('Updating books and metadata'),
          action: IconButton(
            icon: const Icon(FluentIcons.clear),
            onPressed: close,
          ),
          severity: InfoBarSeverity.info,
        ),
      );

      try {
        await ref.read(libraryServiceProvider).rescanLibraries();
      } finally {
        if (context.mounted) {
          isScanning.value = false;
        }
      }

      if (context.mounted) {
        displayInfoBar(
          context,
          builder: (context, close) => InfoBar(
            title: const Text('Scan Complete'),
            content: const Text('Library updated successfully'),
            action: IconButton(
              icon: const Icon(FluentIcons.clear),
              onPressed: close,
            ),
            severity: InfoBarSeverity.success,
          ),
        );
      }
    }

    return ScaffoldPage(
      header: PageHeader(
        title: Text(selectedCollection ?? 'Library'),
        commandBar: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 240,
              child: TextBox(
                controller: searchController,
                focusNode: searchFocusNode,
                placeholder: 'Search title, author, series...',
                prefix: const Padding(
                  padding: EdgeInsets.only(left: 8.0),
                  child: Icon(FluentIcons.search, size: 14),
                ),
                suffix: searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(FluentIcons.clear, size: 10),
                        onPressed: () {
                          searchController.clear();
                          ref
                              .read(librarySearchQueryProvider.notifier)
                              .setQuery('');
                        },
                      )
                    : null,
                onChanged: (value) => ref
                    .read(librarySearchQueryProvider.notifier)
                    .setQuery(value),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: isSidebarCollapsed.value
                  ? 'Show Collections'
                  : 'Hide Collections',
              child: IconButton(
                icon: Icon(
                  FluentIcons.side_panel,
                  color: !isSidebarCollapsed.value
                      ? FluentTheme.of(context).accentColor
                      : null,
                ),
                onPressed: () =>
                    isSidebarCollapsed.value = !isSidebarCollapsed.value,
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Toggle View Mode',
              child: IconButton(
                icon: Icon(viewMode ? FluentIcons.list : FluentIcons.view_all),
                onPressed: () =>
                    ref.read(libraryViewModeProvider.notifier).toggle(),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Toggle Grouping by Series',
              child: IconButton(
                icon: Icon(
                  isGroupingEnabled
                      ? FluentIcons.group_list
                      : FluentIcons.bulleted_list,
                  color: isGroupingEnabled
                      ? FluentTheme.of(context).accentColor
                      : null,
                ),
                onPressed: () =>
                    ref.read(libraryGroupingModeProvider.notifier).toggle(),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: selection.enabled ? 'Exit Selection' : 'Select Books',
              child: IconButton(
                icon: Icon(
                  FluentIcons.multi_select,
                  color: selection.enabled
                      ? FluentTheme.of(context).accentColor
                      : null,
                ),
                onPressed: () =>
                    ref.read(librarySelectionProvider.notifier).toggleMode(),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Rescan Library',
              child: IconButton(
                icon: const Icon(FluentIcons.refresh),
                onPressed: isScanning.value ? null : rescanLibrary,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: pickFolder,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(FluentIcons.add, size: 12),
                  SizedBox(width: 6),
                  Text('Add Folder'),
                ],
              ),
            ),
          ],
        ),
      ),
      content: Row(
        children: [
          if (!isSidebarCollapsed.value) ...[
            _Sidebar(
              selectedCollection: selectedCollection,
              sortedCollections: sortedCollections,
              totalBooks: collectionStats?.total,
              collectionCounts: collectionStats?.counts ?? const {},
              bottomPadding: hasMiniPlayer
                  ? AppConstants.miniPlayerClearance
                  : 8,
            ),
            const Divider(direction: Axis.vertical),
          ],
          Expanded(
            child: DropTarget(
              onDragEntered: (_) => isDragHovering.value = true,
              onDragExited: (_) => isDragHovering.value = false,
              onDragDone: (detail) async {
                isDragHovering.value = false;
                final files = detail.files;
                if (files.isEmpty) return;
                final libraryService = ref.read(libraryServiceProvider);
                final settingsNotifier = ref.read(appSettingsProvider.notifier);
                int totalAdded = 0;
                for (final file in files) {
                  if (await Directory(file.path).exists()) {
                    settingsNotifier.addLibraryPath(file.path);
                    final added = await libraryService.scanDirectory(file.path);
                    totalAdded += added.length;
                  } else if (await File(file.path).exists()) {
                    await libraryService.importSingleFile(file.path);
                    totalAdded++;
                  }
                }
                if (context.mounted) {
                  if (totalAdded > 0) {
                    displayInfoBar(
                      context,
                      builder: (context, close) => InfoBar(
                        title: const Text('Import Complete'),
                        content: Text(
                          'Successfully imported $totalAdded audiobook(s).',
                        ),
                        action: IconButton(
                          icon: const Icon(FluentIcons.clear),
                          onPressed: close,
                        ),
                        severity: InfoBarSeverity.success,
                      ),
                    );
                  } else {
                    displayInfoBar(
                      context,
                      builder: (context, close) => InfoBar(
                        title: const Text('Import Notice'),
                        content: const Text(
                          'No new audiobooks found in the dragged items.',
                        ),
                        action: IconButton(
                          icon: const Icon(FluentIcons.clear),
                          onPressed: close,
                        ),
                        severity: InfoBarSeverity.warning,
                      ),
                    );
                  }
                }
              },
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FilterSortBar(
                        bookCount: booksAsync.value?.length,
                        sortOption: sortOption,
                        statusFilter: statusFilter,
                      ),
                      if (selection.enabled)
                        _BatchActionBar(
                          selectedPaths: selection.paths.toList(),
                        ),
                      const _RecentsRow(),
                      Expanded(
                        child: Skeletonizer(
                          enabled: booksAsync.isLoading,
                          child: isGroupingEnabled
                              ? _GroupedView(
                                  viewMode: viewMode,
                                  bottomPadding: hasMiniPlayer
                                      ? AppConstants.miniPlayerClearance
                                      : 16,
                                )
                              : booksAsync.maybeWhen(
                                  data: (books) {
                                    if (books.isEmpty) {
                                      return _EmptyState(
                                        onAddFolder: pickFolder,
                                      );
                                    }
                                    return _BookList(
                                      books: books,
                                      isGridView: viewMode,
                                      bottomPadding: hasMiniPlayer
                                          ? AppConstants.miniPlayerClearance
                                          : 16,
                                    );
                                  },
                                  orElse: () =>
                                      const Center(child: ProgressRing()),
                                ),
                        ),
                      ),
                    ],
                  ),
                  if (isDragHovering.value)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Container(
                          margin: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: FluentTheme.of(
                              context,
                            ).accentColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: FluentTheme.of(context).accentColor,
                              width: 2,
                            ),
                          ),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  FluentIcons.download,
                                  size: 40,
                                  color: FluentTheme.of(context).accentColor,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Drop folders or audiobooks to import',
                                  style: FluentTheme.of(
                                    context,
                                  ).typography.subtitle,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.selectedCollection,
    required this.sortedCollections,
    this.totalBooks,
    this.collectionCounts = const {},
    this.bottomPadding = 8,
  });
  final String? selectedCollection;
  final List<String> sortedCollections;
  final int? totalBooks;
  final Map<String, int> collectionCounts;
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allTitle = totalBooks != null
        ? 'All Books ($totalBooks)'
        : 'All Books';

    return SizedBox(
      width: 200,
      child: ListView(
        padding: EdgeInsets.only(top: 8, bottom: bottomPadding),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              'Collections',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          ListTile.selectable(
            selected: selectedCollection == null,
            leading: const Icon(FluentIcons.all_apps),
            title: Text(allTitle),
            onPressed: () => ref
                .read(libraryCollectionFilterProvider.notifier)
                .setFilter(null),
          ),
          ...sortedCollections.map(
            (c) => _CollectionTile(
              name: c,
              count: collectionCounts[c],
              isSelected: selectedCollection == c,
              onTap: () => ref
                  .read(libraryCollectionFilterProvider.notifier)
                  .setFilter(c),
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionTile extends ConsumerStatefulWidget {
  const _CollectionTile({
    required this.name,
    required this.isSelected,
    required this.onTap,
    this.count,
  });
  final String name;
  final bool isSelected;
  final VoidCallback onTap;
  final int? count;

  @override
  ConsumerState<_CollectionTile> createState() => _CollectionTileState();
}

class _CollectionTileState extends ConsumerState<_CollectionTile> {
  final FlyoutController _flyoutController = FlyoutController();

  @override
  void dispose() {
    _flyoutController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FlyoutTarget(
      controller: _flyoutController,
      child: GestureDetector(
        onSecondaryTapDown: (detail) => _showCollectionContextMenu(
          context,
          ref,
          widget.name,
          detail.globalPosition,
          _flyoutController,
        ),
        child: ListTile.selectable(
          selected: widget.isSelected,
          leading: const Icon(FluentIcons.library),
          title: Text(
            widget.count != null
                ? '${widget.name} (${widget.count})'
                : widget.name,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: widget.onTap,
        ),
      ),
    );
  }

  void _showCollectionContextMenu(
    BuildContext context,
    WidgetRef ref,
    String collectionName,
    Offset position,
    FlyoutController controller,
  ) {
    final libraryService = ref.read(libraryServiceProvider);
    controller.showFlyout(
      position: position,
      builder: (context) => MenuFlyout(
        items: [
          MenuFlyoutItem(
            leading: const Icon(FluentIcons.play),
            text: const Text('Play All'),
            onPressed: () async {
              final books = await libraryService.getAllBooks();
              if (!context.mounted) return;
              final collectionBooks = books
                  .where(
                    (b) => b.collections?.contains(collectionName) ?? false,
                  )
                  .toList();
              if (collectionBooks.isNotEmpty) {
                collectionBooks.sort((a, b) {
                  if (a.seriesIndex != null && b.seriesIndex != null) {
                    return a.seriesIndex!.compareTo(b.seriesIndex!);
                  }
                  if (a.seriesIndex != null) return -1;
                  if (b.seriesIndex != null) return 1;
                  return (a.title ?? '').compareTo(b.title ?? '');
                });
                final firstToPlay = collectionBooks.firstWhere(
                  (b) =>
                      calculateBookProgress(b) <
                      AppConstants.bookCompletionThreshold,
                  orElse: () => collectionBooks.first,
                );
                if (firstToPlay.path != null) {
                  ref.read(playbackSyncProvider).resumeBook(firstToPlay.path!);
                }
              }
            },
          ),
          const MenuFlyoutSeparator(),
          MenuFlyoutItem(
            leading: const Icon(FluentIcons.delete),
            text: const Text('Delete Collection'),
            onPressed: () => showDialog(
              context: context,
              builder: (context) => ContentDialog(
                title: const Text('Delete Collection?'),
                content: Text(
                  'Are you sure you want to delete "$collectionName"? Books will remain.',
                ),
                actions: [
                  Button(
                    child: const Text('Cancel'),
                    onPressed: () => Navigator.pop(context),
                  ),
                  FilledButton(
                    style: ButtonStyle(
                      backgroundColor: WidgetStatePropertyAll(
                        context.semanticColors.destructive,
                      ),
                    ),
                    onPressed: () async {
                      await libraryService.removeCollection(collectionName);
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: const Text('Delete'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAddFolder});
  final VoidCallback onAddFolder;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            FluentIcons.library,
            size: 64,
            color: FluentTheme.of(context).accentColor.normal,
          ),
          const SizedBox(height: 16),
          Text(
            'Your library is empty',
            style: FluentTheme.of(context).typography.subtitle,
          ),
          const SizedBox(height: 8),
          Text(
            'Add a folder containing audiobooks to get started.',
            style: FluentTheme.of(context).typography.body,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: onAddFolder,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(FluentIcons.folder_open, size: 16),
                SizedBox(width: 8),
                Text('Add Folder'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookList extends StatelessWidget {
  const _BookList({
    required this.books,
    required this.isGridView,
    this.seriesTotals,
    this.bottomPadding = 16,
  });

  final List<Book> books;
  final bool isGridView;
  final Map<String, int>? seriesTotals;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    if (isGridView) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPadding),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 180,
          childAspectRatio: 0.65,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
        ),
        itemCount: books.length,
        itemBuilder: (context, index) {
          final book = books[index];
          return BookCard(
            book: book,
            seriesTotal: (book.series != null && seriesTotals != null)
                ? seriesTotals![book.series!]
                : null,
          );
        },
      );
    } else {
      return ListView.builder(
        padding: EdgeInsets.only(bottom: bottomPadding),
        itemCount: books.length,
        itemBuilder: (context, index) {
          return _BookListTile(book: books[index]);
        },
      );
    }
  }
}

class _BookListTile extends ConsumerStatefulWidget {
  const _BookListTile({required this.book});
  final Book book;

  @override
  ConsumerState<_BookListTile> createState() => _BookListTileState();
}

class _BookListTileState extends ConsumerState<_BookListTile> {
  final FlyoutController _flyoutController = FlyoutController();

  @override
  void dispose() {
    _flyoutController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final selection = ref.watch(librarySelectionProvider);
    final isSelected = book.path != null && selection.paths.contains(book.path);
    final currentBookPath = ref.watch(
      playbackStateProvider.select((s) => s.currentPath),
    );
    final isNowPlaying = book.path != null && currentBookPath == book.path;

    return FlyoutTarget(
      controller: _flyoutController,
      child: GestureDetector(
        onSecondaryTapDown: (detail) => _showBookContextMenu(
          context,
          ref,
          book,
          detail.globalPosition,
          _flyoutController,
        ),
        child: ListTile(
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selection.enabled) ...[
                Checkbox(
                  checked: isSelected,
                  onChanged: book.path == null
                      ? null
                      : (_) => ref
                            .read(librarySelectionProvider.notifier)
                            .togglePath(book.path!),
                ),
                const SizedBox(width: 8),
              ],
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: book.coverPath != null
                    ? Image.file(
                        File(book.coverPath!),
                        width: 40,
                        height: 40,
                        cacheWidth: 100,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(FluentIcons.music_note),
                      )
                    : const Icon(FluentIcons.music_note),
              ),
            ],
          ),
          title: Row(
            children: [
              if (isNowPlaying) ...[
                Icon(
                  FluentIcons.volume3,
                  size: 14,
                  color: FluentTheme.of(context).accentColor,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  book.title ?? 'Unknown',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isNowPlaying
                      ? TextStyle(
                          color: FluentTheme.of(context).accentColor,
                          fontWeight: FontWeight.w600,
                        )
                      : null,
                ),
              ),
            ],
          ),
          subtitle: Text(book.author ?? 'Unknown Author'),
          trailing: book.fileExtension.isNotEmpty
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: FluentTheme.of(
                      context,
                    ).resources.subtleFillColorSecondary,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: FluentTheme.of(
                        context,
                      ).resources.controlStrokeColorDefault,
                    ),
                  ),
                  child: Text(
                    book.fileExtension.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: FluentTheme.of(context).typography.caption?.color,
                    ),
                  ),
                )
              : null,
          onPressed: book.path == null
              ? null
              : () {
                  if (selection.enabled) {
                    ref
                        .read(librarySelectionProvider.notifier)
                        .togglePath(book.path!);
                  } else {
                    ref.read(playbackSyncProvider).resumeBook(book.path!);
                  }
                },
        ),
      ),
    );
  }
}

class _GroupedView extends ConsumerWidget {
  const _GroupedView({required this.viewMode, this.bottomPadding = 16});
  final bool viewMode;
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupedBooksAsync = ref.watch(libraryGroupedBooksProvider);

    return groupedBooksAsync.when(
      data: (groups) {
        if (groups.isEmpty) return const SizedBox.shrink();
        final sortedKeys = groups.keys.toList()..sort();
        final seriesTotals = groups.map(
          (key, value) => MapEntry(key, value.length),
        );

        return ListView.builder(
          padding: EdgeInsets.only(bottom: bottomPadding),
          itemCount: sortedKeys.length,
          itemBuilder: (context, index) {
            final series = sortedKeys[index];
            final books = groups[series]!;
            return Expander(
              initiallyExpanded: true,
              header: Text(
                series,
                style: FluentTheme.of(context).typography.subtitle,
              ),
              content: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: viewMode
                      ? 300
                      : (books.length * 60.0).clamp(100.0, 1000.0),
                ),
                child: _BookList(
                  books: books,
                  isGridView: viewMode,
                  seriesTotals: seriesTotals,
                ),
              ),
            );
          },
        );
      },
      loading: () => const Center(child: ProgressRing()),
      error: (err, stack) => Center(child: Text('Error: $err')),
    );
  }
}

class _RecentsRow extends ConsumerWidget {
  const _RecentsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentBooks = ref.watch(libraryRecentBooksProvider);
    if (recentBooks.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          child: Text(
            'Continue Listening',
            style: FluentTheme.of(context).typography.subtitle,
          ),
        ),
        SizedBox(
          height: 180,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: recentBooks.length,
            itemBuilder: (context, index) => Container(
              width: 120,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              child: BookCard(book: recentBooks[index]),
            ),
          ),
        ),
        const Divider(),
      ],
    );
  }
}

class _FilterSortBar extends ConsumerWidget {
  const _FilterSortBar({
    required this.bookCount,
    required this.sortOption,
    required this.statusFilter,
  });

  final int? bookCount;
  final LibrarySortOption sortOption;
  final LibraryStatusFilter statusFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final countText = bookCount == null
        ? 'Loading...'
        : '$bookCount ${bookCount == 1 ? 'book' : 'books'}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Text(
            countText,
            style: FluentTheme.of(context).typography.caption?.copyWith(
              color: FluentTheme.of(context).resources.textFillColorSecondary,
            ),
          ),
          const Spacer(),
          ComboBox<LibraryStatusFilter>(
            value: statusFilter,
            items: LibraryStatusFilter.values
                .map(
                  (f) => ComboBoxItem<LibraryStatusFilter>(
                    value: f,
                    child: Text(f.label),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                ref
                    .read(libraryStatusFilterModeProvider.notifier)
                    .setStatus(value);
              }
            },
          ),
          const SizedBox(width: 8),
          ComboBox<LibrarySortOption>(
            value: sortOption,
            items: LibrarySortOption.values
                .map(
                  (s) => ComboBoxItem<LibrarySortOption>(
                    value: s,
                    child: Text(s.label),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                ref.read(librarySortModeProvider.notifier).setSort(value);
              }
            },
          ),
        ],
      ),
    );
  }
}

class BookCard extends ConsumerStatefulWidget {
  const BookCard({required this.book, this.seriesTotal, super.key});
  final Book book;
  final int? seriesTotal;

  @override
  ConsumerState<BookCard> createState() => _BookCardState();
}

class _BookCardState extends ConsumerState<BookCard> {
  final FlyoutController _flyoutController = FlyoutController();

  @override
  void dispose() {
    _flyoutController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final seriesTotal = widget.seriesTotal;
    final progress = calculateBookProgress(book);
    final hasProgress =
        progress > 0 && progress < AppConstants.bookCompletionThreshold;
    final isCompleted = progress >= AppConstants.bookCompletionThreshold;
    final semanticColors = context.semanticColors;
    final selection = ref.watch(librarySelectionProvider);
    final isSelected = book.path != null && selection.paths.contains(book.path);
    final currentBookPath = ref.watch(
      playbackStateProvider.select((s) => s.currentPath),
    );
    final isNowPlaying = book.path != null && currentBookPath == book.path;

    return FlyoutTarget(
      controller: _flyoutController,
      child: GestureDetector(
        onSecondaryTapDown: (detail) => _showBookContextMenu(
          context,
          ref,
          book,
          detail.globalPosition,
          _flyoutController,
        ),
        child: HoverButton(
          onPressed: book.path == null
              ? null
              : () {
                  if (selection.enabled) {
                    ref
                        .read(librarySelectionProvider.notifier)
                        .togglePath(book.path!);
                  } else {
                    ref.read(playbackSyncProvider).resumeBook(book.path!);
                  }
                },
          builder: (context, states) => Card(
            padding: EdgeInsets.zero,
            borderRadius: BorderRadius.circular(8),
            borderColor: (isSelected || isNowPlaying)
                ? FluentTheme.of(context).accentColor
                : null,
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(8),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (book.coverPath != null)
                              Image.file(
                                File(book.coverPath!),
                                fit: BoxFit.cover,
                                cacheWidth: 400,
                                errorBuilder: (context, error, stackTrace) =>
                                    Container(
                                      color: FluentTheme.of(
                                        context,
                                      ).resources.subtleFillColorSecondary,
                                      child: const Center(
                                        child: Icon(
                                          FluentIcons.music_in_collection,
                                          size: 48,
                                        ),
                                      ),
                                    ),
                              )
                            else
                              Container(
                                color: FluentTheme.of(
                                  context,
                                ).resources.subtleFillColorSecondary,
                                child: const Center(
                                  child: Icon(
                                    FluentIcons.music_in_collection,
                                    size: 48,
                                  ),
                                ),
                              ),

                            if (isNowPlaying && !selection.enabled)
                              _Badge(
                                icon: FluentIcons.volume3,
                                label: 'Playing',
                                color: FluentTheme.of(context).accentColor,
                              )
                            else if (isCompleted)
                              _Badge(
                                icon: FluentIcons.check_mark,
                                label: 'Finished',
                                color: semanticColors.success,
                              ),

                            if (book.series != null && book.seriesIndex != null)
                              Positioned(
                                bottom: hasProgress ? 10 : 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: semanticColors.overlayScrim,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    'Book ${book.seriesIndex}${seriesTotal != null ? ' of $seriesTotal' : ''}',
                                    style: TextStyle(
                                      color: semanticColors.onOverlay,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),

                            if (hasProgress)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  height: 3,
                                  color: semanticColors.progressTrack,
                                  alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(
                                    widthFactor: progress,
                                    child: Container(
                                      color: FluentTheme.of(
                                        context,
                                      ).accentColor,
                                    ),
                                  ),
                                ),
                              ),

                            if (selection.enabled)
                              Positioned(
                                top: 6,
                                left: 6,
                                child: Checkbox(
                                  checked: isSelected,
                                  onChanged: book.path == null
                                      ? null
                                      : (_) => ref
                                            .read(
                                              librarySelectionProvider.notifier,
                                            )
                                            .togglePath(book.path!),
                                ),
                              ),

                            if (states.isHovered && !selection.enabled) ...[
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: ColoredBox(
                                    color: semanticColors.overlayScrim
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                              ),
                              Center(
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: FluentTheme.of(context).accentColor,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.35,
                                        ),
                                        blurRadius: 8,
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    FluentIcons.play_solid,
                                    size: 18,
                                    color: semanticColors.onOverlay,
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 6,
                                right: 6,
                                child: GestureDetector(
                                  onTapDown: (details) => _showBookContextMenu(
                                    context,
                                    ref,
                                    book,
                                    details.globalPosition,
                                    _flyoutController,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: semanticColors.overlayScrim,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      FluentIcons.more,
                                      size: 14,
                                      color: semanticColors.onOverlay,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            book.title ?? 'Unknown',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FluentTheme.of(
                              context,
                            ).typography.bodyStrong,
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  book.author ?? 'Unknown Author',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: FluentTheme.of(
                                    context,
                                  ).typography.caption,
                                ),
                              ),
                              if (book.fileExtension.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: FluentTheme.of(
                                      context,
                                    ).resources.subtleFillColorSecondary,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: FluentTheme.of(
                                        context,
                                      ).resources.controlStrokeColorDefault,
                                    ),
                                  ),
                                  child: Text(
                                    book.fileExtension.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                      color: FluentTheme.of(
                                        context,
                                      ).typography.caption?.color,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (states.isHovered)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton(
                      icon: const Icon(FluentIcons.edit),
                      onPressed: () => Navigator.push(
                        context,
                        FluentPageRoute(
                          builder: (context) => MetadataEditor(book: book),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 8,
      left: 8,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: context.semanticColors.onOverlay),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: context.semanticColors.onOverlay,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _showBookContextMenu(
  BuildContext context,
  WidgetRef ref,
  Book book,
  Offset position,
  FlyoutController controller,
) {
  controller.showFlyout(
    position: position,
    builder: (context) => MenuFlyout(
      items: [
        MenuFlyoutItem(
          leading: const Icon(FluentIcons.play),
          text: const Text('Play'),
          onPressed: book.path == null
              ? null
              : () => ref.read(playbackSyncProvider).resumeBook(book.path!),
        ),
        MenuFlyoutItem(
          leading: const Icon(FluentIcons.edit),
          text: const Text('Edit Metadata'),
          onPressed: () => Navigator.push(
            context,
            FluentPageRoute(builder: (context) => MetadataEditor(book: book)),
          ),
        ),
        MenuFlyoutItem(
          leading: const Icon(FluentIcons.tag),
          text: const Text('Add to Collection...'),
          onPressed: () => _showAddToCollectionDialog(context, ref, book),
        ),
        MenuFlyoutItem(
          leading: const Icon(FluentIcons.info),
          text: const Text('INFO'),
          onPressed: () => showDialog(
            context: context,
            builder: (context) => BookInfoDialog(book: book),
          ),
        ),
        const MenuFlyoutSeparator(),
        MenuFlyoutItem(
          leading: const Icon(FluentIcons.delete),
          text: const Text('Delete'),
          onPressed: () => showDialog(
            context: context,
            builder: (context) => ContentDialog(
              title: const Text('Delete Book?'),
              content: Text(
                'Are you sure you want to remove "${book.title ?? 'Unknown'}"?',
              ),
              actions: [
                Button(
                  child: const Text('Cancel'),
                  onPressed: () => Navigator.pop(context),
                ),
                FilledButton(
                  style: ButtonStyle(
                    backgroundColor: WidgetStatePropertyAll(
                      context.semanticColors.destructive,
                    ),
                  ),
                  onPressed: () {
                    if (book.path != null) {
                      ref.read(libraryServiceProvider).deleteBook(book.path!);
                    }
                    Navigator.pop(context);
                  },
                  child: const Text('Delete'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

void _showAddToCollectionDialog(
  BuildContext context,
  WidgetRef ref,
  Book book,
) {
  final textController = TextEditingController();
  showDialog(
    context: context,
    builder: (dialogContext) => ContentDialog(
      title: const Text('Add to Collection'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Enter collection name:'),
          const SizedBox(height: 8),
          TextBox(
            controller: textController,
            placeholder: 'e.g. Sci-Fi, Favorites, To Listen',
            autofocus: true,
          ),
        ],
      ),
      actions: [
        Button(
          child: const Text('Cancel'),
          onPressed: () => Navigator.pop(dialogContext),
        ),
        FilledButton(
          child: const Text('Add'),
          onPressed: () {
            final name = textController.text.trim();
            if (name.isNotEmpty && book.path != null) {
              ref
                  .read(libraryServiceProvider)
                  .assignCollection(book.path!, name);
            }
            Navigator.pop(dialogContext);
          },
        ),
      ],
    ),
  ).whenComplete(textController.dispose);
}

class _BatchActionBar extends ConsumerWidget {
  const _BatchActionBar({required this.selectedPaths});

  final List<String> selectedPaths;

  Future<String?> _promptText(
    BuildContext context, {
    required String title,
    required String placeholder,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => ContentDialog(
        title: Text(title),
        content: TextBox(
          controller: controller,
          placeholder: placeholder,
          autofocus: true,
        ),
        actions: [
          Button(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(dialogContext),
          ),
          FilledButton(
            child: const Text('Apply'),
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = FluentTheme.of(context);
    final hasSelection = selectedPaths.isNotEmpty;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.resources.cardBackgroundFillColorDefault,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.accentColor.withValues(alpha: 0.4)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${selectedPaths.length} selected',
            style: theme.typography.bodyStrong,
          ),
          Button(
            onPressed: !hasSelection
                ? null
                : () async {
                    final name = await _promptText(
                      context,
                      title: 'Add to Collection',
                      placeholder: 'e.g. Sci-Fi, Favorites',
                    );
                    if (name != null && name.isNotEmpty) {
                      await ref
                          .read(libraryServiceProvider)
                          .batchAddToCollection(selectedPaths, name);
                      ref.read(librarySelectionProvider.notifier).clear();
                    }
                  },
            child: const Text('Add to Collection'),
          ),
          Button(
            onPressed: !hasSelection
                ? null
                : () async {
                    final name = await _promptText(
                      context,
                      title: 'Set Series',
                      placeholder: 'Series name (empty to clear)',
                    );
                    if (name != null) {
                      await ref
                          .read(libraryServiceProvider)
                          .batchSetSeries(selectedPaths, name);
                      ref.read(librarySelectionProvider.notifier).clear();
                    }
                  },
            child: const Text('Set Series'),
          ),
          Button(
            onPressed: !hasSelection
                ? null
                : () async {
                    await ref
                        .read(libraryServiceProvider)
                        .batchMarkFinished(selectedPaths);
                    ref.read(librarySelectionProvider.notifier).clear();
                  },
            child: const Text('Mark Finished'),
          ),
          Button(
            onPressed: !hasSelection
                ? null
                : () async {
                    await ref
                        .read(libraryServiceProvider)
                        .batchResetProgress(selectedPaths);
                    ref.read(librarySelectionProvider.notifier).clear();
                  },
            child: const Text('Reset Progress'),
          ),
          FilledButton(
            onPressed: () =>
                ref.read(librarySelectionProvider.notifier).clear(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
