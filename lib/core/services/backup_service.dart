import 'dart:convert';
import 'package:canto_sync/core/data/isar_provider.dart';
import 'package:canto_sync/core/data/keyboard_shortcuts.dart';
import 'package:canto_sync/core/services/app_settings_service.dart';
import 'package:canto_sync/core/utils/format_duration.dart';
import 'package:canto_sync/core/utils/logger.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/stats/data/listening_stats.dart';
import 'package:isar_community/isar.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'backup_service.g.dart';

@Riverpod(keepAlive: true)
BackupService backupService(Ref ref) {
  final isar = ref.watch(isarProvider);
  return BackupService(isar);
}

class BackupRestoreResult {
  const BackupRestoreResult({
    required this.booksUpdated,
    required this.shortcutsRestored,
    required this.dailyStatsRestored,
  });

  final int booksUpdated;
  final int shortcutsRestored;
  final int dailyStatsRestored;
}

class BackupService {
  BackupService(this._isar);

  final Isar _isar;
  static const int currentBackupVersion = 1;

  Future<String> exportToJson() async {
    final books = await _isar.books.where().findAll();
    final settings = await _isar.isarAppSettings.get(kSettingsId);
    final shortcuts = await _isar.keyboardShortcuts.where().findAll();
    final dailyStats = await _isar.dailyListeningStats.where().findAll();
    final authorStats = await _isar.authorStats.where().findAll();
    final bookStats = await _isar.bookCompletionStats.where().findAll();
    final speedPref = await _isar.listeningSpeedPreferences.get(
      ListeningSpeedPreference.kSpeedPreferenceId,
    );

    final payload = <String, dynamic>{
      'version': currentBackupVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'books': books.map(_bookToMap).toList(),
      if (settings != null) 'settings': _settingsToMap(settings),
      'shortcuts': shortcuts.map(_shortcutToMap).toList(),
      'stats': {
        'daily': dailyStats
            .map(
              (d) => {
                'date': d.date,
                'totalSecondsListened': d.totalSecondsListened,
                'booksListened': d.booksListened,
                'listeningSessions': d.listeningSessions,
              },
            )
            .toList(),
        'authors': authorStats
            .map(
              (a) => {
                'authorName': a.authorName,
                'totalSecondsListened': a.totalSecondsListened,
                'booksCompleted': a.booksCompleted,
                'booksStarted': a.booksStarted,
                'bookTitles': a.bookTitles,
              },
            )
            .toList(),
        'bookCompletion': bookStats
            .map(
              (b) => {
                'bookPath': b.bookPath,
                'bookTitle': b.bookTitle,
                'author': b.author,
                'isCompleted': b.isCompleted,
                'totalSecondsListened': b.totalSecondsListened,
                'startedDate': b.startedDate?.toIso8601String(),
                'completedDate': b.completedDate?.toIso8601String(),
              },
            )
            .toList(),
        if (speedPref != null)
          'speedPreference': {
            'averageSpeed': speedPref.averageSpeed,
            'totalSessionsAtSpeed': speedPref.totalSessionsAtSpeed,
            'speedUsageCountJson': speedPref.speedUsageCountJson,
          },
      },
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<BackupRestoreResult> importFromJson(String jsonContent) async {
    final decoded = json.decode(jsonContent);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Invalid backup format: root must be JSON object',
      );
    }

    final version = decoded['version'];
    if (version is! int || version > currentBackupVersion) {
      throw FormatException('Unsupported backup version: $version');
    }

    int booksUpdated = 0;
    int shortcutsRestored = 0;
    int dailyStatsRestored = 0;

    await _isar.writeTxn(() async {
      final rawBooks = decoded['books'];
      if (rawBooks is List) {
        for (final item in rawBooks) {
          if (item is! Map<String, dynamic>) continue;
          final path = item['path'] as String?;
          if (path == null || path.isEmpty) continue;

          final existing = await _isar.books
              .where()
              .pathEqualTo(path)
              .findFirst();
          if (existing != null) {
            _applyBookMap(existing, item);
            await _isar.books.put(existing);
            booksUpdated++;
          }
        }
      }

      final rawSettings = decoded['settings'];
      if (rawSettings is Map<String, dynamic>) {
        final settings =
            await _isar.isarAppSettings.get(kSettingsId) ?? IsarAppSettings();
        _applySettingsMap(settings, rawSettings);
        await _isar.isarAppSettings.put(settings);
      }

      final rawShortcuts = decoded['shortcuts'];
      if (rawShortcuts is List && rawShortcuts.isNotEmpty) {
        final parsed = <KeyboardShortcut>[];
        for (final item in rawShortcuts) {
          if (item is! Map<String, dynamic>) continue;
          final action = item['action'] as String?;
          final key = item['key'] as String?;
          if (action == null || key == null) continue;
          parsed.add(
            KeyboardShortcut(
              action: action,
              keyValue: key,
              ctrl: (item['ctrl'] as bool?) ?? false,
              alt: (item['alt'] as bool?) ?? false,
              shift: (item['shift'] as bool?) ?? false,
              description:
                  (item['description'] as String?) ??
                  ShortcutAction.descriptions[action] ??
                  action,
            ),
          );
        }
        if (parsed.isNotEmpty) {
          await _isar.keyboardShortcuts.clear();
          await _isar.keyboardShortcuts.putAll(parsed);
          shortcutsRestored = parsed.length;
        }
      }

      final rawStats = decoded['stats'];
      if (rawStats is Map<String, dynamic>) {
        final rawDaily = rawStats['daily'];
        if (rawDaily is List) {
          await _isar.dailyListeningStats.clear();
          final daily = <DailyListeningStats>[];
          for (final item in rawDaily) {
            if (item is! Map<String, dynamic>) continue;
            final date = item['date'] as String?;
            if (date == null) continue;
            final d = DailyListeningStats(
              date: date,
              totalSecondsListened:
                  (item['totalSecondsListened'] as num?)?.toInt() ?? 0,
              listeningSessions:
                  (item['listeningSessions'] as num?)?.toInt() ?? 0,
            );
            final booksList = item['booksListened'];
            if (booksList is List) {
              d.booksListened = booksList.whereType<String>().toList();
            }
            daily.add(d);
          }
          if (daily.isNotEmpty) {
            await _isar.dailyListeningStats.putAll(daily);
            dailyStatsRestored = daily.length;
          }
        }

        final rawAuthors = rawStats['authors'];
        if (rawAuthors is List) {
          await _isar.authorStats.clear();
          final authors = <AuthorStats>[];
          for (final item in rawAuthors) {
            if (item is! Map<String, dynamic>) continue;
            final name = item['authorName'] as String?;
            if (name == null) continue;
            final a = AuthorStats(
              authorName: name,
              totalSecondsListened:
                  (item['totalSecondsListened'] as num?)?.toInt() ?? 0,
              booksCompleted: (item['booksCompleted'] as num?)?.toInt() ?? 0,
              booksStarted: (item['booksStarted'] as num?)?.toInt() ?? 0,
            );
            final titles = item['bookTitles'];
            if (titles is List) {
              a.bookTitles = titles.whereType<String>().toList();
            }
            authors.add(a);
          }
          if (authors.isNotEmpty) {
            await _isar.authorStats.putAll(authors);
          }
        }

        final rawCompletion = rawStats['bookCompletion'];
        if (rawCompletion is List) {
          await _isar.bookCompletionStats.clear();
          final completions = <BookCompletionStats>[];
          for (final item in rawCompletion) {
            if (item is! Map<String, dynamic>) continue;
            final bookPath = item['bookPath'] as String?;
            if (bookPath == null) continue;
            completions.add(
              BookCompletionStats(
                bookPath: bookPath,
                bookTitle: (item['bookTitle'] as String?) ?? 'Unknown',
                author: (item['author'] as String?) ?? 'Unknown Author',
                isCompleted: (item['isCompleted'] as bool?) ?? false,
                totalSecondsListened:
                    (item['totalSecondsListened'] as num?)?.toInt() ?? 0,
                startedDate:
                    DateTime.tryParse(item['startedDate'] as String? ?? '') ??
                    DateTime.now(),
                completedDate: DateTime.tryParse(
                  item['completedDate'] as String? ?? '',
                ),
              ),
            );
          }
          if (completions.isNotEmpty) {
            await _isar.bookCompletionStats.putAll(completions);
          }
        }

        final rawSpeed = rawStats['speedPreference'];
        if (rawSpeed is Map<String, dynamic>) {
          final pref = ListeningSpeedPreference(
            averageSpeed: (rawSpeed['averageSpeed'] as num?)?.toDouble() ?? 1.0,
            totalSessionsAtSpeed:
                (rawSpeed['totalSessionsAtSpeed'] as num?)?.toInt() ?? 0,
            speedUsageCountJson: rawSpeed['speedUsageCountJson'] as String?,
          );
          await _isar.listeningSpeedPreferences.put(pref);
        }
      }
    });

    logger.i(
      'Backup restored: $booksUpdated books, $shortcutsRestored shortcuts, '
      '$dailyStatsRestored daily stats.',
    );

    return BackupRestoreResult(
      booksUpdated: booksUpdated,
      shortcutsRestored: shortcutsRestored,
      dailyStatsRestored: dailyStatsRestored,
    );
  }

  Map<String, dynamic> _bookToMap(Book book) => {
    'path': book.path,
    'title': book.title,
    'author': book.author,
    'narrator': book.narrator,
    'album': book.album,
    'series': book.series,
    'seriesIndex': book.seriesIndex,
    'description': book.description,
    'positionSeconds': book.positionSeconds,
    'lastTrackIndex': book.lastTrackIndex,
    'lastPlayed': book.lastPlayed?.toIso8601String(),
    'collections': book.collections,
    'preferredSpeed': book.preferredSpeed,
    'preferredPresetIndex': book.preferredPresetIndex,
    'bookmarks': (book.bookmarks ?? [])
        .map(
          (b) => {
            'label': b.label,
            'timestampSeconds': b.timestampSeconds,
            'createdAt': b.createdAt?.toIso8601String(),
            'note': b.note,
          },
        )
        .toList(),
  };

  void _applyBookMap(Book book, Map<String, dynamic> map) {
    if (map['title'] is String) book.title = map['title'] as String;
    if (map['author'] is String) book.author = map['author'] as String;
    if (map['narrator'] is String) book.narrator = map['narrator'] as String;
    if (map['album'] is String) book.album = map['album'] as String;
    if (map['series'] is String) book.series = map['series'] as String;
    if (map['seriesIndex'] is int) book.seriesIndex = map['seriesIndex'] as int;
    if (map['description'] is String) {
      book.description = map['description'] as String;
    }
    if (map['positionSeconds'] is num) {
      book.positionSeconds = (map['positionSeconds'] as num).toDouble();
    }
    if (map['lastTrackIndex'] is int) {
      book.lastTrackIndex = map['lastTrackIndex'] as int;
    }
    if (map['lastPlayed'] is String) {
      book.lastPlayed = DateTime.tryParse(map['lastPlayed'] as String);
    }
    if (map['collections'] is List) {
      book.collections = (map['collections'] as List)
          .whereType<String>()
          .toList();
    }
    if (map['preferredSpeed'] is num) {
      book.preferredSpeed = (map['preferredSpeed'] as num).toDouble();
    }
    if (map['preferredPresetIndex'] is int) {
      book.preferredPresetIndex = map['preferredPresetIndex'] as int;
    }
    if (map['bookmarks'] is List) {
      book.bookmarks = (map['bookmarks'] as List)
          .whereType<Map<String, dynamic>>()
          .map(
            (b) => Bookmark(
              label: b['label'] as String?,
              timestampSeconds: (b['timestampSeconds'] as num?)?.toDouble(),
              createdAt: DateTime.tryParse(b['createdAt'] as String? ?? ''),
              note: b['note'] as String?,
            ),
          )
          .toList();
    }
  }

  Map<String, dynamic> _settingsToMap(IsarAppSettings s) => {
    'themeMode': s.themeMode.index,
    'audioPreset': s.audioPreset.index,
    'libraryPaths': s.libraryPaths,
    'skipSilence': s.skipSilence,
    'loudnessNormalization': s.loudnessNormalization,
    'playerThemeMode': s.playerThemeMode.index,
    'showWaveform': s.showWaveform,
    'showCoverReflection': s.showCoverReflection,
    'skipBackwardSeconds': s.skipBackwardSeconds,
    'skipForwardSeconds': s.skipForwardSeconds,
    'smartRewindEnabled': s.smartRewindEnabled,
    'smartRewindSeconds': s.smartRewindSeconds,
    'autoPlayNextInSeries': s.autoPlayNextInSeries,
    'dailyGoalMinutes': s.dailyGoalMinutes,
  };

  void _applySettingsMap(IsarAppSettings s, Map<String, dynamic> map) {
    if (map['audioPreset'] is int) {
      final idx = (map['audioPreset'] as int).clamp(
        0,
        AudioPreset.values.length - 1,
      );
      s.audioPreset = AudioPreset.values[idx];
    }
    if (map['libraryPaths'] is List) {
      s.libraryPaths = (map['libraryPaths'] as List)
          .whereType<String>()
          .toList();
    }
    if (map['skipSilence'] is bool) {
      s.skipSilence = map['skipSilence'] as bool;
    }
    if (map['loudnessNormalization'] is bool) {
      s.loudnessNormalization = map['loudnessNormalization'] as bool;
    }
    if (map['playerThemeMode'] is int) {
      final idx = (map['playerThemeMode'] as int).clamp(
        0,
        PlayerThemeMode.values.length - 1,
      );
      s.playerThemeMode = PlayerThemeMode.values[idx];
    }
    if (map['showWaveform'] is bool) {
      s.showWaveform = map['showWaveform'] as bool;
    }
    if (map['showCoverReflection'] is bool) {
      s.showCoverReflection = map['showCoverReflection'] as bool;
    }
    if (map['skipBackwardSeconds'] is int) {
      s.skipBackwardSeconds = (map['skipBackwardSeconds'] as int).clamp(5, 120);
    }
    if (map['skipForwardSeconds'] is int) {
      s.skipForwardSeconds = (map['skipForwardSeconds'] as int).clamp(5, 120);
    }
    if (map['smartRewindEnabled'] is bool) {
      s.smartRewindEnabled = map['smartRewindEnabled'] as bool;
    }
    if (map['smartRewindSeconds'] is int) {
      s.smartRewindSeconds = (map['smartRewindSeconds'] as int).clamp(1, 30);
    }
    if (map['autoPlayNextInSeries'] is bool) {
      s.autoPlayNextInSeries = map['autoPlayNextInSeries'] as bool;
    }
    if (map['dailyGoalMinutes'] is int) {
      s.dailyGoalMinutes = (map['dailyGoalMinutes'] as int).clamp(5, 480);
    }
  }

  Map<String, dynamic> _shortcutToMap(KeyboardShortcut s) => {
    'action': s.action,
    'key': s.key,
    'ctrl': s.ctrl,
    'alt': s.alt,
    'shift': s.shift,
    'description': s.description,
  };
}

/// Formats a [Book]'s bookmarks and notes into a clean Markdown document.
String exportBookmarksToMarkdown(Book book) {
  final buffer = StringBuffer();
  buffer.writeln('# ${book.title ?? 'Unknown Audiobook'}');
  if (book.author != null && book.author!.isNotEmpty) {
    buffer.writeln('**Author:** ${book.author}');
  }
  buffer.writeln();
  buffer.writeln('## Bookmarks & Notes');
  buffer.writeln();

  final bookmarks = book.bookmarks ?? const <Bookmark>[];
  if (bookmarks.isEmpty) {
    buffer.writeln('_No bookmarks saved._');
    return buffer.toString();
  }

  for (final b in bookmarks) {
    final ts = formatDuration(
      Duration(milliseconds: ((b.timestampSeconds ?? 0) * 1000).round()),
    );
    final label = (b.label != null && b.label!.isNotEmpty)
        ? b.label!
        : 'Bookmark';
    buffer.writeln('- **[$ts]** $label');
    if (b.note != null && b.note!.trim().isNotEmpty) {
      buffer.writeln('  > ${b.note!.trim().replaceAll('\n', '\n  > ')}');
    }
  }

  return buffer.toString();
}
