import 'dart:convert';

import 'package:chang_app/features/milestones/data/milestone_repository.dart';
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
    'Milestones are claimed by server with no client quantity or owner',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/claim_goal_milestones');
          expect(jsonDecode(request.body), {'p_goal': 'goal'});
          return http.Response(
            jsonEncode([
              {
                'goal_id': 'goal',
                'title': 'Bốn phiên học',
                'target_value': 4,
                'achieved_value': 4,
                'unit': 'phiên',
                'automatic': true,
                'minimum_minutes': 25,
                'focus_seconds': 6030,
                'start_date': '2026-11-30',
                'end_date': '2026-12-06',
                'achieved_at': '2026-12-01T11:25:00Z',
              },
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final result = await MilestoneRepository(
        client,
        _Identity(client),
      ).claim(goalId: 'goal');
      expect(result.single.target, 4);
      expect(result.single.focusSeconds, 6030);
      expect(result.single.weekly, true);
    },
  );
}
