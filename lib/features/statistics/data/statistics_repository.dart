import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/study_date.dart';
import '../../../data/remote/supabase_client_provider.dart';
import '../../progress/data/learning_repository.dart';
import '../../tasks/data/inbox_repository.dart';
import '../../tasks/presentation/inbox_provider.dart';
import '../domain/weekly_statistics.dart';

final statisticsRepositoryProvider = Provider(
  (ref) => StatisticsRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(inboxRepositoryProvider),
  ),
);
final weeklyStatisticsProvider = FutureProvider.autoDispose
    .family<WeeklyStatistics, DateTime>((ref, week) {
      ref.watch(learningTodayProvider);
      return ref.watch(statisticsRepositoryProvider).summary(week);
    }, retry: (_, _) => null);
final weeklyReviewProvider = FutureProvider.autoDispose
    .family<WeeklyReview?, DateTime>(
      (ref, week) => ref.watch(statisticsRepositoryProvider).review(week),
      retry: (_, _) => null,
    );

class StatisticsRepository {
  StatisticsRepository(this.client, this.identity, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final SupabaseClient client;
  final InboxRepository identity;
  final DateTime Function() clock;

  Future<List<Map<String, dynamic>>> _pages(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> Function() query,
    String order,
  ) async {
    final result = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 100) {
      final rows = await query()
          .order(order)
          .order('id')
          .range(offset, offset + 99)
          .timeout(const Duration(seconds: 15));
      result.addAll(rows);
      if (rows.length < 100) return result;
    }
  }

  Future<WeeklyStatistics> summary(DateTime week) async {
    final user = await identity.ensureUserId();
    final now = clock().toUtc();
    final start = studyWeek(week);
    final startUtc = studyMidnightUtc(start);
    final endUtc = studyMidnightUtc(studyNextDay(start, 7));
    if (startUtc.isAfter(now)) {
      return WeeklyStatistics.aggregate(
        week: start,
        now: now,
        sessions: [],
        taskCompletions: [],
      );
    }
    final cutoff = endUtc.isBefore(now) ? endUtc : now;
    final rows = await Future.wait([
      _pages(
        () => client
            .from('focus_sessions')
            .select(
              'id,started_at,ended_at,actual_duration_seconds,tasks(projects(id,name))',
            )
            .eq('user_id', user)
            .inFilter('status', ['COMPLETED', 'EARLY_STOPPED'])
            .gt('actual_duration_seconds', 0)
            .gte('ended_at', startUtc.toIso8601String())
            .lt('ended_at', endUtc.toIso8601String())
            .lte('ended_at', cutoff.toIso8601String()),
        'ended_at',
      ),
      _pages(
        () => client
            .from('tasks')
            .select('id,completed_at')
            .eq('user_id', user)
            .eq('status', 'COMPLETED')
            .gte('completed_at', startUtc.toIso8601String())
            .lt('completed_at', endUtc.toIso8601String())
            .lte('completed_at', cutoff.toIso8601String()),
        'completed_at',
      ),
    ]);
    return WeeklyStatistics.aggregate(
      week: start,
      now: now,
      sessions: rows[0].map(FocusRecord.fromJson).toList(),
      taskCompletions: rows[1]
          .map((row) => DateTime.parse(row['completed_at'] as String))
          .toList(),
    );
  }

  Future<WeeklyReview?> review(DateTime week) async {
    final user = await identity.ensureUserId();
    final row = await client
        .from('weekly_reviews')
        .select()
        .eq('user_id', user)
        .eq('week_start', studyDateKey(studyWeek(week)))
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    return row == null ? null : WeeklyReview.fromJson(row);
  }

  Future<WeeklyReview> saveReview(Map<String, dynamic> request) async {
    await identity.ensureUserId();
    final row = await client
        .rpc('save_weekly_review', params: request)
        .timeout(const Duration(seconds: 15));
    return WeeklyReview.fromJson(Map<String, dynamic>.from(row as Map));
  }
}
