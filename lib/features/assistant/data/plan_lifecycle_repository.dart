import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../calendar/domain/schedule_event.dart';
import '../domain/assistant.dart';
import '../domain/plan_lifecycle.dart';
import 'assistant_repository.dart';

final planLifecycleRepositoryProvider = Provider(
  (ref) => PlanLifecycleRepository(ref.watch(assistantRepositoryProvider)),
);
final assistantDraftProvider = FutureProvider.autoDispose
    .family<AssistantDraftProposal, String>(
      (ref, id) => ref.watch(planLifecycleRepositoryProvider).proposal(id),
      retry: (_, _) => null,
    );
final assistantDataPreferencesProvider =
    FutureProvider.autoDispose<AssistantDataPreferences>(
      (ref) => ref.watch(planLifecycleRepositoryProvider).preferences(),
      retry: (_, _) => null,
    );
final assistantDraftCalendarProvider = FutureProvider.autoDispose
    .family<List<ScheduleEvent>, AssistantPlanningRequest>(
      (ref, request) =>
          ref.watch(planLifecycleRepositoryProvider).calendar(request),
      retry: (_, _) => null,
    );
final assistantActivitiesProvider = FutureProvider.autoDispose
    .family<List<AssistantActivity>, int>(
      (ref, page) =>
          ref.watch(planLifecycleRepositoryProvider).activities(page: page),
      retry: (_, _) => null,
    );

class PlanLifecycleRepository {
  PlanLifecycleRepository(this.assistant);
  final AssistantRepository assistant;
  static const proposalColumns =
      'id,conversation_id,planning_request,draft_items,created_at,status,revision,data_snapshot,applied_at,reverted_at';

  Future<AssistantDraftProposal> proposal(String id) async {
    final user = await assistant.inbox.ensureUserId();
    final row = await assistant.client
        .from('ai_plan_proposals')
        .select(proposalColumns)
        .eq('user_id', user)
        .eq('id', id)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    if (row == null || row['planning_request'] == null) {
      throw const AssistantException(
        'NOT_FOUND',
        'Bản nháp không còn tồn tại hoặc không thuộc tài khoản của bạn.',
      );
    }
    return AssistantDraftProposal.fromJson(row);
  }

  Future<List<ScheduleEvent>> calendar(AssistantPlanningRequest request) async {
    if (!request.useDaySchedule) return [];
    final user = await assistant.inbox.ensureUserId();
    final result = <ScheduleEvent>[];
    for (var offset = 0; ; offset += 100) {
      final rows = await assistant.client
          .from('schedule_events')
          .select('id,title,start_time,end_time')
          .eq('user_id', user)
          .lt('start_time', request.end.toIso8601String())
          .gt('end_time', request.start.toIso8601String())
          .order('start_time')
          .order('id')
          .range(offset, offset + 99)
          .timeout(const Duration(seconds: 15));
      result.addAll(rows.map(ScheduleEvent.fromJson));
      if (rows.length < 100) return result;
    }
  }

  Future<AssistantDraftProposal> _write(
    String rpc,
    Map<String, dynamic> params,
  ) async {
    await assistant.inbox.ensureUserId();
    final data = await assistant.client
        .rpc(rpc, params: params)
        .timeout(const Duration(seconds: 20));
    return AssistantDraftProposal.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<AssistantDraftProposal> edit(
    AssistantDraftProposal proposal,
    List<AssistantDraftItem> items,
    String editId,
  ) {
    final error = validateAssistantDraft(proposal.request, items);
    if (error != null) throw AssistantException('VALIDATION', error);
    return _write('edit_assistant_draft', {
      'p_id': proposal.id,
      'p_expected': proposal.revision,
      'p_edit': editId,
      'p_items': items.map((item) => item.toJson()).toList(),
    });
  }

  Future<AssistantDraftProposal> apply(AssistantDraftProposal proposal) =>
      _write('apply_assistant_plan', {
        'p_id': proposal.id,
        'p_expected': proposal.revision,
      });
  Future<AssistantDraftProposal> revert(String id) =>
      _write('revert_assistant_plan', {'p_id': id});
  Future<AssistantDraftProposal> discard(AssistantDraftProposal proposal) =>
      _write('discard_assistant_draft', {
        'p_id': proposal.id,
        'p_expected': proposal.revision,
      });

  Future<AssistantDataPreferences> preferences() async {
    final user = await assistant.inbox.ensureUserId();
    final row = await assistant.client
        .from('assistant_data_preferences')
        .select('selected_tasks,day_schedule,weekly_review,revision')
        .eq('user_id', user)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    return row == null
        ? const AssistantDataPreferences()
        : AssistantDataPreferences.fromJson(row);
  }

  Future<AssistantDataPreferences> savePreferences(
    AssistantDataPreferences preferences,
  ) async {
    await assistant.inbox.ensureUserId();
    final row = await assistant.client
        .rpc(
          'save_assistant_data_preferences',
          params: {
            'p_selected': preferences.selectedTasks,
            'p_schedule': preferences.daySchedule,
            'p_review': preferences.weeklyReview,
            'p_expected': preferences.revision,
          },
        )
        .timeout(const Duration(seconds: 15));
    return AssistantDataPreferences.fromJson(
      Map<String, dynamic>.from(row as Map),
    );
  }

  Future<List<AssistantActivity>> activities({int page = 0}) async {
    final user = await assistant.inbox.ensureUserId();
    final rows = await assistant.client
        .from('assistant_activities')
        .select('id,proposal_id,kind,snapshot,created_at')
        .eq('user_id', user)
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .range(page * 30, page * 30 + 29)
        .timeout(const Duration(seconds: 15));
    return rows.map(AssistantActivity.fromJson).toList();
  }
}
