import 'package:isar_community/isar.dart';
import 'package:rxdart/rxdart.dart';
import 'package:canto_sync/core/data/isar_provider.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/stats/data/listening_stats.dart';
import 'dart:convert';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'stats_service.g.dart';

enum StatsTimeRange {
  week('This Week', 7),
  month('Last 30 Days', 30),
  year('This Year', 365),
  allTime('All Time', null);

  const StatsTimeRange(this.label, this.days);
  final String label;
  final int? days;
}

@riverpod
class StatsTimeRangeFilter extends _$StatsTimeRangeFilter {
  @override
  StatsTimeRange build() => StatsTimeRange.allTime;

  void setRange(StatsTimeRange range) => state = range;
}

@Riverpod(keepAlive: true)
ListeningStatsService listeningStatsService(Ref ref) {
  final isar = ref.watch(isarProvider);
  return ListeningStatsService(isar);
}

@riverpod
Stream<ListeningStatsSummary> listeningStats(Ref ref) {
  final service = ref.watch(listeningStatsServiceProvider);
  final range = ref.watch(statsTimeRangeFilterProvider);
  return service.watchStats(range: range);
}

class ListeningStatsSummary {
  ListeningStatsSummary({
    required this.totalHoursListened,
    required this.totalBooksCompleted,
    required this.totalBooksStarted,
    required this.currentStreak,
    required this.longestStreak,
    required this.last30Days,
    required this.topAuthors,
    required this.averageListeningSpeed,
    required this.totalListeningSessions,
    required this.weeklyActivity,
    this.todaySecondsListened = 0,
  });
  final double totalHoursListened;
  final int totalBooksCompleted;
  final int totalBooksStarted;
  final int currentStreak;
  final int longestStreak;
  final List<DailyListeningStats> last30Days;
  final List<AuthorStats> topAuthors;
  final double averageListeningSpeed;
  final int totalListeningSessions;
  final Map<String, int> weeklyActivity;
  final int todaySecondsListened;
}

class ListeningStatsService {
  ListeningStatsService(this._isar);
  final Isar _isar;

  Stream<ListeningStatsSummary> watchStats({
    StatsTimeRange range = StatsTimeRange.allTime,
  }) {
    final dailyStream = _isar.dailyListeningStats.where().watch(
      fireImmediately: true,
    );
    final authorStream = _isar.authorStats.where().watch(fireImmediately: true);
    final bookStream = _isar.bookCompletionStats.where().watch(
      fireImmediately: true,
    );
    final speedStream = _isar.listeningSpeedPreferences.where().watch(
      fireImmediately: true,
    );

    return Rx.combineLatest4(
      dailyStream,
      authorStream,
      bookStream,
      speedStream,
      (daily, authors, books, speeds) {
        final speedPref = speeds.isNotEmpty
            ? speeds.first
            : ListeningSpeedPreference();
        return _calculateStatsFromLists(
          daily,
          authors,
          books,
          speedPref,
          range: range,
        );
      },
    );
  }

  ListeningStatsSummary _calculateStatsFromLists(
    List<DailyListeningStats> dailyStats,
    List<AuthorStats> authorStats,
    List<BookCompletionStats> bookStats,
    ListeningSpeedPreference speedPref, {
    StatsTimeRange range = StatsTimeRange.allTime,
  }) {
    final todayStr = _formatDate(DateTime.now());
    int todaySeconds = 0;
    for (final d in dailyStats) {
      if (d.date == todayStr) {
        todaySeconds += d.totalSecondsListened;
      }
    }

    final scopedDaily = filterDailyStatsByRange(dailyStats, range);

    // Calculate totals
    double totalHours = 0;
    int totalSessions = 0;
    for (final day in scopedDaily) {
      totalHours += day.totalHours;
      totalSessions += day.listeningSessions;
    }

    final completedBooks = bookStats.where((b) => b.isCompleted).length;
    final startedBooks = bookStats.length;

    // Calculate streaks from full dailyStats so streaks aren't clipped by filter
    final streaks = _calculateStreaks(dailyStats);

    // Get last 30 days
    final last30Days = _getLast30Days(dailyStats);

    // Get top authors by hours
    final sortedAuthors = authorStats.toList()
      ..sort((a, b) => b.totalHours.compareTo(a.totalHours));
    final topAuthors = sortedAuthors.take(5).toList();

    // Weekly activity
    final weeklyActivity = _calculateWeeklyActivity(scopedDaily);

    return ListeningStatsSummary(
      totalHoursListened: totalHours,
      totalBooksCompleted: completedBooks,
      totalBooksStarted: startedBooks,
      currentStreak: streaks['current'] ?? 0,
      longestStreak: streaks['longest'] ?? 0,
      last30Days: last30Days,
      topAuthors: topAuthors,
      averageListeningSpeed: speedPref.averageSpeed,
      totalListeningSessions: totalSessions,
      weeklyActivity: weeklyActivity,
      todaySecondsListened: todaySeconds,
    );
  }

  Map<String, int> _calculateStreaks(List<DailyListeningStats> stats) {
    if (stats.isEmpty) return {'current': 0, 'longest': 0};

    // De-duplicate before walking. The longest-streak loop below advances one
    // day at a time and compares against the raw list, so a repeated date
    // breaks the chain and under-counts the streak.
    final sortedDates = stats.map((s) => s.date).toSet().toList()..sort();
    final datesWithActivity = sortedDates.toSet();

    int currentStreak = 0;
    int longestStreak = 0;
    int currentCount = 0;

    final today = _formatDate(DateTime.now());
    final yesterday = _formatDate(
      DateTime.now().subtract(const Duration(days: 1)),
    );

    // Check if listening happened today or yesterday for current streak
    if (datesWithActivity.contains(today) ||
        datesWithActivity.contains(yesterday)) {
      // Calculate current streak
      DateTime checkDate = datesWithActivity.contains(today)
          ? DateTime.now()
          : DateTime.now().subtract(const Duration(days: 1));

      while (datesWithActivity.contains(_formatDate(checkDate))) {
        currentStreak++;
        checkDate = DateTime(
          checkDate.year,
          checkDate.month,
          checkDate.day - 1,
        );
      }
    }

    // Calculate longest streak
    DateTime? streakStart;
    for (int i = 0; i < sortedDates.length; i++) {
      final currentDate = DateTime.parse(sortedDates[i]);

      if (streakStart == null) {
        streakStart = currentDate;
        currentCount = 1;
      } else {
        final expectedDate = DateTime(
          streakStart.year,
          streakStart.month,
          streakStart.day + currentCount,
        );
        if (_formatDate(expectedDate) == sortedDates[i]) {
          currentCount++;
        } else {
          longestStreak = currentCount > longestStreak
              ? currentCount
              : longestStreak;
          streakStart = currentDate;
          currentCount = 1;
        }
      }
    }
    longestStreak = currentCount > longestStreak ? currentCount : longestStreak;

    return {'current': currentStreak, 'longest': longestStreak};
  }

  List<DailyListeningStats> _getLast30Days(List<DailyListeningStats> allStats) {
    final today = DateTime.now();
    final last30 = <DailyListeningStats>[];

    for (int i = 29; i >= 0; i--) {
      final date = today.subtract(Duration(days: i));
      final dateStr = _formatDate(date);

      final existing = allStats.firstWhere(
        (s) => s.date == dateStr,
        orElse: () => DailyListeningStats(date: dateStr),
      );

      last30.add(existing);
    }

    return last30;
  }

  Map<String, int> _calculateWeeklyActivity(List<DailyListeningStats> stats) {
    final days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final activity = <String, int>{};

    for (final day in days) {
      activity[day] = 0;
    }

    for (final stat in stats) {
      final date = DateTime.tryParse(stat.date);
      if (date == null) continue;
      final dayName = days[date.weekday - 1];
      activity[dayName] = (activity[dayName] ?? 0) + stat.totalSecondsListened;
    }

    return activity;
  }

  Map<String, int> calculateStreaksForTesting(
    List<DailyListeningStats> stats,
  ) => _calculateStreaks(stats);

  Map<String, int> calculateWeeklyActivityForTesting(
    List<DailyListeningStats> stats,
  ) => _calculateWeeklyActivity(stats);

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  Future<void> recordListeningTime(
    Book book,
    int secondsListened, {
    double? playbackSpeed,
  }) async {
    if (secondsListened <= 0) return;

    final today = _formatDate(DateTime.now());
    final bookPath = book.path ?? '';
    final authorName = book.author ?? 'Unknown Author';

    await _isar.writeTxn(() async {
      // Update daily stats
      var dailyStats = await _isar.dailyListeningStats
          .filter()
          .dateEqualTo(today)
          .findFirst();
      dailyStats ??= DailyListeningStats(date: today);
      dailyStats.totalSecondsListened += secondsListened;
      if (!dailyStats.booksListened.contains(bookPath)) {
        dailyStats.booksListened.add(bookPath);
      }
      // A "session" is a continuous stretch of playback, not each stats sample.
      // The caller passes `isNewSession` only when playback resumed from idle,
      // so a 2 hour listen counts as 1 session rather than 240.
      await _isar.dailyListeningStats.put(dailyStats);

      // Update author stats
      var authorStats = await _isar.authorStats
          .filter()
          .authorNameEqualTo(authorName)
          .findFirst();
      authorStats ??= AuthorStats(authorName: authorName);
      authorStats.totalSecondsListened += secondsListened;
      // Key by path, not title: two different books sharing a title are two
      // books, and a renamed book must not count as a second "start".
      if (!authorStats.bookTitles.contains(bookPath)) {
        authorStats.bookTitles.add(bookPath);
        authorStats.booksStarted++;
      }
      await _isar.authorStats.put(authorStats);

      // Update book stats
      var bookStats = await _isar.bookCompletionStats
          .filter()
          .bookPathEqualTo(bookPath)
          .findFirst();
      bookStats ??= BookCompletionStats(
        bookPath: bookPath,
        bookTitle: book.title ?? 'Unknown',
        author: authorName,
        startedDate: DateTime.now(),
      );
      bookStats.totalSecondsListened += secondsListened;
      await _isar.bookCompletionStats.put(bookStats);

      // Update speed preference if provided
      if (playbackSpeed != null) {
        final speedPref =
            await _isar.listeningSpeedPreferences.get(
              ListeningSpeedPreference.kSpeedPreferenceId,
            ) ??
            ListeningSpeedPreference();
        final speedUsage = parseSpeedUsageJson(speedPref.speedUsageCountJson);

        speedUsage[playbackSpeed] = (speedUsage[playbackSpeed] ?? 0) + 1;
        speedPref.totalSessionsAtSpeed++;

        speedPref.averageSpeed = calculateWeightedAverageSpeed(
          speedUsage,
          currentAverage: speedPref.averageSpeed,
        );

        speedPref.speedUsageCountJson = json.encode(
          speedUsage.map((k, v) => MapEntry(k.toString(), v)),
        );
        speedPref.id = ListeningSpeedPreference.kSpeedPreferenceId;
        await _isar.listeningSpeedPreferences.put(speedPref);
      }
    });
  }

  /// Marks a playback session as started for today, incrementing the daily
  /// session counter exactly once per continuous stretch of listening.
  Future<void> startListeningSession(Book book) async {
    final today = _formatDate(DateTime.now());
    await _isar.writeTxn(() async {
      final dailyStats =
          await _isar.dailyListeningStats
              .filter()
              .dateEqualTo(today)
              .findFirst() ??
          DailyListeningStats(date: today);
      dailyStats.listeningSessions++;
      await _isar.dailyListeningStats.put(dailyStats);
    });
  }

  Future<void> markBookAsCompleted(Book book) async {
    final bookPath = book.path ?? '';
    final authorName = book.author ?? 'Unknown Author';

    await _isar.writeTxn(() async {
      var bookStats = await _isar.bookCompletionStats
          .filter()
          .bookPathEqualTo(bookPath)
          .findFirst();
      final bool wasAlreadyCompleted = bookStats?.isCompleted ?? false;

      bookStats ??= BookCompletionStats(
        bookPath: bookPath,
        bookTitle: book.title ?? 'Unknown',
        author: authorName,
        startedDate: DateTime.now(),
      );

      bookStats.isCompleted = true;
      bookStats.completedDate = DateTime.now();
      await _isar.bookCompletionStats.put(bookStats);

      // Update author completed count only on first completion
      if (!wasAlreadyCompleted) {
        final authorStats = await _isar.authorStats
            .filter()
            .authorNameEqualTo(authorName)
            .findFirst();
        if (authorStats == null) {
          // The book finished before any 30s sample landed, so no AuthorStats
          // row exists yet. Create one rather than dropping the completion.
          final created = AuthorStats(
            authorName: authorName,
            booksStarted: 1,
            booksCompleted: 1,
          );
          created.bookTitles = [bookPath];
          await _isar.authorStats.put(created);
        } else {
          authorStats.booksCompleted++;
          await _isar.authorStats.put(authorStats);
        }
      }
    });
  }

  Future<void> resetAllStats() async {
    await _isar.writeTxn(() async {
      await _isar.dailyListeningStats.clear();
      await _isar.authorStats.clear();
      await _isar.bookCompletionStats.clear();
      await _isar.listeningSpeedPreferences.clear();
    });
  }
}

Map<double, int> parseSpeedUsageJson(String? jsonString) {
  if (jsonString == null || jsonString.isEmpty) return {};
  try {
    final Map<String, dynamic> decoded = json.decode(jsonString);
    return decoded.map(
      (key, value) =>
          MapEntry(double.parse(key.toString()), (value as num).toInt()),
    );
  } catch (_) {
    return {};
  }
}

double calculateWeightedAverageSpeed(
  Map<double, int> speedUsage, {
  double currentAverage = 1.0,
}) {
  double totalWeight = 0;
  double weightedSum = 0;
  speedUsage.forEach((speed, count) {
    weightedSum += speed * count;
    totalWeight += count;
  });

  if (totalWeight > 0) {
    return weightedSum / totalWeight;
  }
  return currentAverage;
}

List<DailyListeningStats> filterDailyStatsByRange(
  List<DailyListeningStats> stats,
  StatsTimeRange range, {
  DateTime? now,
}) {
  final days = range.days;
  if (days == null) return stats;
  final refDate = now ?? DateTime.now();
  final cutoff = DateTime(
    refDate.year,
    refDate.month,
    refDate.day,
  ).subtract(Duration(days: days - 1));
  return stats.where((s) {
    final parsed = DateTime.tryParse(s.date);
    if (parsed == null) return false;
    return !parsed.isBefore(cutoff);
  }).toList();
}
