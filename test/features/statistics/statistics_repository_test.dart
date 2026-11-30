import 'dart:convert';

import 'package:chang_app/features/statistics/data/statistics_repository.dart';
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
  test('Summary queries own terminal sessions and completed tasks within Vietnam week', () async {
    final paths = <String>{};
    final client = SupabaseClient(
      'https://example.supabase.co',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        paths.add(req.url.path);
        final params = req.url.queryParameters;
        expect(params['user_id'], 'eq.owner');
        final field = req.url.path.endsWith('focus_sessions')
            ? 'ended_at'
            : 'completed_at';
        expect(
          req.url.queryParametersAll[field],
          contains('gte.2030-10-06T17:00:00.000Z'),
        );
        expect(
          req.url.queryParametersAll[field],
          contains('lte.2030-10-09T12:00:00.000Z'),
        );
        if (field == 'ended_at') {
          expect(params['actual_duration_seconds'], 'gt.0');
          expect(params['status'], 'in.("COMPLETED","EARLY_STOPPED")');
        } else {
          expect(params['status'], 'eq.COMPLETED');
        }
        return http.Response(
          '[]',
          200,
          request: req,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final repo = StatisticsRepository(
      client,
      _Identity(client),
      clock: () => DateTime.utc(2030, 10, 9, 12),
    );
    final data = await repo.summary(DateTime(2030, 10, 7));
    expect(paths.length, 2);
    expect(data.empty, true);
  });
  test(
    'Weekly note uses checked server RPC with stable intent and revision',
    () async {
      final payload = {
        'p_request': 'intent',
        'p_week': '2030-10-07',
        'p_helped': ['SMALL_STEPS'],
        'p_difficulty': '',
        'p_next_step': 'Chia nhỏ việc',
        'p_expected': 0,
      };
      final client = SupabaseClient(
        'https://example.supabase.co',
        'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((req) async {
          expect(req.url.path, '/rest/v1/rpc/save_weekly_review');
          expect(jsonDecode(req.body), payload);
          return http.Response(
            jsonEncode({
              'week_start': '2030-10-07',
              'helped': ['SMALL_STEPS'],
              'difficulty': '',
              'next_step': 'Chia nhỏ việc',
              'revision': 1,
              'updated_at': '2030-10-08T12:00:00Z',
            }),
            200,
            request: req,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final result = await StatisticsRepository(
        client,
        _Identity(client),
      ).saveReview(payload);
      expect(result.revision, 1);
      expect(result.nextStep, 'Chia nhỏ việc');
    },
  );
}
