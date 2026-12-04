import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;

import '../../../core/utils/study_date.dart';
import '../../../core/config/ai_api_config.dart';
import '../../../data/remote/supabase_client_provider.dart';
import '../../calendar/domain/schedule_event.dart';
import '../../tasks/data/inbox_repository.dart';
import '../../tasks/presentation/inbox_provider.dart';
import '../domain/assistant.dart';

final assistantRepositoryProvider = Provider(
  (ref) => AssistantRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(inboxRepositoryProvider),
  ),
);
final assistantConversationsProvider =
    FutureProvider.autoDispose<List<AssistantConversation>>(
      (ref) => ref.watch(assistantRepositoryProvider).conversations(),
      retry: (_, _) => null,
    );
final assistantThreadProvider = FutureProvider.autoDispose
    .family<AssistantThread, String>(
      (ref, id) => ref.watch(assistantRepositoryProvider).thread(id),
      retry: (_, _) => null,
    );
final assistantTaskChoicesProvider =
    FutureProvider.autoDispose<List<AssistantTaskChoice>>(
      (ref) => ref.watch(assistantRepositoryProvider).taskChoices(),
      retry: (_, _) => null,
    );

class AssistantRepository {
  AssistantRepository(
    this.client,
    this.inbox, {
    this.localApiBaseUrl = AiApiConfig.baseUrl,
    this.localHttpClient,
  });
  final String localApiBaseUrl;
  final http.Client? localHttpClient;
  final SupabaseClient client;
  final InboxRepository inbox;

  Future<List<Map<String, dynamic>>> _pages(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> Function() query, {
    required String order,
    bool ascending = true,
  }) async {
    final result = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 100) {
      final rows = await query()
          .order(order, ascending: ascending)
          .order('id')
          .range(offset, offset + 99)
          .timeout(const Duration(seconds: 15));
      result.addAll(rows);
      if (rows.length < 100) return result;
    }
  }

  Future<List<AssistantConversation>> conversations() async {
    final user = await inbox.ensureUserId();
    final rows = await _pages(
      () => client
          .from('assistant_conversations')
          .select('id,title,updated_at')
          .eq('user_id', user),
      order: 'updated_at',
      ascending: false,
    );
    return rows.map(AssistantConversation.fromJson).toList();
  }

  Future<AssistantThread> thread(String id) async {
    final user = await inbox.ensureUserId();
    final conversation = await client
        .from('assistant_conversations')
        .select('id,title,updated_at')
        .eq('user_id', user)
        .eq('id', id)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    if (conversation == null) {
      throw const AssistantException(
        'NOT_FOUND',
        'Cuộc trò chuyện không còn tồn tại.',
      );
    }
    final rows = await _pages(
      () => client
          .from('assistant_messages')
          .select('id,conversation_id,role,content,planning_intent,created_at')
          .eq('user_id', user)
          .eq('conversation_id', id),
      order: 'created_at',
    );
    return AssistantThread(
      AssistantConversation.fromJson(conversation),
      rows.map(AssistantMessage.fromJson).toList(),
    );
  }

  Future<AssistantConversation> createConversation({
    required String id,
    String title = 'Cuộc trò chuyện mới',
  }) async {
    await inbox.ensureUserId();
    final result = await client
        .rpc(
          'create_assistant_conversation',
          params: {'p_id': id, 'p_title': title},
        )
        .timeout(const Duration(seconds: 15));
    return AssistantConversation.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  Future<void> deleteConversation(String id) async {
    final user = await inbox.ensureUserId();
    await client
        .from('assistant_conversations')
        .delete()
        .eq('user_id', user)
        .eq('id', id)
        .timeout(const Duration(seconds: 15));
  }

  Future<List<AssistantTaskChoice>> taskChoices() async {
    final user = await inbox.ensureUserId();
    final rows = await _pages(
      () => client
          .from('tasks')
          .select('id,title,estimated_minutes,projects(name)')
          .eq('user_id', user)
          .eq('is_archived', false)
          .inFilter('status', ['TODO', 'IN_PROGRESS']),
      order: 'created_at',
      ascending: false,
    );
    return rows.map(AssistantTaskChoice.fromJson).toList();
  }

  Future<AssistantMessage> send({
    required String conversationId,
    required String messageId,
    required String text,
    bool useSelectedTasks = false,
    List<String> selectedTaskIds = const [],
    bool useDaySchedule = false,
    DateTime? day,
  }) async {
    final content = text.trim();
    if (content.isEmpty || content.runes.length > 6000) {
      throw const AssistantException(
        'VALIDATION',
        'Tin nhắn cần có từ 1 đến 6.000 ký tự.',
      );
    }
    await inbox.ensureUserId();
    final context = <String, dynamic>{
      'use_selected_tasks': useSelectedTasks,
      'task_ids': useSelectedTasks ? selectedTaskIds : <String>[],
      'use_day_schedule': useDaySchedule,
      'day': useDaySchedule && day != null ? studyDateKey(day) : null,
    };
    await client
        .rpc(
          'append_assistant_user_message',
          params: {
            'p_conversation': conversationId,
            'p_message': messageId,
            'p_content': content,
            'p_context': context,
          },
        )
        .timeout(const Duration(seconds: 15));
    try {
      if (localApiBaseUrl.trim().isNotEmpty) {
        final token = client.auth.currentSession?.accessToken;
        if (token == null) {
          throw const AssistantException(
            'UNAUTHORIZED',
            'Phiên đăng nhập đã hết hạn. Hãy mở lại ứng dụng.',
          );
        }
        final endpoint = AiApiConfig.demoEndpoint(localApiBaseUrl);
        final response = await (localHttpClient?.post ?? http.post)(
          endpoint,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'conversation_id': conversationId,
            'message_id': messageId,
          }),
        ).timeout(const Duration(seconds: 100));
        final data = jsonDecode(response.body);
        if (data is Map && data['error'] is Map) {
          final error = data['error'] as Map;
          throw AssistantException(
            error['code'] as String? ?? 'LOCAL_ERROR',
            error['message'] as String? ??
                'Chưa kết nối được trợ lý trên laptop.',
          );
        }
        if (response.statusCode != 200 ||
            data is! Map ||
            data['message'] is! Map) {
          throw const AssistantException(
            'INVALID_RESPONSE',
            'Trợ lý chưa trả về dữ liệu hợp lệ. Hãy thử lại.',
          );
        }
        return AssistantMessage.fromJson(
          Map<String, dynamic>.from(data['message'] as Map),
        );
      }
      final response = await client.functions
          .invoke(
            'study-assistant',
            body: {'conversation_id': conversationId, 'message_id': messageId},
          )
          .timeout(const Duration(seconds: 55));
      final data = response.data;
      if (data is! Map) {
        throw const AssistantException(
          'INVALID_RESPONSE',
          'Trợ lý chưa trả về nội dung hợp lệ. Hãy thử lại.',
        );
      }
      final error = data['error'];
      if (error is Map) {
        throw AssistantException(
          error['code'] as String? ?? 'PROVIDER_ERROR',
          error['message'] as String? ?? 'Không kết nối được trợ lý.',
        );
      }
      return AssistantMessage.fromJson(
        Map<String, dynamic>.from(data['message'] as Map),
      );
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map && details['error'] is Map) {
        final body = details['error'] as Map;
        throw AssistantException(
          body['code'] as String? ?? 'PROVIDER_ERROR',
          body['message'] as String? ?? 'Không kết nối được trợ lý.',
        );
      }
      if (error.status == 404) {
        throw const AssistantException(
          'NOT_CONFIGURED',
          'Trợ lý AI chưa được cấu hình. Bạn vẫn có thể tự kiểm tra yêu cầu và tạo bản nháp.',
        );
      }
      throw const AssistantException(
        'PROVIDER_ERROR',
        'Không kết nối được trợ lý. Thử lại để tiếp tục tin nhắn này.',
      );
    } on http.ClientException {
      throw const AssistantException(
        'LOCAL_UNAVAILABLE',
        'Không kết nối được laptop. Kiểm tra cùng Wi-Fi và backend đang chạy, rồi thử lại. Tin nhắn vẫn được giữ.',
      );
    } on TimeoutException {
      throw const AssistantException(
        'TIMEOUT',
        'Trợ lý xử lý quá lâu. Tin nhắn được giữ để bạn thử lại cùng yêu cầu.',
      );
    }
  }

  Future<AssistantDraftProposal> generateDraft({
    required String proposalId,
    required String conversationId,
    required AssistantPlanningRequest request,
    required AssistantCancellation cancellation,
  }) async {
    cancellation.throwIfCancelled();
    final error = request.validationError;
    if (error != null) throw AssistantException('VALIDATION', error);
    if (studyDay(request.day).isBefore(studyToday())) {
      throw const AssistantException(
        'VALIDATION',
        'Chọn ngày học từ hôm nay trở đi.',
      );
    }
    final user = await inbox.ensureUserId();
    cancellation.throwIfCancelled();
    final previous = await client
        .from('ai_plan_proposals')
        .select(
          'id,conversation_id,planning_request,draft_items,created_at,status,revision,data_snapshot,applied_at,reverted_at',
        )
        .eq('user_id', user)
        .eq('id', proposalId)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    cancellation.throwIfCancelled();
    if (previous != null) {
      final savedRequest = AssistantPlanningRequest.fromJson(
        Map<String, dynamic>.from(previous['planning_request'] as Map),
      );
      if (previous['conversation_id'] != conversationId ||
          jsonEncode(savedRequest.toJson()) != jsonEncode(request.toJson())) {
        throw const AssistantException(
          'VALIDATION',
          'Yêu cầu bản nháp đã thay đổi. Hãy kiểm tra lại thông tin.',
        );
      }
      return AssistantDraftProposal.fromJson(previous);
    }
    if (request.start.isBefore(DateTime.now().toUtc())) {
      throw const AssistantException(
        'VALIDATION',
        'Chọn giờ bắt đầu chưa diễn ra.',
      );
    }
    final choices = await taskChoices();
    cancellation.throwIfCancelled();
    final owned = {for (final task in choices) task.id: task};
    if (request.tasks.any(
      (task) => !task.isAdHoc && !owned.containsKey(task.taskId),
    )) {
      throw const AssistantException(
        'TASK_UNAVAILABLE',
        'Một công việc đã hoàn thành, được lưu trữ hoặc không còn thuộc danh sách của bạn. Hãy chọn lại.',
      );
    }
    final checkedRequest = request.copyWith(
      tasks: [
        for (final task in request.tasks)
          AssistantPlanningTask(
            taskId: task.taskId,
            title: task.isAdHoc ? task.title : owned[task.taskId]!.title,
            minutes: task.minutes,
            isAdHoc: task.isAdHoc,
          ),
      ],
    );
    final events = <ScheduleEvent>[];
    if (request.useDaySchedule) {
      final rows = await _pages(
        () => client
            .from('schedule_events')
            .select('id,title,start_time,end_time')
            .eq('user_id', user)
            .lt('start_time', request.end.toIso8601String())
            .gt('end_time', request.start.toIso8601String()),
        order: 'start_time',
      );
      events.addAll(rows.map(ScheduleEvent.fromJson));
    }
    cancellation.throwIfCancelled();
    // Yield between bounded stages, so cancellation never relies on fake timers.
    await Future<void>.delayed(Duration.zero);
    cancellation.throwIfCancelled();
    final items = buildAssistantDraft(checkedRequest, events);
    cancellation.throwIfCancelled();
    final result = await client
        .rpc(
          'save_assistant_draft',
          params: {
            'p_id': proposalId,
            'p_conversation': conversationId,
            'p_request': checkedRequest.toJson(),
            'p_items': items.map((item) => item.toJson()).toList(),
          },
        )
        .timeout(const Duration(seconds: 15));
    final saved = Map<String, dynamic>.from(result as Map);
    cancellation.throwIfCancelled();
    if (saved['planning_request'] != null) {
      return AssistantDraftProposal.fromJson(saved);
    }
    return AssistantDraftProposal(
      id: proposalId,
      request: checkedRequest,
      items: items,
      createdAt: DateTime.parse(saved['created_at'] as String),
      conversationId: conversationId,
    );
  }
}
