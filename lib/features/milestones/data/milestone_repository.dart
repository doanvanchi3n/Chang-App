import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/remote/supabase_client_provider.dart';
import '../../tasks/data/inbox_repository.dart';
import '../../tasks/presentation/inbox_provider.dart';

final milestoneRepositoryProvider = Provider(
  (ref) => MilestoneRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(inboxRepositoryProvider),
  ),
);
final goalMilestoneProvider = FutureProvider.autoDispose
    .family<GoalMilestone?, String>(
      (ref, id) => ref.watch(milestoneRepositoryProvider).find(id),
      retry: (_, _) => null,
    );

class GoalMilestone {
  GoalMilestone.fromJson(Map<String, dynamic> row)
    : goalId = row['goal_id'] as String,
      title = row['title'] as String,
      target = (row['target_value'] as num).toDouble(),
      achieved = (row['achieved_value'] as num).toDouble(),
      unit = row['unit'] as String,
      automatic = row['automatic'] == true,
      minimumMinutes = row['minimum_minutes'] as int,
      focusSeconds = row['focus_seconds'] as int,
      start = DateTime.parse(row['start_date'] as String),
      end = DateTime.tryParse(row['end_date'] as String? ?? ''),
      achievedAt = DateTime.parse(row['achieved_at'] as String);
  final String goalId, title, unit;
  final double target, achieved;
  final bool automatic;
  final int minimumMinutes, focusSeconds;
  final DateTime start, achievedAt;
  final DateTime? end;
  bool get weekly =>
      automatic && end != null && end!.difference(start).inDays < 7;
}

class MilestoneRepository {
  MilestoneRepository(this.client, this.inbox);
  final SupabaseClient client;
  final InboxRepository inbox;

  Future<List<GoalMilestone>> claim({String? goalId}) async {
    await inbox.ensureUserId();
    final result = await client
        .rpc('claim_goal_milestones', params: {'p_goal': goalId})
        .timeout(const Duration(seconds: 15));
    return (result as List)
        .map(
          (row) =>
              GoalMilestone.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  Future<GoalMilestone?> find(String goalId) async {
    final user = await inbox.ensureUserId();
    final row = await client
        .from('goal_milestones')
        .select()
        .eq('user_id', user)
        .eq('goal_id', goalId)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    return row == null ? null : GoalMilestone.fromJson(row);
  }
}
