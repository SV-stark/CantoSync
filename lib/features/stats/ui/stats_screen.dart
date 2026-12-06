import 'package:fluent_ui/fluent_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:canto_sync/core/constants/app_constants.dart';
import 'package:canto_sync/core/services/app_settings_service.dart';
import 'package:canto_sync/core/services/playback_state.dart';
import 'package:canto_sync/core/ui/theme/semantic_colors.dart';
import 'package:canto_sync/features/stats/data/stats_service.dart';
import 'package:canto_sync/features/stats/data/listening_stats.dart';

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(listeningStatsProvider);
    final selectedRange = ref.watch(statsTimeRangeFilterProvider);
    final goalMinutes = ref.watch(appSettingsProvider).dailyGoalMinutes;
    final hasMiniPlayer =
        ref.watch(playbackStateProvider.select((s) => s.currentPath)) != null;
    final bottomPadding = hasMiniPlayer
        ? AppConstants.miniPlayerClearance
        : 16.0;

    return ScaffoldPage(
      header: PageHeader(
        title: const Text('Listening Statistics'),
        commandBar: ComboBox<StatsTimeRange>(
          value: selectedRange,
          items: StatsTimeRange.values
              .map(
                (r) => ComboBoxItem<StatsTimeRange>(
                  value: r,
                  child: Text(r.label),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) {
              ref.read(statsTimeRangeFilterProvider.notifier).setRange(value);
            }
          },
        ),
      ),
      content: statsAsync.when(
        data: (stats) => _buildContent(
          context,
          stats,
          bottomPadding,
          goalMinutes: goalMinutes,
        ),
        loading: () => Skeletonizer(
          enabled: true,
          child: _buildContent(
            context,
            ListeningStatsSummary(
              totalHoursListened: 12.5,
              totalBooksCompleted: 3,
              totalBooksStarted: 5,
              currentStreak: 4,
              longestStreak: 10,
              last30Days: const [],
              topAuthors: const [],
              averageListeningSpeed: 1.25,
              totalListeningSessions: 18,
              weeklyActivity: const {},
            ),
            bottomPadding,
            goalMinutes: goalMinutes,
          ),
        ),
        error: (err, stack) => Center(child: Text('Error loading stats: $err')),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    ListeningStatsSummary stats,
    double bottomPadding, {
    required int goalMinutes,
  }) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSummaryCards(context, stats),
          const SizedBox(height: 24),
          _buildDailyGoalCard(context, stats, goalMinutes),
          const SizedBox(height: 24),
          _buildWeeklyActivityCard(context, stats),
          const SizedBox(height: 24),
          _buildContributionCalendar(context, stats),
          const SizedBox(height: 24),
          _buildTopAuthorsSection(context, stats),
          const SizedBox(height: 24),
          _buildSpeedPreferenceCard(context, stats),
        ],
      ),
    );
  }

  Widget _buildDailyGoalCard(
    BuildContext context,
    ListeningStatsSummary stats,
    int goalMinutes,
  ) {
    final theme = FluentTheme.of(context);
    final semantic = context.semanticColors;
    final todayMinutes = stats.todaySecondsListened / 60.0;
    final percent = goalMinutes > 0
        ? (todayMinutes / goalMinutes).clamp(0.0, 1.0)
        : 0.0;
    final goalMet = todayMinutes >= goalMinutes;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Daily Listening Goal', style: theme.typography.subtitle),
                Text(
                  '${todayMinutes.floor()} / $goalMinutes min',
                  style: theme.typography.bodyStrong?.copyWith(
                    color: goalMet ? semantic.success : theme.accentColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ProgressBar(
                value: percent * 100,
                activeColor: goalMet ? semantic.success : theme.accentColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCards(BuildContext context, ListeningStatsSummary stats) {
    final theme = FluentTheme.of(context);
    final semantic = context.semanticColors;
    final cards = [
      _buildStatCard(
        context,
        icon: FluentIcons.clock,
        title: 'Total Hours',
        value: stats.totalHoursListened.toStringAsFixed(1),
        subtitle: 'of audiobooks listened',
        color: theme.accentColor,
      ),
      _buildStatCard(
        context,
        icon: FluentIcons.completed,
        title: 'Books Completed',
        value: stats.totalBooksCompleted.toString(),
        subtitle: 'out of ${stats.totalBooksStarted} started',
        color: semantic.success,
      ),
      _buildStatCard(
        context,
        icon: FluentIcons.calendar_day,
        title: 'Current Streak',
        value: '${stats.currentStreak} days',
        subtitle: 'Longest: ${stats.longestStreak} days',
        color: semantic.warning,
      ),
      _buildStatCard(
        context,
        icon: FluentIcons.play_resume,
        title: 'Sessions',
        value: stats.totalListeningSessions.toString(),
        subtitle: 'total listening sessions',
        color: semantic.sessions,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 16),
                Expanded(child: cards[i]),
              ],
            ],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 16),
                Expanded(child: cards[1]),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: cards[2]),
                const SizedBox(width: 16),
                Expanded(child: cards[3]),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildStatCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String value,
    required String subtitle,
    required Color color,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FluentTheme.of(context).typography.caption,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: FluentTheme.of(context).typography.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FluentTheme.of(context).typography.caption?.copyWith(
                color: FluentTheme.of(context).resources.textFillColorSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeeklyActivityCard(
    BuildContext context,
    ListeningStatsSummary stats,
  ) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final theme = FluentTheme.of(context);
    final maxSeconds = weekdays.fold<int>(0, (maxVal, day) {
      final s = stats.weeklyActivity[day] ?? 0;
      return s > maxVal ? s : maxVal;
    });

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Weekly Listening Pattern',
                  style: theme.typography.subtitle,
                ),
                Text(
                  'By Day of Week',
                  style: theme.typography.caption?.copyWith(
                    color: theme.resources.textFillColorSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 110,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: weekdays.map((day) {
                  final seconds = stats.weeklyActivity[day] ?? 0;
                  final ratio = maxSeconds > 0 ? seconds / maxSeconds : 0.0;
                  final barHeight = seconds > 0
                      ? (ratio * 72).clamp(6.0, 72.0)
                      : 4.0;
                  final tooltipLabel = seconds == 0
                      ? '$day: No listening'
                      : seconds < 3600
                      ? '$day: ${(seconds / 60).floor()} min'
                      : '$day: ${(seconds / 3600).toStringAsFixed(1)} hrs';

                  return Expanded(
                    child: Tooltip(
                      message: tooltipLabel,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            height: barHeight,
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: seconds > 0
                                  ? theme.accentColor
                                  : theme.resources.controlFillColorSecondary,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            day,
                            style: theme.typography.caption?.copyWith(
                              color: theme.resources.textFillColorSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContributionCalendar(
    BuildContext context,
    ListeningStatsSummary stats,
  ) {
    final semantic = context.semanticColors;
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Listening Activity',
                  style: FluentTheme.of(context).typography.subtitle,
                ),
                Text(
                  'Last 30 Days',
                  style: FluentTheme.of(context).typography.caption?.copyWith(
                    color: FluentTheme.of(
                      context,
                    ).resources.textFillColorSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _ContributionCalendar(dailyStats: stats.last30Days),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  'Less',
                  style: FluentTheme.of(context).typography.caption?.copyWith(
                    color: FluentTheme.of(
                      context,
                    ).resources.textFillColorSecondary,
                  ),
                ),
                const SizedBox(width: 8),
                for (var level = 0; level < 5; level++) ...[
                  if (level > 0) const SizedBox(width: 4),
                  _buildLegendBox(semantic.heatmapLevel(level, isDark)),
                ],
                const SizedBox(width: 8),
                Text(
                  'More',
                  style: FluentTheme.of(context).typography.caption?.copyWith(
                    color: FluentTheme.of(
                      context,
                    ).resources.textFillColorSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegendBox(Color color) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  Widget _buildTopAuthorsSection(
    BuildContext context,
    ListeningStatsSummary stats,
  ) {
    if (stats.topAuthors.isEmpty) {
      return const SizedBox.shrink();
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Top Authors',
              style: FluentTheme.of(context).typography.subtitle,
            ),
            const SizedBox(height: 16),
            ...stats.topAuthors.asMap().entries.map((entry) {
              final index = entry.key;
              final author = entry.value;
              return _buildAuthorRow(context, index + 1, author);
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildAuthorRow(BuildContext context, int rank, AuthorStats author) {
    final progressColor = _getRankColor(context, rank);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: progressColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: Text(
                '$rank',
                style: TextStyle(
                  color: progressColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  author.authorName,
                  style: FluentTheme.of(
                    context,
                  ).typography.body?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${author.totalHours.toStringAsFixed(1)} hours • ${author.booksCompleted} completed',
                  style: FluentTheme.of(context).typography.caption?.copyWith(
                    color: FluentTheme.of(
                      context,
                    ).resources.textFillColorSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _getRankColor(BuildContext context, int rank) {
    final semantic = context.semanticColors;
    final theme = FluentTheme.of(context);
    switch (rank) {
      case 1:
        return semantic.highlight;
      case 2:
        return theme.resources.textFillColorSecondary;
      case 3:
        return semantic.warning;
      default:
        return theme.accentColor;
    }
  }

  Widget _buildSpeedPreferenceCard(
    BuildContext context,
    ListeningStatsSummary stats,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              FluentIcons.speed_high,
              size: 32,
              color: FluentTheme.of(context).accentColor,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Average Listening Speed',
                    style: FluentTheme.of(
                      context,
                    ).typography.body?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Your preferred playback speed',
                    style: FluentTheme.of(context).typography.caption?.copyWith(
                      color: FluentTheme.of(
                        context,
                      ).resources.textFillColorSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: FluentTheme.of(
                  context,
                ).accentColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '${stats.averageListeningSpeed.toStringAsFixed(2)}x',
                style: TextStyle(
                  color: FluentTheme.of(context).accentColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContributionCalendar extends StatelessWidget {
  const _ContributionCalendar({required this.dailyStats});
  final List<DailyListeningStats> dailyStats;

  @override
  Widget build(BuildContext context) {
    // Group by weeks
    final weeks = <List<DailyListeningStats>>[];
    var currentWeek = <DailyListeningStats>[];

    for (final day in dailyStats) {
      currentWeek.add(day);
      if (currentWeek.length == 7) {
        weeks.add(currentWeek);
        currentWeek = [];
      }
    }

    if (currentWeek.isNotEmpty) {
      weeks.add(currentWeek);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Week start labels aligned to each week column
        Row(
          children: weeks.map((week) {
            final label = week.isNotEmpty
                ? DateFormat('M/d').format(DateTime.parse(week.first.date))
                : '';
            return Expanded(
              child: Text(
                label,
                style: FluentTheme.of(context).typography.caption?.copyWith(
                  color: FluentTheme.of(
                    context,
                  ).resources.textFillColorSecondary,
                  fontSize: 10,
                ),
                textAlign: TextAlign.center,
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 4),
        // Calendar grid
        Row(
          children: weeks.map((week) {
            return Expanded(
              child: Column(
                children: week.map((day) {
                  return _buildDayCell(context, day);
                }).toList(),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildDayCell(BuildContext context, DailyListeningStats day) {
    final seconds = day.totalSecondsListened;
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;
    final color = _getActivityColor(context, seconds, isDark);
    final date = DateTime.parse(day.date);
    final tooltip =
        '${DateFormat('MMM d').format(date)}: ${_formatDuration(seconds)}';

    return Tooltip(
      message: tooltip,
      child: Container(
        margin: const EdgeInsets.all(2),
        height: 20,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
  }

  /// Maps listening seconds onto a step in the [SemanticColors] heatmap ramp:
  /// 0 = no activity, then 1-4 as time increases. The ramp lives in the theme
  /// extension so the legend and the cells can never drift apart.
  int _activityLevel(int seconds) {
    if (seconds == 0) return 0;
    if (seconds < 1800) return 1; // < 30 min
    if (seconds < 3600) return 2; // < 1 hour
    if (seconds < 7200) return 3; // < 2 hours
    return 4;
  }

  Color _getActivityColor(BuildContext context, int seconds, bool isDark) {
    return context.semanticColors.heatmapLevel(_activityLevel(seconds), isDark);
  }

  String _formatDuration(int seconds) {
    if (seconds == 0) return 'No listening';
    if (seconds < 60) return '$seconds sec';
    if (seconds < 3600) return '${(seconds / 60).floor()} min';
    final hours = (seconds / 3600).floor();
    final mins = ((seconds % 3600) / 60).floor();
    return '${hours}h ${mins}m';
  }
}
