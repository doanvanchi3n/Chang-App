import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/study_date.dart';
import '../../../data/remote/supabase_client_provider.dart';
import '../../goals/domain/study_goal.dart';
import '../../habits/domain/study_habit.dart';
import '../../tasks/data/inbox_repository.dart';
import '../../tasks/presentation/inbox_provider.dart';

final learningRepositoryProvider = Provider(
  (ref) => LearningRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(inboxRepositoryProvider),
  ),
);
final learningTodayProvider = Provider.autoDispose<DateTime>((ref) {
  final now = DateTime.now();
  final today = studyToday(now);
  final timer = Timer(
    studyMidnightUtc(studyNextDay(today)).difference(now.toUtc()) +
        const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  ref.onDispose(timer.cancel);
  return today;
});
final goalListProvider = FutureProvider.autoDispose<List<StudyGoal>>(
  (ref) => ref.watch(learningRepositoryProvider).goals(),
  retry: (_, _) => null,
);
final goalDetailProvider = FutureProvider.autoDispose
    .family<GoalDetail?, String>(
      (ref, id) => ref.watch(learningRepositoryProvider).goal(id),
      retry: (_, _) => null,
    );
final habitListProvider = FutureProvider.autoDispose<List<StudyHabit>>((ref) {
  ref.watch(learningTodayProvider);
  return ref.watch(learningRepositoryProvider).habits();
}, retry: (_, _) => null);

class LearningRepository {
  LearningRepository(this.client, this.inbox);
  final SupabaseClient client;
  final InboxRepository inbox;
  Future<List<Map<String, dynamic>>> _pages(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> Function() query, {
    required String order,
  }) async {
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

  Future<List<StudyGoal>> goals() async {
    final user = await inbox.ensureUserId();
    final rows = await _pages(
      () => client
          .from('study_goal_totals')
          .select()
          .eq('user_id', user)
          .neq('status', 'ARCHIVED'),
      order: 'created_at',
    );
    return rows.map(StudyGoal.fromJson).toList();
  }

  Future<GoalDetail?> goal(String id) async {
    final user = await inbox.ensureUserId();
    final row = await client
        .from('study_goal_totals')
        .select()
        .eq('user_id', user)
        .eq('id', id)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    if (row == null) return null;
    final goal = StudyGoal.fromJson(row);
    if (!goal.automatic) {
      final logs = await _pages(
        () => client.from('goal_progress_logs').select().eq('goal_id', id),
        order: 'logged_at',
      );
      return GoalDetail(
        goal,
        logs.map(GoalProgressLog.fromJson).toList().reversed.toList(),
      );
    }
    final sessions = await _pages(() {
      var query = client
          .from('focus_sessions')
          .select('id,ended_at,actual_duration_seconds')
          .eq('user_id', user)
          .inFilter('status', ['COMPLETED', 'EARLY_STOPPED'])
          .gte('actual_duration_seconds', goal.minimumMinutes * 60)
          .gte('ended_at', studyMidnightUtc(goal.startDate).toIso8601String());
      if (goal.deadline != null) {
        query = query.lt(
          'ended_at',
          studyMidnightUtc(studyNextDay(goal.deadline!)).toIso8601String(),
        );
      }
      return query;
    }, order: 'ended_at');
    final logs = [
      for (var i = 0; i < sessions.length; i++)
        GoalProgressLog(
          id: sessions[i]['id'] as String,
          delta: 1,
          valueAfter: (i + 1).toDouble(),
          date: studyToday(DateTime.parse(sessions[i]['ended_at'] as String)),
          loggedAt: DateTime.parse(sessions[i]['ended_at'] as String),
          automatic: true,
          note:
              '${(sessions[i]['actual_duration_seconds'] as int) ~/ 60} phút tập trung',
        ),
    ];
    return GoalDetail(goal, logs.reversed.toList());
  }

  Future<List<StudyHabit>> habits() async {
    final user = await inbox.ensureUserId();
    await client
        .rpc('prepare_habit_reminders')
        .timeout(const Duration(seconds: 15));
    final rows = await _pages(
      () => client
          .from('habits')
          .select()
          .eq('user_id', user)
          .eq('status', 'ACTIVE'),
      order: 'created_at',
    );
    final logs = await _pages(
      () => client
          .from('habit_logs')
          .select()
          .eq('user_id', user)
          .eq('status', 'COMPLETED'),
      order: 'log_date',
    );
    // The version table uses a composite key rather than an id column.
    final versions = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 100) {
      final page = await client
          .from('habit_schedule_versions')
          .select()
          .eq('user_id', user)
          .order('effective_from')
          .order('habit_id')
          .range(offset, offset + 99)
          .timeout(const Duration(seconds: 15));
      versions.addAll(page);
      if (page.length < 100) break;
    }
    return rows
        .map(
          (row) => StudyHabit.fromJson(
            row,
            logs: logs
                .where((l) => l['habit_id'] == row['id'])
                .map(HabitLog.fromJson)
                .toList(),
            schedules: versions
                .where((v) => v['habit_id'] == row['id'])
                .map(HabitSchedule.fromJson)
                .toList(),
          ),
        )
        .toList();
  }

  Future<void> change(Map<String, dynamic> request) async {
    await inbox.ensureUserId();
    await client
        .rpc('apply_learning_change', params: request)
        .timeout(const Duration(seconds: 15));
  }
}
