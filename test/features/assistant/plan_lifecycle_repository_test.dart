import 'dart:convert';

import 'package:chang_app/features/assistant/data/assistant_repository.dart';
import 'package:chang_app/features/assistant/data/plan_lifecycle_repository.dart';
import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/assistant/domain/plan_lifecycle.dart';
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
    startMinute: 1210,
    endMinute: 1270,
    tasks: const [
      AssistantPlanningTask(taskId: 'task', title: 'Ôn TOEIC', minutes: 25),
    ],
  );
  final row = {
    'id': 'plan',
    'planning_request': request.toJson(),
    'draft_items': buildAssistantDraft(
      request,
      [],
    ).map((i) => i.toJson()).toList(),
    'created_at': '2030-10-08T10:00:00Z',
    'revision': 3,
    'status': 'DRAFT',
  };
  SupabaseClient clientFor(
    Future<http.Response> Function(http.Request) handle,
  ) => SupabaseClient(
    'https://example.supabase.co',
    'key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient(handle),
  );
  http.Response answer(Object? body, http.Request request) => http.Response(
    jsonEncode(body),
    200,
    request: request,
    headers: {'content-type': 'application/json'},
  );

  test(
    'Proposal lookup is owner-scoped and keeps server revision and status',
    () async {
      final client = clientFor((req) async {
        expect(req.method, 'GET');
        expect(req.url.path, '/rest/v1/ai_plan_proposals');
        expect(req.url.queryParameters['user_id'], 'eq.owner');
        expect(req.url.queryParameters['id'], 'eq.plan');
        return answer({...row, 'status': 'REVERTED'}, req);
      });
      addTearDown(client.dispose);
      final plan = await PlanLifecycleRepository(
        AssistantRepository(client, _Identity(client)),
      ).proposal('plan');
      expect(plan.revision, 3);
      expect(plan.status, 'REVERTED');
    },
  );
  test('Apply and undo use checked RPCs; retry uses same proposal and expected revision', () async {
    final calls = <String>[];
    final client = clientFor((req) async {
      calls.add(req.url.path);
      expect(req.method, 'POST');
      final body = jsonDecode(req.body) as Map;
      expect(body['p_id'], 'plan');
      expect(body.containsKey('user_id'), false);
      if (req.url.path.endsWith('apply_assistant_plan')) {
        expect(body['p_expected'], 3);
        return answer({...row, 'status': 'APPLIED'}, req);
      }
      expect(req.url.path, '/rest/v1/rpc/revert_assistant_plan');
      return answer({...row, 'status': 'REVERTED'}, req);
    });
    addTearDown(client.dispose);
    final repository = PlanLifecycleRepository(
      AssistantRepository(client, _Identity(client)),
    );
    final plan = AssistantDraftProposal.fromJson(row);
    await repository.apply(plan);
    await repository.apply(plan);
    expect((await repository.revert('plan')).status, 'REVERTED');
    expect(calls, [
      '/rest/v1/rpc/apply_assistant_plan',
      '/rest/v1/rpc/apply_assistant_plan',
      '/rest/v1/rpc/revert_assistant_plan',
    ]);
  });
  test('Preferences default privately and activity list is bounded with an owner filter', () async {
    final client = clientFor((req) async {
      expect(req.url.queryParameters['user_id'], 'eq.owner');
      if (req.url.path.endsWith('assistant_data_preferences')) {
        return answer(null, req);
      }
      expect(req.url.path, '/rest/v1/assistant_activities');
      expect(req.url.queryParameters['limit'], '30');
      expect(req.url.queryParameters['offset'], '30');
      return answer([], req);
    });
    addTearDown(client.dispose);
    final repository = PlanLifecycleRepository(
      AssistantRepository(client, _Identity(client)),
    );
    final defaults = await repository.preferences();
    expect(defaults.toJson(), const AssistantDataPreferences().toJson());
    expect(await repository.activities(page: 1), isEmpty);
  });
}
