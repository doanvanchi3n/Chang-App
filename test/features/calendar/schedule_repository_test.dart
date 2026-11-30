import 'dart:convert';

import 'package:chang_app/features/calendar/data/schedule_repository.dart';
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
  test(
    'Calendar read scopes owner and local day, including following day',
    () async {
      final day = DateTime(2030, 10, 8);
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/schedule_events');
          expect(request.url.queryParameters['user_id'], 'eq.owner');
          expect(
            request.url.queryParameters['start_time'],
            'lt.${DateTime(2030, 10, 10).toUtc().toIso8601String()}',
          );
          expect(
            request.url.queryParameters['end_time'],
            'gt.${day.toUtc().toIso8601String()}',
          );
          return http.Response(
            '[]',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      expect(
        await ScheduleRepository(client, _Identity(client)).list(day),
        isEmpty,
      );
    },
  );
  test(
    'Save sends one checked RPC and returns conflicts without claiming success',
    () async {
      final payload = {
        'p_id': 'request-id',
        'p_task': 'task-id',
        'p_subtask': null,
        'p_start': '2030-10-08T12:10:00Z',
        'p_minutes': 25,
        'p_reminder': 5,
        'p_allow_overlap': false,
      };
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/rest/v1/rpc/schedule_task_checked');
          expect(jsonDecode(request.body), payload);
          return http.Response(
            jsonEncode({
              'event_id': null,
              'conflicts': [
                {
                  'id': 'english',
                  'title': 'Tiếng Anh',
                  'start_time': '2030-10-08T12:00:00Z',
                  'end_time': '2030-10-08T13:00:00Z',
                },
              ],
            }),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final result = await ScheduleRepository(
        client,
        _Identity(client),
      ).save(payload);
      expect(result.eventId, isNull);
      expect(result.conflicts.single.title, 'Tiếng Anh');
    },
  );
}
