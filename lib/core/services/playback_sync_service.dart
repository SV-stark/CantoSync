import 'dart:async';
import 'package:metadata_audio/metadata_audio.dart' hide Chapter;
import 'package:path/path.dart' as p;
import 'package:canto_sync/core/services/app_settings_service.dart';
import 'package:canto_sync/core/services/media_service.dart';
import 'package:canto_sync/core/services/playback_state.dart';
import 'package:canto_sync/core/utils/logger.dart';
import 'package:canto_sync/features/library/data/library_service.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/stats/data/stats_service.dart';
import 'package:canto_sync/core/constants/app_constants.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'playback_sync_service.g.dart';

@Riverpod(keepAlive: true)
PlaybackSyncService playbackSync(Ref ref) {
  final mediaService = ref.watch(mediaServiceProvider);
  final libraryService = ref.watch(libraryServiceProvider);
  final service = PlaybackSyncService(mediaService, libraryService, ref);
  ref.onDispose(() => service.dispose());
  return service;
}

class PlaybackSyncService {
  PlaybackSyncService(this._mediaService, this._libraryService, this._ref) {
    _init();
  }
  final MediaService _mediaService;
  final LibraryService _libraryService;
  final Ref _ref;
  StreamSubscription? _subscription;
  StreamSubscription? _completedSubscription;
  StreamSubscription? _chaptersSubscription;
  StreamSubscription? _playingSubscription;
  Timer? _debounceTimer;
  Timer? _statsTimer;
  double _lastPosition = 0;
  int _lastTrackIndex = 0;
  bool _pendingSave = false;
  int _sessionSeconds = 0;
  bool _wasPlaying = false;
  bool _lastObservedPlaying = false;
  DateTime? _pausedAt;

  Book? get _currentBook => _ref.read(playbackStateProvider).currentBook;
  String? get _currentPath => _ref.read(playbackStateProvider).currentPath;

  /// Flushes any accumulated but unrecorded stats seconds. Called when
  /// playback pauses so short sessions are not lost.
  void _flushPendingStats() {
    if (_sessionSeconds > 0) {
      final seconds = _sessionSeconds;
      _sessionSeconds = 0;
      unawaited(_recordStatsSession(seconds));
    }
  }

  Future<void> _startStatsSession() async {
    final book = _currentBook;
    if (book == null) return;
    try {
      await _ref
          .read(listeningStatsServiceProvider)
          .startListeningSession(book);
    } catch (e, stack) {
      logger.e('Error starting stats session', error: e, stackTrace: stack);
    }
  }

  void _init() {
    _subscription = _mediaService.positionStream.listen((position) {
      if (_currentPath != null && _mediaService.isPlaying) {
        _debounceSave(
          _currentPath!,
          position.inMilliseconds / 1000.0,
          _mediaService.currentIndex,
        );
      }
    });

    _playingSubscription = _mediaService.playingStream.listen((playing) {
      if (!playing && _lastObservedPlaying) {
        _pausedAt = DateTime.now();
      } else if (playing && !_lastObservedPlaying) {
        final pausedAt = _pausedAt;
        _pausedAt = null;
        if (pausedAt != null && _currentBook != null) {
          final settings = _ref.read(appSettingsProvider);
          if (settings.smartRewindEnabled &&
              DateTime.now().difference(pausedAt) >=
                  const Duration(minutes: 5)) {
            final target =
                _mediaService.position -
                Duration(seconds: settings.smartRewindSeconds);
            unawaited(
              _mediaService.seek(target.isNegative ? Duration.zero : target),
            );
          }
        }
      }
      _lastObservedPlaying = playing;
    });

    // Stats sampling timer: ticks every 10s, records every 30s of playback.
    // A "session" starts when playback resumes after being idle, so pausing
    // for 25s must not silently drop the accumulated seconds.
    _statsTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (_currentPath == null || _currentBook == null) return;

      if (!_mediaService.isPlaying) {
        _flushPendingStats();
        _wasPlaying = false;
        return;
      }

      if (!_wasPlaying) {
        _wasPlaying = true;
        unawaited(_startStatsSession());
      }

      _sessionSeconds += 10;
      if (_sessionSeconds >= 30) {
        unawaited(_recordStatsSession(_sessionSeconds));
        _sessionSeconds = 0;
      }
    });

    _completedSubscription = _mediaService.completedStream.listen((completed) {
      if (!completed) return;
      if (!_isBookFinished()) return;
      unawaited(onPlaybackCompleted());
    });

    _chaptersSubscription = _mediaService.chaptersStream.listen((chapters) {
      final book = _currentBook;
      if (book == null || chapters.isEmpty) return;
      // Only single-file books get chapters persisted from mpv.
      if ((book.audioFiles?.length ?? 0) > 1) return;
      if ((book.internalChapters?.isNotEmpty ?? false)) return;

      final updatedChapters = chapters
          .map(
            (c) => ChapterMetadata(
              title: c.title,
              startTime: c.startTime,
              endTime: c.endTime,
            ),
          )
          .toList();

      // Re-read the book inside the service rather than saving the cached
      // instance, which was captured at resume time and would otherwise
      // overwrite progress/lastPlayed updates written since.
      _libraryService
          .saveChapters(book.path, updatedChapters)
          .then((_) {
            logger.i(
              'Saved ${chapters.length} chapters from mpv to DB for book: ${book.title}',
            );
          })
          .catchError((e, stack) {
            logger.e(
              'Error updating book chapters from mpv stream',
              error: e,
              stackTrace: stack,
            );
          });
    });
  }

  /// Whether the whole book (not just the current file) has finished.
  ///
  /// Requires the final playlist item to have completed *and* the saved
  /// position to sit at/after the completion threshold, so scrubbing to the
  /// end of an early file no longer marks the entire book complete.
  bool _isBookFinished() {
    final book = _currentBook;
    if (book == null) return false;

    final audioFiles = book.audioFiles ?? const <String>[];
    final playlistLength = audioFiles.isEmpty ? 1 : audioFiles.length;
    final currentIndex = _mediaService.currentIndex;

    final files = book.filesMetadata;
    final maxIndex = (files != null && files.isNotEmpty) ? files.length - 1 : 0;
    final trackIndex = currentIndex.clamp(0, maxIndex);

    final livePosition = _mediaService.position.inMilliseconds / 1000.0;
    double position = livePosition > 0
        ? livePosition
        : (book.positionSeconds ?? 0);
    if (files != null && files.length > 1) {
      double cumulative = 0;
      for (var i = 0; i < trackIndex && i < files.length; i++) {
        cumulative += files[i].duration ?? 0;
      }
      position += cumulative;
    }

    final dbTotal = book.durationSeconds;
    final total = (dbTotal != null && dbTotal > 0)
        ? dbTotal
        : (_mediaService.duration.inMilliseconds / 1000.0);

    return isBookPositionFinished(
      currentIndex: currentIndex,
      playlistLength: playlistLength,
      globalPositionSeconds: position,
      totalDurationSeconds: total,
    );
  }

  void setCurrentPath(String? path) {
    _ref.read(playbackStateProvider.notifier).setCurrentPath(path);
  }

  Future<void> _recordStatsSession(int seconds) async {
    if (_currentBook == null) return;

    try {
      final statsService = _ref.read(listeningStatsServiceProvider);
      final speed = _mediaService.playRate;
      await statsService.recordListeningTime(
        _currentBook!,
        seconds,
        playbackSpeed: speed,
      );
    } catch (e, stack) {
      logger.e('Error recording stats', error: e, stackTrace: stack);
    }
  }

  /// Marks current book as completed in stats and auto-plays next in series
  /// if enabled in settings.
  Future<void> onPlaybackCompleted() async {
    final finishedBook = _currentBook;
    if (finishedBook == null) return;

    try {
      final statsService = _ref.read(listeningStatsServiceProvider);
      await statsService.markBookAsCompleted(finishedBook);
    } catch (e, stack) {
      logger.e('Error marking book as completed', error: e, stackTrace: stack);
    }

    final settings = _ref.read(appSettingsProvider);
    if (settings.autoPlayNextInSeries &&
        finishedBook.series != null &&
        finishedBook.series!.isNotEmpty &&
        finishedBook.seriesIndex != null) {
      final nextBook = await _libraryService.getNextBookInSeries(
        finishedBook.series!,
        finishedBook.seriesIndex!,
      );
      if (nextBook?.path != null && _currentPath == finishedBook.path) {
        unawaited(resumeBook(nextBook!.path!));
      }
    }
  }

  int _resumeGeneration = 0;

  Future<void> resumeBook(String path) async {
    final generation = ++_resumeGeneration;
    _flushPendingStats();
    _wasPlaying = false;
    _debounceTimer?.cancel();
    if (_pendingSave && _currentPath != null) {
      unawaited(_performSave());
    }
    // Clear currentBook immediately so _statsTimer cannot attribute ticks to
    // the previous book while the new book's metadata/media are loading.
    _pausedAt = null;
    _ref.read(playbackStateProvider.notifier).setCurrentBook(null, path: path);

    // Find book to get last position and metadata
    double? lastPosition;
    List<String>? audioFiles;
    bool isDirectory = false;
    int? lastTrackIndex;

    final book = await _libraryService.getBookByPath(path);
    if (generation != _resumeGeneration) return;
    if (book != null) {
      _ref.read(playbackStateProvider.notifier).setCurrentBook(book, path: path);
      lastPosition = book.positionSeconds;
      audioFiles = book.audioFiles;
      isDirectory = book.isDirectory ?? false;
      lastTrackIndex = book.lastTrackIndex;
    } else {
      // The book was deleted or moved. Keeping the previous currentBook would
      // attribute this book's listening time and chapters to the old one.
      logger.w('No book found in library for path: $path');
      _ref.read(playbackStateProvider.notifier).setCurrentBook(null, path: path);
    }

    if (isDirectory && audioFiles != null && audioFiles.isNotEmpty) {
      if (audioFiles.length > 1) {
        final List<Chapter> chapters = [];
        double totalDurationSeconds = 0;
        List<Map<String, dynamic>> fileDataList = [];

        Book? bookObj = _currentBook;

        try {
          if (bookObj?.filesMetadata != null &&
              bookObj!.filesMetadata!.length == audioFiles.length) {
            fileDataList = bookObj.filesMetadata!
                .map(
                  (m) => {
                    'title': m.title,
                    'duration': m.duration,
                    'path': m.path,
                  },
                )
                .toList();
          } else {
            final futures = audioFiles.map((filePath) async {
              String fileTitle = p.basename(filePath);
              double? fileDuration;

              try {
                final meta = await parseFile(
                  filePath,
                  options: const ParseOptions(duration: true),
                );
                if (meta.common.title != null &&
                    meta.common.title!.isNotEmpty) {
                  fileTitle = meta.common.title!;
                }
                if (meta.format.duration != null) {
                  fileDuration = meta.format.duration!;
                }
              } catch (e, stack) {
                logger.w(
                  'Error reading metadata for file',
                  error: e,
                  stackTrace: stack,
                );
              }
              return {
                'title': fileTitle,
                'duration': fileDuration,
                'path': filePath,
              };
            }).toList();

            fileDataList = await Future.wait(futures);
            if (generation != _resumeGeneration) return;

            if (bookObj != null) {
              bookObj.filesMetadata = fileDataList
                  .map(
                    (d) => FileMetadata(
                      title: d['title'] as String,
                      duration: d['duration'] as double?,
                      path: d['path'] as String,
                    ),
                  )
                  .toList();
              await _libraryService.saveBook(bookObj);
              if (generation != _resumeGeneration) return;
            }
          }

          final metadataList =
              bookObj?.filesMetadata ??
              fileDataList
                  .map(
                    (d) => FileMetadata(
                      title: d['title'] as String?,
                      duration: d['duration'] as double?,
                      path: d['path'] as String?,
                    ),
                  )
                  .toList();
          final (builtChapters, builtTotalDuration) = buildMultiFileChapters(
            metadataList,
          );
          chapters.addAll(builtChapters);
          totalDurationSeconds += builtTotalDuration;
        } catch (e, stack) {
          logger.e(
            'Error processing multi-file book chapters',
            error: e,
            stackTrace: stack,
          );
        }

        await _mediaService.open(
          audioFiles,
          chapters: chapters,
          totalDuration: totalDurationSeconds > 0
              ? Duration(milliseconds: (totalDurationSeconds * 1000).toInt())
              : null,
        );
        if (generation != _resumeGeneration) return;

        if (lastTrackIndex != null &&
            lastTrackIndex >= 0 &&
            lastTrackIndex < audioFiles.length) {
          await _mediaService.jump(lastTrackIndex);
          if (generation != _resumeGeneration) return;
        }

        if (lastPosition != null && lastPosition > 0.1) {
          await _waitForTrackReadyAndSeek(
            Duration(milliseconds: (lastPosition * 1000).toInt()),
            generation,
          );
        }
        await _applyPerBookPlaybackPrefs(book, generation);
        return;
      }
    }

    await _mediaService.open(
      (audioFiles != null && audioFiles.isNotEmpty) ? audioFiles.first : path,
      chapters:
          (book?.internalChapters != null && book!.internalChapters!.isNotEmpty)
          ? book.internalChapters!
                .map(
                  (c) => Chapter(
                    title: c.title ?? '',
                    startTime: c.startTime ?? 0,
                    endTime: c.endTime,
                  ),
                )
                .toList()
          : null,
    );

    if (lastPosition != null && lastPosition > 0.1) {
      await _waitForTrackReadyAndSeek(
        Duration(milliseconds: (lastPosition * 1000).toInt()),
        generation,
      );
    }
    await _applyPerBookPlaybackPrefs(book, generation);
  }

  Future<void> _applyPerBookPlaybackPrefs(Book? book, int generation) async {
    if (generation != _resumeGeneration || _mediaService.isDisposed) return;
    final settings = _ref.read(appSettingsProvider);
    final speed = book?.preferredSpeed ?? 1.0;
    await _mediaService.setRate(speed);

    final presetIdx = book?.preferredPresetIndex;
    final preset =
        (presetIdx != null &&
            presetIdx >= 0 &&
            presetIdx < AudioPreset.values.length)
        ? AudioPreset.values[presetIdx]
        : settings.audioPreset;
    await _mediaService.setAudioFilter(preset.filter);
  }

  Future<void> setBookSpeed(double speed) async {
    final rounded = ((speed * 100).round() / 100.0).clamp(0.5, 3.0);
    await _mediaService.setRate(rounded);
    final path = _currentPath;
    if (path != null) {
      _currentBook?.preferredSpeed = rounded;
      await _libraryService.saveBookPlaybackPrefs(path, speed: rounded);
    }
  }

  Future<void> setBookAudioPreset(AudioPreset preset) async {
    await _mediaService.setAudioFilter(preset.filter);
    final path = _currentPath;
    if (path != null) {
      _currentBook?.preferredPresetIndex = preset.index;
      await _libraryService.saveBookPlaybackPrefs(
        path,
        presetIndex: preset.index,
      );
    }
  }

  Future<void> _waitForTrackReadyAndSeek(
    Duration target,
    int generation,
  ) async {
    try {
      if (_mediaService.duration <= Duration.zero) {
        await _mediaService.durationStream
            .firstWhere((d) => d > Duration.zero)
            .timeout(
              const Duration(seconds: 3),
              onTimeout: () => Duration.zero,
            );
      }
      if (generation != _resumeGeneration || _mediaService.isDisposed) return;
      await _mediaService.seek(target);
    } catch (e, stack) {
      logger.e('Error seeking during resume', error: e, stackTrace: stack);
    }
  }

  void _debounceSave(String path, double seconds, int trackIndex) {
    _lastPosition = seconds;
    _lastTrackIndex = trackIndex;
    _pendingSave = true;

    if (_debounceTimer?.isActive ?? false) return;

    _debounceTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_performSave());
    });
  }

  Future<void> _performSave() async {
    final path = _currentPath;
    // Clear the flag unconditionally. Leaving it set when there is nothing to
    // save made dispose() re-save stale data forever.
    _pendingSave = false;
    if (path == null) return;
    if (_currentBook?.path == path) {
      _ref
          .read(playbackStateProvider.notifier)
          .updateCurrentBookProgress(_lastPosition, _lastTrackIndex);
    }
    await _libraryService.updateProgress(
      path,
      _lastPosition,
      trackIndex: _lastTrackIndex,
    );
  }

  /// Forces a save immediately. Used during app shutdown and window close.
  Future<void> forceSave() async {
    _debounceTimer?.cancel();
    await _performSave();
  }

  void dispose() {
    _subscription?.cancel();
    _completedSubscription?.cancel();
    _chaptersSubscription?.cancel();
    _playingSubscription?.cancel();
    _debounceTimer?.cancel();
    _statsTimer?.cancel();

    // Record any pending stats time (best-effort; container may be tearing down)
    try {
      _flushPendingStats();
    } catch (_) {}

    if (_pendingSave && _currentPath != null) {
      // Best effort save on dispose
      unawaited(
        _libraryService.updateProgress(
          _currentPath!,
          _lastPosition,
          trackIndex: _lastTrackIndex,
        ),
      );
    }
  }
}

bool isBookPositionFinished({
  required int currentIndex,
  required int playlistLength,
  required double globalPositionSeconds,
  required double totalDurationSeconds,
}) {
  final isLastItem = playlistLength <= 1 || currentIndex >= playlistLength - 1;
  if (!isLastItem) return false;
  if (totalDurationSeconds <= 0) return false;
  return (globalPositionSeconds / totalDurationSeconds) >=
      AppConstants.bookCompletionThreshold;
}

(List<Chapter> chapters, double totalDuration) buildMultiFileChapters(
  List<FileMetadata> files,
) {
  final List<Chapter> chapters = [];
  double totalDuration = 0;
  double currentStartTime = 0;

  for (var i = 0; i < files.length; i++) {
    final file = files[i];
    final duration = file.duration;
    final title = (file.title != null && file.title!.isNotEmpty)
        ? file.title!
        : 'Track ${i + 1}';

    final start = currentStartTime;
    if (duration != null) {
      final end = currentStartTime + duration;
      chapters.add(Chapter(title: title, startTime: start, endTime: end));
      currentStartTime = end;
      totalDuration += duration;
    } else {
      // Unknown duration: leave startTime/endTime null-safe and advance by
      // nothing, but keep the chapter index aligned with the playlist item so
      // jumping to it still selects the right file.
      chapters.add(Chapter(title: title, startTime: start));
    }
  }

  return (chapters, totalDuration);
}
