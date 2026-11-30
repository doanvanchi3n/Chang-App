import 'dart:convert';

import 'package:chang_app/features/assistant/data/assistant_repository.dart';
import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Identity extends InboxRepository {
  _Identity(super.client);
  @override
  Future<String> ensureUserId() async => 'owner';
}

void main() {
  final request = AssistantPlanningRequest(
    day: DateTime(2030, 10, 8),
    startMinute: 1200,
    endMinute: 1260,
    tasks: const [
      AssistantPlanningTask(taskId: 'task', title: 'Ôn TOEIC', minutes: 25),
    ],
  );
  SupabaseClient clientFor(
    Future<http.Response> Function(http.Request) handle,
  ) => SupabaseClient(
    'https://example.supabase.co',
    'key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient(handle),
  );
  http.Response result(Object? data, http.Request req) => http.Response(
    jsonEncode(data),
    200,
    request: req,
    headers: {'content-type': 'application/json'},
  );

  test('A cancelled generation stops before reading or writing data', () async {
    final client = clientFor((_) async => fail('No request expected'));
    addTearDown(client.dispose);
    await expectLater(
      AssistantRepository(client, _Identity(client)).generateDraft(
        proposalId: 'proposal',
        conversationId: 'conversation',
        request: request,
        cancellation: AssistantCancellation()..cancel(),
      ),
      throwsA(isA<AssistantException>()),
    );
  });
  test('Retry returns an already persisted draft without rereading tasks or changing calendar', () async {
    final client = clientFor((req) async {
      expect(req.method, 'GET');
      expect(req.url.path, '/rest/v1/ai_plan_proposals');
      expect(req.url.queryParameters['user_id'], 'eq.owner');
      expect(req.url.queryParameters['id'], 'eq.proposal');
      return result({
        'id': 'proposal',
        'conversation_id': 'conversation',
        'planning_request': request.toJson(),
        'draft_items': buildAssistantDraft(
          request,
          [],
        ).map((item) => item.toJson()).toList(),
        'created_at': '2030-10-08T10:00:00Z',
      }, req);
    });
    addTearDown(client.dispose);
    final draft = await AssistantRepository(client, _Identity(client))
        .generateDraft(
          proposalId: 'proposal',
          conversationId: 'conversation',
          request: request,
          cancellation: AssistantCancellation(),
        );
    expect(draft.items.single.title, 'Ôn TOEIC');
  });
  test(
    'Chat persists stable message intent and reports absent API honestly',
    () async {
      var appended = 0;
      final client = clientFor((req) async {
        if (req.url.path.endsWith('append_assistant_user_message')) {
          final payload = jsonDecode(req.body) as Map;
          expect(payload['p_message'], 'message');
          expect(payload['p_conversation'], 'conversation');
          expect(payload.containsKey('user_id'), false);
          expect(payload['p_context']['use_day_schedule'], false);
          expect(payload['p_context']['task_ids'], isEmpty);
          appended++;
          return result({}, req);
        }
        expect(req.url.path, '/functions/v1/study-assistant');
        return http.Response(
          jsonEncode({
            'error': {'code': 'NOT_CONFIGURED', 'message': 'Chưa cấu hình AI.'},
          }),
          503,
          request: req,
          headers: {'content-type': 'application/json'},
        );
      });
      addTearDown(client.dispose);
      final repository = AssistantRepository(client, _Identity(client));
      for (var i = 0; i < 2; i++) {
        await expectLater(
          repository.send(
            conversationId: 'conversation',
            messageId: 'message',
            text: 'Giúp mình học.',
          ),
          throwsA(
            isA<AssistantException>().having(
              (error) => error.code,
              'code',
              'NOT_CONFIGURED',
            ),
          ),
        );
      }
      expect(appended, 2);
    },
  );
}
