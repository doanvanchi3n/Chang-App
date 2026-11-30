import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/remote/supabase_client_provider.dart';
import '../../tasks/data/inbox_repository.dart';
import '../../tasks/presentation/inbox_provider.dart';
import '../domain/schedule_event.dart';

final scheduleRepositoryProvider = Provider(
  (ref) => ScheduleRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(inboxRepositoryProvider),
  ),
);
final scheduleEventsProvider = FutureProvider.autoDispose
    .family<List<ScheduleEvent>, DateTime>(
      (ref, day) => ref.watch(scheduleRepositoryProvider).list(day),
      retry: (_, _) => null,
    );

class ScheduleSaveResult {
  ScheduleSaveResult(Map<String, dynamic> json)
    : eventId = json['event_id'] as String?,
      conflicts = (json['conflicts'] as List? ?? [])
          .map(
            (row) =>
                ScheduleEvent.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
  final String? eventId;
  final List<ScheduleEvent> conflicts;
}

class ScheduleRepository {
  ScheduleRepository(this.client, this.inbox);
  final SupabaseClient client;
  final InboxRepository inbox;

  Future<List<ScheduleEvent>> list(DateTime date) async {
    final user = await inbox.ensureUserId();
    final from = scheduleDay(date);
    // Include the following day so cross-midnight drafts are checked in full.
    final until = DateTime(from.year, from.month, from.day + 2);
    final result = <ScheduleEvent>[];
    for (var offset = 0; ; offset += 100) {
      final rows = await client
          .from('schedule_events')
          .select('id,title,start_time,end_time,task_id,subtask_id')
          .eq('user_id', user)
          .lt('start_time', until.toUtc().toIso8601String())
          .gt('end_time', from.toUtc().toIso8601String())
          .order('start_time')
          .order('id')
          .range(offset, offset + 99)
          .timeout(const Duration(seconds: 15));
      result.addAll(rows.map(ScheduleEvent.fromJson));
      if (rows.length < 100) return result;
    }
  }

  Future<ScheduleSaveResult> save(Map<String, dynamic> request) async {
    await inbox.ensureUserId();
    final result = await client
        .rpc('schedule_task_checked', params: request)
        .timeout(const Duration(seconds: 15));
    return ScheduleSaveResult(Map<String, dynamic>.from(result as Map));
  }
}
