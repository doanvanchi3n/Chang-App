import 'dart:convert';

import 'package:chang_app/features/progress/data/learning_repository.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:chang_app/features/notifications/domain/app_notification.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Identity extends InboxRepository {
  _Identity(super.client);
  @override
  Future<String> ensureUserId() async => 'owner';
}

Map<String, dynamic> goal({bool automatic = false}) => {
  'id': 'goal',
  'title': 'Ôn từ',
  'target_value': 100,
  'current_value': automatic ? 1 : 40,
  'unit': automatic ? 'phiên' : 'từ',
  'start_date': '2030-10-07',
  'deadline': '2030-10-11T16:59:59.999999Z',
  'updated_at': '2030-10-07T00:00:00Z',
  'measurement': automatic ? 'FOCUS_SESSIONS' : 'MANUAL',
  'minimum_session_minutes': 25,
  'project_id': automatic ? 'related-project' : null,
};
http.Response response(Object? json, http.Request request) => http.Response(
  jsonEncode(json),
  200,
  request: request,
  headers: {'content-type': 'application/json'},
);
SupabaseClient makeClient(Future<http.Response> Function(http.Request) call) =>
    SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(call),
    );

void main() {
  test(
    'Goal list scopes owner and returns real quantities from view',
    () async {
      final client = makeClient((request) async {
        expect(request.url.path, '/rest/v1/study_goal_totals');
        expect(request.url.queryParameters['user_id'], 'eq.owner');
        expect(request.url.queryParameters['status'], 'neq.ARCHIVED');
        return response([goal()], request);
      });
      addTearDown(client.dispose);
      final data = await LearningRepository(client, _Identity(client)).goals();
      expect(data.single.current, 40);
      expect(data.single.percent, 40);
    },
  );
  test('Automatic goal uses actual terminal session seconds and Vietnam day boundaries', () async {
    final client = makeClient((request) async {
      if (request.url.path.endsWith('study_goal_totals')) {
        expect(request.url.queryParameters['user_id'], 'eq.owner');
        expect(request.url.queryParameters['id'], 'eq.goal');
        return response(goal(automatic: true), request);
      }
      expect(request.url.path, '/rest/v1/focus_sessions');
      expect(
        request.url.queryParameters['select'],
        'id,ended_at,actual_duration_seconds',
      );
      expect(
        request.url.queryParameters.containsKey('tasks.project_id'),
        false,
      );
      expect(request.url.queryParameters['user_id'], 'eq.owner');
      expect(
        request.url.queryParameters['actual_duration_seconds'],
        'gte.1500',
      );
      expect(
        request.url.queryParameters['status'],
        'in.("COMPLETED","EARLY_STOPPED")',
      );
      final ended = request.url.queryParametersAll['ended_at'];
      expect(ended, contains('gte.2030-10-06T17:00:00.000Z'));
      expect(ended, contains('lt.2030-10-11T17:00:00.000Z'));
      return response([
        {
          'id': 'session',
          'ended_at': '2030-10-08T12:30:00Z',
          'actual_duration_seconds': 1860,
        },
      ], request);
    });
    addTearDown(client.dispose);
    final result = await LearningRepository(
      client,
      _Identity(client),
    ).goal('goal');
    expect(result!.logs.single.automatic, true);
    expect(result.logs.single.delta, 1);
    expect(result.logs.single.note, '31 phút tập trung');
  });
  test(
    'Writes use the checked RPC without client-supplied user identity',
    () async {
      final payload = {
        'p_request': 'request',
        'p_action': 'goal_log',
        'p_id': 'goal',
        'p_fields': {'delta_value': 10, 'recorded_on': '2030-10-08'},
        'p_expected': null,
      };
      final client = makeClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/rest/v1/rpc/apply_learning_change');
        expect(jsonDecode(request.body), payload);
        return response({'id': 'goal'}, request);
      });
      addTearDown(client.dispose);
      await LearningRepository(client, _Identity(client)).change(payload);
    },
  );
  test(
    'Habit reminders route to habit detail rather than a task with same ID',
    () {
      final item = AppNotification.fromJson({
        'id': 'notification',
        'title': 'Đọc sách',
        'body': 'Nhắc thói quen',
        'type': 'SYSTEM',
        'reference_kind': 'HABIT',
        'reference_id': 'habit',
        'is_read': false,
        'created_at': '2030-10-08T00:00:00Z',
      });
      expect(item.habitId, 'habit');
      expect(item.taskId, isNull);
    },
  );
}
