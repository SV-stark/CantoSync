import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:rxdart/rxdart.dart';
import 'package:canto_sync/core/services/app_settings_service.dart';
import 'package:canto_sync/core/services/backup_service.dart';
import 'package:canto_sync/core/services/media_service.dart';
import 'package:canto_sync/features/library/data/library_service.dart';
import 'package:canto_sync/core/services/playback_sync_service.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/player/ui/widgets/ambient_background.dart';
import 'package:canto_sync/features/player/ui/widgets/glass_player_card.dart';
import 'package:canto_sync/features/player/ui/widgets/cover_art_with_reflection.dart';
import 'package:canto_sync/features/player/ui/widgets/pulsing_play_button.dart';
import 'package:canto_sync/features/player/ui/widgets/waveform_visualizer.dart';
import 'package:canto_sync/features/player/ui/widgets/sleep_timer_overlay.dart';
import 'package:canto_sync/core/services/sleep_timer_service.dart';
import 'package:canto_sync/features/library/ui/metadata_editor.dart';
import 'package:canto_sync/core/utils/format_duration.dart';
import 'package:canto_sync/core/constants/app_constants.dart';

// Stream Providers
final playerPositionProvider = StreamProvider.autoDispose<Duration>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.positionStream;
});

final playerDurationProvider = StreamProvider.autoDispose<Duration>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.durationStream;
});

final playerVolumeProvider = StreamProvider.autoDispose<double>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.volumeStream;
});

final playerPlayingProvider = StreamProvider.autoDispose<bool>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.playingStream.startWith(service.isPlaying);
});

final playerTotalDurationProvider = StreamProvider.autoDispose<Duration>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.totalDurationStream.startWith(service.lastTotalDuration);
});

final playerRateProvider = StreamProvider.autoDispose<double>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.rateStream.startWith(service.playRate);
});

final currentBookProvider = FutureProvider.autoDispose<Book?>((ref) async {
  final path = ref.watch(currentBookPathProvider);
  if (path == null) return null;
  final books = ref.watch(libraryBooksProvider).value ?? [];
  return books.where((b) => b.path == path).firstOrNull;
});

final playlistProvider = StreamProvider.autoDispose<Playlist>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.playlistStream;
});

final playerChaptersProvider = StreamProvider.autoDispose<List<Chapter>>((ref) {
  final service = ref.watch(mediaServiceProvider);
  return service.chaptersStream.startWith(service.lastChapters);
});

class PlayerPlaybackProgress {
  const PlayerPlaybackProgress({
    required this.currentChapter,
    required this.chapterPosition,
    required this.chapterDuration,
    required this.percentageText,
    required this.totalDuration,
    required this.position,
    required this.duration,
    required this.globalPositionSeconds,
    required this.isMultiFile,
  });

  final Chapter? currentChapter;
  final Duration chapterPosition;
  final Duration chapterDuration;
  final String percentageText;
  final Duration totalDuration;
  final Duration position;
  final Duration duration;
  final double globalPositionSeconds;
  final bool isMultiFile;
}

final playerPlaybackProgressProvider =
    Provider.autoDispose<PlayerPlaybackProgress>((ref) {
      final currentBook = ref.watch(currentBookProvider).value;
      final position = ref.watch(playerPositionProvider).value ?? Duration.zero;
      final duration = ref.watch(playerDurationProvider).value ?? Duration.zero;
      var totalDuration =
          ref.watch(playerTotalDurationProvider).value ?? Duration.zero;
      final chapters = ref.watch(playerChaptersProvider).value ?? [];
      final mediaService = ref.watch(mediaServiceProvider);
      final currentIndex = mediaService.currentIndex;

      // Fallback: If player reports 0 duration (common with heavy m4b or initial load),
      // use metadata from library scan.
      final bookDurationSeconds = currentBook?.durationSeconds;
      if (totalDuration.inSeconds == 0 && bookDurationSeconds != null) {
        if (bookDurationSeconds > 0) {
          totalDuration = Duration(
            milliseconds: (bookDurationSeconds * 1000).toInt(),
          );
        }
      }

      final isMultiFile = mediaService.isPlaylistOpen;

      // Determine current chapter
      Chapter? currentChapter;
      if (chapters.isNotEmpty) {
        if (isMultiFile) {
          if (currentIndex < chapters.length) {
            currentChapter = chapters[currentIndex];
          }
        } else {
          final posSeconds = position.inMilliseconds / 1000.0;
          currentChapter = chapters.lastWhere(
            (c) =>
                c.startTime <=
                posSeconds + AppConstants.chapterMatchingToleranceSeconds,
            orElse: () => chapters.first,
          );
        }
      }

      // --- Calculations ---

      // 1. Total Progress (Global)
      double globalPositionSeconds = position.inMilliseconds / 1000.0;
      if (currentChapter != null && isMultiFile) {
        globalPositionSeconds += currentChapter.startTime;
      }

      double totalBookSeconds = totalDuration.inMilliseconds / 1000.0;

      // Percentage
      String percentageText = '';
      if (totalBookSeconds > 0) {
        final percent = (globalPositionSeconds / totalBookSeconds * 100).clamp(
          0.0,
          100.0,
        );
        percentageText = '${percent.toStringAsFixed(1)}%';
      }

      // 2. Chapter Progress (Local)
      Duration chapterPosition = Duration.zero;
      Duration chapterDuration = duration;

      if (currentChapter != null) {
        if (isMultiFile) {
          chapterDuration = duration; // File duration
          chapterPosition = position; // File position
        } else {
          // Single File Chapter Logic
          final start = Duration(
            milliseconds: (currentChapter.startTime * 1000).toInt(),
          );
          final end = currentChapter.endTime != null
              ? Duration(milliseconds: (currentChapter.endTime! * 1000).toInt())
              : duration;

          chapterDuration = end - start;
          chapterPosition = position - start;

          if (chapterPosition.isNegative) {
            chapterPosition = Duration.zero;
          }
          if (chapterPosition > chapterDuration) {
            chapterPosition = chapterDuration;
          }
        }
      } else {
        chapterDuration = duration;
        chapterPosition = position;
      }

      return PlayerPlaybackProgress(
        currentChapter: currentChapter,
        chapterPosition: chapterPosition,
        chapterDuration: chapterDuration,
        percentageText: percentageText,
        totalDuration: totalDuration,
        position: position,
        duration: duration,
        globalPositionSeconds: globalPositionSeconds,
        isMultiFile: isMultiFile,
      );
    });

enum _SidePanelTab { chapters, bookmarks }

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, this.onBrowseLibrary});

  final VoidCallback? onBrowseLibrary;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  bool _isDragging = false;
  double _dragValue = 0.0;
  _SidePanelTab? _sidePanelTab;
  final TextEditingController _chapterFilterController =
      TextEditingController();
  String _chapterFilter = '';

  @override
  void dispose() {
    _chapterFilterController.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) => formatDuration(d);

  void _toggleSidePanel(_SidePanelTab tab) {
    setState(() {
      _sidePanelTab = _sidePanelTab == tab ? null : tab;
    });
  }

  @override
  Widget build(BuildContext context) {
    final mediaService = ref.watch(mediaServiceProvider);
    final remainingTimer = ref.watch(sleepTimerProvider);

    // Book Info
    final currentBook = ref.watch(currentBookProvider).value;

    final isPlaying =
        ref.watch(playerPlayingProvider).value ?? mediaService.isPlaying;

    final progress = ref.watch(playerPlaybackProgressProvider);
    final currentChapter = progress.currentChapter;
    final chapterPosition = progress.chapterPosition;
    final chapterDuration = progress.chapterDuration;
    final percentageText = progress.percentageText;
    final totalDuration = progress.totalDuration;
    final globalPositionSeconds = progress.globalPositionSeconds;
    final isMultiFile = progress.isMultiFile;

    // Slider logic
    double sliderMax = chapterDuration.inMilliseconds.toDouble();
    if (sliderMax <= 0) sliderMax = 1.0;
    double sliderValue = _isDragging
        ? _dragValue
        : chapterPosition.inMilliseconds.toDouble().clamp(0.0, sliderMax);

    final settings = ref.watch(appSettingsProvider);
    final showReflection = settings.showCoverReflection;

    // --- UI Structure ---
    return Stack(
      children: [
        // 1. Dynamic Background
        AmbientBackground(
          coverPath: currentBook?.coverPath,
          themeMode: settings.playerThemeMode,
        ),

        // 2. Content Layer
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide =
                  constraints.maxWidth > AppConstants.wideLayoutWidthThreshold;

              if (currentBook == null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: _buildEmptyPlayerState(context),
                    ),
                  ),
                );
              }

              if (isWide) {
                final showSidePanel = _sidePanelTab != null;
                return Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: showSidePanel ? 32 : 60,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildCoverArt(
                          currentBook,
                          size: showSidePanel ? 360 : 450,
                          showReflection: showReflection,
                        ),
                        SizedBox(width: showSidePanel ? 32 : 60),

                        // Center: Glass Card Controls
                        Expanded(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 550),
                            child: GlassPlayerCard(
                              child: Padding(
                                padding: const EdgeInsets.all(30),
                                child: _buildPlayerControls(
                                  context: context,
                                  currentBook: currentBook,
                                  currentChapter: currentChapter,
                                  chapterPosition: chapterPosition,
                                  chapterDuration: chapterDuration,
                                  sliderValue: sliderValue,
                                  sliderMax: sliderMax,
                                  isPlaying: isPlaying,
                                  percentageText: percentageText,
                                  globalPositionSeconds: globalPositionSeconds,
                                  totalDuration: totalDuration,
                                  mediaService: mediaService,
                                  remainingTimer: remainingTimer.remainingTime,
                                  isMultiPlaylist: isMultiFile,
                                  isWide: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (showSidePanel) ...[
                          const SizedBox(width: 24),
                          SizedBox(
                            width: 310,
                            height: 520,
                            child: _buildSidePanel(
                              context: context,
                              currentBook: currentBook,
                              currentChapter: currentChapter,
                              globalPositionSeconds: globalPositionSeconds,
                              isMultiPlaylist: isMultiFile,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              } else {
                // Narrow / Vertical Layout
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const SizedBox(height: 20),
                      _buildCoverArt(
                        currentBook,
                        size: 300,
                        showReflection: showReflection,
                      ),
                      const SizedBox(height: 30),
                      GlassPlayerCard(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: _buildPlayerControls(
                            context: context,
                            currentBook: currentBook,
                            currentChapter: currentChapter,
                            chapterPosition: chapterPosition,
                            chapterDuration: chapterDuration,
                            sliderValue: sliderValue,
                            sliderMax: sliderMax,
                            isPlaying: isPlaying,
                            percentageText: percentageText,
                            globalPositionSeconds: globalPositionSeconds,
                            totalDuration: totalDuration,
                            mediaService: mediaService,
                            remainingTimer: remainingTimer.remainingTime,
                            isMultiPlaylist: isMultiFile,
                            isWide: false,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }
            },
          ),
        ),

        // 3. Sleep Timer Overlay (if active)
        Positioned.fill(
          child: SleepTimerOverlay(
            remainingTime: remainingTimer.remainingTime,
            opacity: 0.25,
          ),
        ),
      ],
    );
  }

  Widget _buildCoverArt(
    Book? book, {
    required double size,
    required bool showReflection,
  }) {
    return CoverArtWithReflection(
      book: book,
      size: size,
      showReflection: showReflection,
    );
  }

  Widget _buildEmptyPlayerState(BuildContext context) {
    return GlassPlayerCard(
      padding: const EdgeInsets.all(36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            FluentIcons.music_in_collection,
            size: 56,
            color: Colors.white.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 20),
          const Text(
            'Nothing Playing',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Select an audiobook from your library to start listening.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 14,
            ),
          ),
          if (widget.onBrowseLibrary != null) ...[
            const SizedBox(height: 24),
            FilledButton(
              onPressed: widget.onBrowseLibrary,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(FluentIcons.library, size: 16),
                  SizedBox(width: 8),
                  Text('Browse Library'),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSidePanel({
    required BuildContext context,
    required Book currentBook,
    required Chapter? currentChapter,
    required double globalPositionSeconds,
    required bool isMultiPlaylist,
  }) {
    final accentColor = FluentTheme.of(context).accentColor;
    final white70 = Colors.white.withValues(alpha: 0.7);
    final chaptersAsync = ref.watch(playerChaptersProvider);
    final bookmarks = currentBook.bookmarks ?? [];
    final isChapters = _sidePanelTab == _SidePanelTab.chapters;

    return GlassPlayerCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    _SidePanelTabButton(
                      label: 'Chapters',
                      isSelected: isChapters,
                      accentColor: accentColor,
                      onPressed: () => setState(
                        () => _sidePanelTab = _SidePanelTab.chapters,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _SidePanelTabButton(
                      label: 'Bookmarks (${bookmarks.length})',
                      isSelected: !isChapters,
                      accentColor: accentColor,
                      onPressed: () => setState(
                        () => _sidePanelTab = _SidePanelTab.bookmarks,
                      ),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: 'Close panel',
                child: IconButton(
                  icon: Icon(FluentIcons.clear, size: 12, color: white70),
                  onPressed: () => setState(() => _sidePanelTab = null),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (isChapters) ...[
            TextBox(
              controller: _chapterFilterController,
              placeholder: 'Filter chapters...',
              style: const TextStyle(color: Colors.white, fontSize: 12),
              prefix: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(FluentIcons.search, size: 12, color: white70),
              ),
              suffix: _chapterFilter.isNotEmpty
                  ? IconButton(
                      icon: Icon(FluentIcons.clear, size: 10, color: white70),
                      onPressed: () {
                        _chapterFilterController.clear();
                        setState(() => _chapterFilter = '');
                      },
                    )
                  : null,
              onChanged: (v) => setState(() => _chapterFilter = v.trim()),
            ),
            const SizedBox(height: 8),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Button(
                    onPressed: () => _showAddBookmarkDialog(
                      context,
                      ref,
                      currentBook,
                      Duration(
                        milliseconds: (globalPositionSeconds * 1000).round(),
                      ),
                      currentChapter,
                      isMultiPlaylist,
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(FluentIcons.add, size: 12),
                        SizedBox(width: 6),
                        Text('Add'),
                      ],
                    ),
                  ),
                ),
                if (bookmarks.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Export Bookmarks & Notes (Markdown)',
                    child: IconButton(
                      icon: Icon(FluentIcons.save, size: 14, color: white70),
                      onPressed: () => _exportBookmarks(context, currentBook),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
          ],
          Expanded(
            child: isChapters
                ? chaptersAsync.when(
                    data: (chapters) {
                      if (chapters.isEmpty) {
                        return Center(
                          child: Text(
                            'No chapters found',
                            style: TextStyle(color: white70),
                          ),
                        );
                      }
                      final query = _chapterFilter.toLowerCase();
                      final indexed = <({int index, Chapter chapter})>[];
                      for (var i = 0; i < chapters.length; i++) {
                        if (query.isEmpty ||
                            chapters[i].title.toLowerCase().contains(query)) {
                          indexed.add((index: i, chapter: chapters[i]));
                        }
                      }
                      if (indexed.isEmpty) {
                        return Center(
                          child: Text(
                            'No matching chapters',
                            style: TextStyle(color: white70),
                          ),
                        );
                      }
                      return ListView.builder(
                        itemCount: indexed.length,
                        itemBuilder: (context, idx) {
                          final entry = indexed[idx];
                          final chapter = entry.chapter;
                          final origIndex = entry.index;
                          final isCurrent = currentChapter == chapter;
                          final durSec = chapter.durationSeconds;
                          return ListTile.selectable(
                            selected: isCurrent,
                            title: Text(
                              chapter.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isCurrent ? accentColor : Colors.white,
                                fontWeight: isCurrent
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Text(
                              _formatDuration(
                                Duration(seconds: chapter.startTime.toInt()),
                              ),
                              style: TextStyle(color: white70, fontSize: 11),
                            ),
                            trailing: durSec != null && durSec > 0
                                ? Text(
                                    _formatDuration(
                                      Duration(seconds: durSec.round()),
                                    ),
                                    style: TextStyle(
                                      color: white70,
                                      fontSize: 11,
                                    ),
                                  )
                                : null,
                            onPressed: () async {
                              final media = ref.read(mediaServiceProvider);
                              if (isMultiPlaylist) {
                                await media.jumpToChapter(origIndex);
                              } else {
                                await media.seek(
                                  Duration(
                                    milliseconds: (chapter.startTime * 1000)
                                        .toInt(),
                                  ),
                                );
                              }
                            },
                          );
                        },
                      );
                    },
                    loading: () => const Center(child: ProgressRing()),
                    error: (_, _) => Center(
                      child: Text(
                        'Could not load chapters',
                        style: TextStyle(color: white70),
                      ),
                    ),
                  )
                : bookmarks.isEmpty
                ? Center(
                    child: Text(
                      'No bookmarks saved yet.',
                      style: TextStyle(color: white70),
                    ),
                  )
                : ListView.builder(
                    itemCount: bookmarks.length,
                    itemBuilder: (context, index) {
                      final b = bookmarks[index];
                      final time = Duration(
                        milliseconds: ((b.timestampSeconds ?? 0) * 1000)
                            .toInt(),
                      );
                      return ListTile(
                        leading: Icon(
                          FluentIcons.single_bookmark,
                          size: 14,
                          color: accentColor,
                        ),
                        title: Text(
                          b.label ?? 'Bookmark',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          b.note != null && b.note!.trim().isNotEmpty
                              ? '${_formatDuration(time)} — ${b.note!.trim()}'
                              : _formatDuration(time),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: white70, fontSize: 11),
                        ),
                        trailing: IconButton(
                          icon: Icon(
                            FluentIcons.delete,
                            size: 12,
                            color: white70,
                          ),
                          onPressed: () async {
                            if (currentBook.path != null) {
                              await ref
                                  .read(libraryServiceProvider)
                                  .removeBookmark(currentBook.path!, index);
                            }
                          },
                        ),
                        onPressed: () async {
                          final media = ref.read(mediaServiceProvider);
                          if (media.isPlaylistOpen) {
                            final chapters =
                                media.customChapters ?? media.lastChapters;
                            final timeSec = time.inMilliseconds / 1000.0;
                            final trackIndex = MediaService.currentChapterIndex(
                              chapters,
                              timeSec,
                            );
                            await media.jumpToChapter(trackIndex);
                            final chapterStart = trackIndex < chapters.length
                                ? chapters[trackIndex].startTime
                                : 0.0;
                            final trackOffset = (timeSec - chapterStart).clamp(
                              0.0,
                              double.infinity,
                            );
                            await media.seek(
                              Duration(
                                milliseconds: (trackOffset * 1000).round(),
                              ),
                            );
                          } else {
                            await media.seek(time);
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayerControls({
    required BuildContext context,
    required Book? currentBook,
    required Chapter? currentChapter,
    required Duration chapterPosition,
    required Duration chapterDuration,
    required double sliderValue,
    required double sliderMax,
    required bool isPlaying,
    required String percentageText,
    required double globalPositionSeconds,
    required Duration totalDuration,
    required MediaService mediaService,
    required Duration? remainingTimer,
    required bool isMultiPlaylist,
    required bool isWide,
  }) {
    // Standard Fluent Accent Color or Custom Golden if desired.
    final accentColor = FluentTheme.of(context).accentColor;
    // Using white with opacity
    final white70 = Colors.white.withValues(alpha: 0.7);
    final white24 = Colors.white.withValues(alpha: 0.24);
    final settings = ref.watch(appSettingsProvider);
    final showWaveform = settings.showWaveform;
    final skipBack = settings.skipBackwardSeconds;
    final skipForward = settings.skipForwardSeconds;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header: Actions (Bookmark, Playlist, Metadata)
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Tooltip(
              message: 'Bookmarks',
              child: IconButton(
                icon: Icon(
                  FluentIcons.bookmarks,
                  color: _sidePanelTab == _SidePanelTab.bookmarks && isWide
                      ? accentColor
                      : white70,
                ),
                onPressed: currentBook == null
                    ? null
                    : () {
                        if (isWide) {
                          _toggleSidePanel(_SidePanelTab.bookmarks);
                        } else {
                          _showBookmarksMenu(
                            context,
                            ref,
                            currentBook,
                            Duration(
                              milliseconds: (globalPositionSeconds * 1000)
                                  .round(),
                            ),
                            currentChapter,
                            isMultiPlaylist,
                          );
                        }
                      },
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Chapters',
              child: IconButton(
                icon: Icon(
                  FluentIcons.list,
                  color: _sidePanelTab == _SidePanelTab.chapters && isWide
                      ? accentColor
                      : white70,
                ),
                onPressed: () {
                  if (currentBook != null) {
                    if (isWide) {
                      _toggleSidePanel(_SidePanelTab.chapters);
                    } else {
                      ref.read(playerChaptersProvider).whenData((chapters) {
                        _showChaptersList(
                          context,
                          chapters,
                          currentChapter,
                          isMultiPlaylist,
                        );
                      });
                    }
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Edit Metadata',
              child: IconButton(
                icon: Icon(FluentIcons.edit, color: white70),
                onPressed: currentBook == null
                    ? null
                    : () {
                        showDialog(
                          context: context,
                          builder: (context) =>
                              MetadataEditor(book: currentBook),
                        );
                      },
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // Title & Author
        Text(
          currentBook?.title ?? 'No Book Selected',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          currentBook?.author ?? 'Unknown Author',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.7),
            fontSize: 16,
          ),
        ),
        if (currentChapter != null) ...[
          const SizedBox(height: 8),
          Text(
            currentChapter.title,
            style: TextStyle(
              color: accentColor,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],

        const SizedBox(height: 40),

        // --- Progress Section (Chapter) ---
        // Slider
        Slider(
          value: sliderValue,
          min: 0,
          max: sliderMax,
          style: SliderThemeData(
            thumbColor: WidgetStateProperty.all(accentColor),
            activeColor: WidgetStateProperty.all(accentColor),
            inactiveColor: WidgetStateProperty.all(white24),
          ),
          onChangeStart: (val) {
            setState(() {
              _isDragging = true;
              _dragValue = val;
            });
          },
          onChanged: (val) {
            setState(() => _dragValue = val);
          },
          onChangeEnd: (val) async {
            // Fix: M4B seek must be chapter-relative if it's a single file
            if (currentChapter != null && !isMultiPlaylist) {
              final startMs = (currentChapter.startTime * 1000).toInt();
              await mediaService.seek(
                Duration(milliseconds: startMs + val.toInt()),
              );
            } else {
              await mediaService.seek(Duration(milliseconds: val.toInt()));
            }

            await Future.delayed(const Duration(milliseconds: 500));
            if (mounted) {
              setState(() => _isDragging = false);
            }
          },
        ),

        const SizedBox(height: 8),

        // Chapter Time Labels
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _formatDuration(chapterPosition),
              style: TextStyle(color: white70, fontSize: 13),
            ),
            Text(
              '-${_formatDuration(chapterDuration - chapterPosition)}', // Remaining
              style: TextStyle(color: white70, fontSize: 13),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // --- Global Progress Indicator ---
        Builder(
          builder: (context) {
            final rate =
                ref.watch(playerRateProvider).value ?? mediaService.playRate;
            final remainingSec =
                (totalDuration.inSeconds - globalPositionSeconds).clamp(
                  0.0,
                  double.infinity,
                );
            final etaDuration = Duration(
              seconds: (remainingSec / (rate > 0 ? rate : 1.0)).round(),
            );
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      rate != 1.0 && totalDuration > Duration.zero
                          ? 'Total • ${_formatDuration(etaDuration)} left at ${rate.toStringAsFixed(2)}x'
                          : 'Total Book Progress',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    children: [
                      Text(
                        _formatDuration(
                          Duration(seconds: globalPositionSeconds.toInt()),
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        ' / ${_formatDuration(totalDuration)} ',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        '($percentageText)',
                        style: TextStyle(
                          color: accentColor,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),

        const SizedBox(height: 30),

        // Controls
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Rewind
            Tooltip(
              message: 'Rewind ${skipBack}s',
              child: IconButton(
                icon: const Icon(FluentIcons.rewind, color: Colors.white),
                onPressed: () {
                  final newPos =
                      mediaService.position - Duration(seconds: skipBack);
                  mediaService.seek(newPos.isNegative ? Duration.zero : newPos);
                },
                style: ButtonStyle(iconSize: WidgetStateProperty.all(20)),
              ),
            ),

            const SizedBox(width: 20),

            // Previous
            IconButton(
              icon: const Icon(FluentIcons.previous, color: Colors.white),
              onPressed: () => mediaService.previousChapter(),
              style: ButtonStyle(iconSize: WidgetStateProperty.all(24)),
            ),

            const SizedBox(width: 24),

            // Play/Pause (Big with pulse animation)
            PulsingPlayButton(
              isPlaying: isPlaying,
              onPressed: () => mediaService.playOrPause(),
              size: 72,
            ),

            const SizedBox(width: 24),

            // Next
            IconButton(
              icon: const Icon(FluentIcons.next, color: Colors.white),
              onPressed: () => mediaService.nextChapter(),
              style: ButtonStyle(iconSize: WidgetStateProperty.all(24)),
            ),

            const SizedBox(width: 20),

            // Forward
            Tooltip(
              message: 'Forward ${skipForward}s',
              child: IconButton(
                icon: const Icon(FluentIcons.fast_forward, color: Colors.white),
                onPressed: () {
                  mediaService.seek(
                    mediaService.position + Duration(seconds: skipForward),
                  );
                },
                style: ButtonStyle(iconSize: WidgetStateProperty.all(20)),
              ),
            ),
          ],
        ),

        // Waveform Visualization
        if (showWaveform) ...[
          const SizedBox(height: 20),
          WaveformVisualizer(
            isPlaying: isPlaying,
            color: Colors.white,
            height: 40,
          ),
        ],

        const SizedBox(height: 30),

        // Footer Section (Speed, Timer, Volume)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _FooterButton(
              icon: FluentIcons.playback_rate1x,
              label:
                  '${(ref.watch(playerRateProvider).value ?? mediaService.playRate).toStringAsFixed(2)}x',
              onTap: () {
                final currentRate =
                    ref.read(playerRateProvider).value ?? mediaService.playRate;
                showDialog(
                  context: context,
                  builder: (context) => _SpeedControlDialog(
                    initialRate: currentRate,
                    onRateChanged: (rate) =>
                        ref.read(playbackSyncProvider).setBookSpeed(rate),
                  ),
                );
              },
            ),
            _FooterButton(
              icon: FluentIcons.timer,
              label: remainingTimer != null
                  ? '${remainingTimer.inMinutes}:${(remainingTimer.inSeconds % 60).toString().padLeft(2, '0')}'
                  : 'Timer',
              onTap: () {
                _showSleepTimerMenu(
                  context,
                  ref,
                  chapterDuration - chapterPosition,
                );
              },
            ),
            _FooterButton(
              icon: FluentIcons.equalizer,
              label: 'EQ',
              onTap: () {
                _showEQMenu(context, ref);
              },
            ),
            // Volume Slider (Mini)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(FluentIcons.ringer, size: 16, color: Colors.white),
                const SizedBox(width: 8),
                SizedBox(
                  width: 100,
                  child: StreamBuilder<double>(
                    stream: mediaService.volumeStream,
                    initialData: mediaService.volume,
                    builder: (context, snapshot) {
                      final vol = snapshot.data ?? 100.0;
                      return Slider(
                        value: vol,
                        min: 0,
                        max: 100,
                        onChanged: (v) => mediaService.setVolume(v),
                        style: SliderThemeData(
                          thumbRadius: WidgetStateProperty.all(6),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  void _showEQMenu(BuildContext context, WidgetRef ref) {
    final currentPreset = ref.read(appSettingsProvider).audioPreset;
    showDialog(
      context: context,
      builder: (context) => ContentDialog(
        title: const Text('Equalizer Presets'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: AudioPreset.values.map((preset) {
            final isSelected = preset == currentPreset;
            return _EQOption(
              label: isSelected ? '✓ ${preset.label}' : preset.label,
              onTap: () {
                ref.read(playbackSyncProvider).setBookAudioPreset(preset);
                Navigator.pop(context);
              },
            );
          }).toList(),
        ),
        actions: [
          Button(
            child: const Text('Close'),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  void _showBookmarksMenu(
    BuildContext context,
    WidgetRef ref,
    Book book,
    Duration position,
    Chapter? currentChapter,
    bool isMultiFile,
  ) {
    showDialog(
      context: context,
      builder: (dialogContext) => ContentDialog(
        title: const Text('Bookmarks'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(FluentIcons.add),
              title: const Text('Add Bookmark at Current Position'),
              subtitle: Text(_formatDuration(position)),
              onPressed: () {
                Navigator.pop(dialogContext);
                _showAddBookmarkDialog(
                  context,
                  ref,
                  book,
                  position,
                  currentChapter,
                  isMultiFile,
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(FluentIcons.single_bookmark),
              title: Text(
                'View Saved Bookmarks (${book.bookmarks?.length ?? 0})',
              ),
              onPressed: () {
                Navigator.pop(dialogContext);
                _showBookmarksList(context, ref, book);
              },
            ),
          ],
        ),
        actions: [
          Button(
            child: const Text('Close'),
            onPressed: () => Navigator.pop(dialogContext),
          ),
        ],
      ),
    );
  }

  void _showBookmarksList(BuildContext context, WidgetRef ref, Book book) {
    final bookmarks = book.bookmarks ?? [];
    showDialog(
      context: context,
      builder: (dialogContext) => ContentDialog(
        title: const Text('Saved Bookmarks'),
        content: SizedBox(
          height: 300,
          width: 350,
          child: bookmarks.isEmpty
              ? const Center(child: Text('No bookmarks saved for this book.'))
              : ListView.builder(
                  itemCount: bookmarks.length,
                  itemBuilder: (context, index) {
                    final b = bookmarks[index];
                    final time = Duration(
                      milliseconds: ((b.timestampSeconds ?? 0) * 1000).toInt(),
                    );
                    return ListTile(
                      leading: const Icon(
                        FluentIcons.single_bookmark,
                        size: 14,
                      ),
                      title: Text(b.label ?? 'Bookmark'),
                      subtitle: Text(_formatDuration(time)),
                      trailing: IconButton(
                        icon: const Icon(FluentIcons.delete, size: 12),
                        onPressed: () async {
                          if (book.path != null) {
                            await ref
                                .read(libraryServiceProvider)
                                .removeBookmark(book.path!, index);
                          }
                          if (context.mounted) Navigator.pop(dialogContext);
                        },
                      ),
                      onPressed: () async {
                        final media = ref.read(mediaServiceProvider);
                        Navigator.pop(dialogContext);
                        if (media.isPlaylistOpen) {
                          final chapters =
                              media.customChapters ?? media.lastChapters;
                          final timeSec = time.inMilliseconds / 1000.0;
                          final trackIndex = MediaService.currentChapterIndex(
                            chapters,
                            timeSec,
                          );
                          await media.jumpToChapter(trackIndex);
                          final chapterStart = trackIndex < chapters.length
                              ? chapters[trackIndex].startTime
                              : 0.0;
                          final trackOffset = (timeSec - chapterStart).clamp(
                            0.0,
                            double.infinity,
                          );
                          await media.seek(
                            Duration(
                              milliseconds: (trackOffset * 1000).round(),
                            ),
                          );
                        } else {
                          await media.seek(time);
                        }
                      },
                    );
                  },
                ),
        ),
        actions: [
          Button(
            child: const Text('Close'),
            onPressed: () => Navigator.pop(dialogContext),
          ),
        ],
      ),
    );
  }

  void _showAddBookmarkDialog(
    BuildContext context,
    WidgetRef ref,
    Book book,
    Duration position,
    Chapter? currentChapter,
    bool isMultiFile,
  ) {
    final textController = TextEditingController();
    final noteController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => ContentDialog(
        title: const Text('Add Bookmark'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Add bookmark at ${_formatDuration(position)}'),
            const SizedBox(height: 10),
            TextBox(
              controller: textController,
              placeholder: 'Bookmark Label (Optional)',
            ),
            const SizedBox(height: 8),
            TextBox(
              controller: noteController,
              placeholder: 'Notes (Optional)',
              maxLines: 3,
              minLines: 2,
            ),
          ],
        ),
        actions: [
          Button(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(context),
          ),
          FilledButton(
            child: const Text('Save'),
            onPressed: () async {
              final label = textController.text.trim().isEmpty
                  ? 'Bookmark at ${_formatDuration(position)}'
                  : textController.text.trim();
              final note = noteController.text.trim();

              final timestampSeconds = position.inMilliseconds / 1000.0;
              if (book.path != null) {
                await ref
                    .read(libraryServiceProvider)
                    .addBookmark(
                      book.path!,
                      Bookmark(
                        label: label,
                        timestampSeconds: timestampSeconds,
                        note: note.isEmpty ? null : note,
                      ),
                    );
              }
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
    ).whenComplete(() {
      textController.dispose();
      noteController.dispose();
    });
  }

  Future<void> _exportBookmarks(BuildContext context, Book book) async {
    final md = exportBookmarksToMarkdown(book);
    final safeName = (book.title ?? 'bookmarks').replaceAll(
      RegExp(r'[^\w\s-]'),
      '_',
    );
    final outputUri = await FilePicker.saveFile(
      dialogTitle: 'Export Bookmarks & Notes',
      fileName: '${safeName}_notes.md',
      bytes: utf8.encode(md),
    );
    if (outputUri == null) return;
    if (!context.mounted) return;
    displayInfoBar(
      context,
      builder: (context, close) => InfoBar(
        title: const Text('Notes Exported'),
        content: Text('Saved to ${outputUri.toFilePath()}'),
        severity: InfoBarSeverity.success,
        onClose: close,
      ),
    );
  }

  double globalPositionSecondsWrapper(
    WidgetRef ref,
    Duration pos,
    Chapter? currentChapter,
    bool isMultiFile,
  ) {
    double seconds = pos.inMilliseconds / 1000.0;
    // Only add chapter start time for multi-file books where pos is track-local.
    // For single-file books (M4B), pos is already global.
    if (currentChapter != null && isMultiFile) {
      seconds += currentChapter.startTime;
    }
    return seconds;
  }

  void _showChaptersList(
    BuildContext context,
    List<Chapter> chapters,
    Chapter? currentChapter,
    bool isMultiFile,
  ) {
    final accentColor = FluentTheme.of(context).accentColor;
    showDialog(
      context: context,
      builder: (context) => ContentDialog(
        title: const Text('Chapters'),
        content: SizedBox(
          height: 380,
          width: 380,
          child: ListView.builder(
            itemCount: chapters.length,
            itemBuilder: (context, index) {
              final c = chapters[index];
              final isCurrent =
                  currentChapter != null &&
                  c.startTime == currentChapter.startTime;
              return ListTile(
                leading: isCurrent
                    ? Icon(FluentIcons.play, size: 14, color: accentColor)
                    : const SizedBox(width: 14),
                title: Text(
                  c.title,
                  style: TextStyle(
                    color: isCurrent ? accentColor : null,
                    fontWeight: isCurrent ? FontWeight.bold : null,
                  ),
                ),
                subtitle: c.durationSeconds != null
                    ? Text(
                        _formatDuration(
                          Duration(
                            milliseconds: (c.durationSeconds! * 1000).toInt(),
                          ),
                        ),
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.5),
                        ),
                      )
                    : null,
                onPressed: () {
                  Navigator.pop(context);
                  ref.read(mediaServiceProvider).jumpToChapter(index);
                },
              );
            },
          ),
        ),
        actions: [
          Button(
            child: const Text('Close'),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  void _showSleepTimerMenu(
    BuildContext context,
    WidgetRef ref,
    Duration remainingChapter,
  ) {
    final timerService = ref.read(sleepTimerProvider.notifier);
    showDialog(
      context: context,
      builder: (context) {
        return ContentDialog(
          title: const Text('Sleep Timer'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _TimerOption(
                label: 'Off',
                onTap: () => timerService.cancelTimer(),
              ),
              _TimerOption(
                label: '15 Minutes',
                onTap: () =>
                    timerService.startTimer(const Duration(minutes: 15)),
              ),
              _TimerOption(
                label: '30 Minutes',
                onTap: () =>
                    timerService.startTimer(const Duration(minutes: 30)),
              ),
              _TimerOption(
                label: '60 Minutes',
                onTap: () =>
                    timerService.startTimer(const Duration(minutes: 60)),
              ),
              _TimerOption(
                label: 'End of Chapter',
                onTap: () => timerService.setEndOfChapter(),
              ),
              SizedBox(
                width: double.infinity,
                child: Button(
                  onPressed: () {
                    Navigator.pop(context); // Close menu first
                    final controller = TextEditingController();
                    showDialog(
                      context: context,
                      builder: (context) {
                        return ContentDialog(
                          title: const Text('Set Sleep Timer'),
                          content: TextBox(
                            controller: controller,
                            placeholder: 'Minutes',
                            keyboardType: TextInputType.number,
                          ),
                          actions: [
                            Button(
                              child: const Text('Cancel'),
                              onPressed: () => Navigator.pop(context),
                            ),
                            FilledButton(
                              child: const Text('Start'),
                              onPressed: () {
                                final mins =
                                    int.tryParse(controller.text) ?? 30;
                                timerService.startTimer(
                                  Duration(minutes: mins),
                                );
                                Navigator.pop(context);
                              },
                            ),
                          ],
                        );
                      },
                    ).whenComplete(controller.dispose);
                  },
                  child: const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Custom...'),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            Button(
              child: const Text('Close'),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        );
      },
    );
  }
}

class _EQOption extends StatelessWidget {
  const _EQOption({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      onPressed: () {
        onTap();
        Navigator.pop(context);
      },
    );
  }
}

class _TimerOption extends StatelessWidget {
  const _TimerOption({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Button(
        onPressed: () {
          onTap();
          Navigator.pop(context);
        },
        child: Align(alignment: Alignment.centerLeft, child: Text(label)),
      ),
    );
  }
}

class _FooterButton extends StatelessWidget {
  const _FooterButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final white70 = Colors.white.withValues(alpha: 0.7);
    final white54 = Colors.white.withValues(alpha: 0.54);

    return HoverButton(
      onPressed: onTap,
      builder: (context, states) {
        return Column(
          children: [
            Icon(icon, color: white70, size: 20),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(color: white54, fontSize: 11)),
          ],
        );
      },
    );
  }
}

class _SpeedControlDialog extends StatefulWidget {
  const _SpeedControlDialog({
    required this.initialRate,
    required this.onRateChanged,
  });
  final double initialRate;
  final ValueChanged<double> onRateChanged;

  @override
  State<_SpeedControlDialog> createState() => _SpeedControlDialogState();
}

class _SpeedControlDialogState extends State<_SpeedControlDialog> {
  late double _rate;

  @override
  void initState() {
    super.initState();
    _rate = widget.initialRate;
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: const Text('Playback Speed'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${_rate.toStringAsFixed(2)}x',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          Slider(
            value: _rate,
            min: 0.5,
            max: 3.0,
            onChanged: (v) {
              // Snap to 0.05
              final snapped = (v * 20).round() / 20.0;
              setState(() => _rate = snapped);
              widget.onRateChanged(snapped);
            },
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final preset in [1.0, 1.25, 1.5, 1.75, 2.0, 2.5])
                if (_rate == preset)
                  FilledButton(
                    onPressed: () {
                      setState(() => _rate = preset);
                      widget.onRateChanged(preset);
                    },
                    child: Text('${preset}x'),
                  )
                else
                  Button(
                    onPressed: () {
                      setState(() => _rate = preset);
                      widget.onRateChanged(preset);
                    },
                    child: Text('${preset}x'),
                  ),
            ],
          ),
        ],
      ),
      actions: [
        Button(
          child: const Text('Done'),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

class _SidePanelTabButton extends StatelessWidget {
  const _SidePanelTabButton({
    required this.label,
    required this.isSelected,
    required this.accentColor,
    required this.onPressed,
  });

  final String label;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? accentColor.withValues(alpha: 0.25)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected
                ? accentColor
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected
                ? Colors.white
                : Colors.white.withValues(alpha: 0.7),
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
