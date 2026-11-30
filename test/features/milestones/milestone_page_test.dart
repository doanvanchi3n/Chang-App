import 'dart:async';

import 'package:chang_app/app/navigation.dart';
import 'package:chang_app/features/milestones/data/milestone_repository.dart';
import 'package:chang_app/features/milestones/presentation/goal_milestone_page.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Awards extends MilestoneRepository {
  _Awards(SupabaseClient client) : super(client, InboxRepository(client));
  @override
  Future<List<GoalMilestone>> claim({String? goalId}) async => [
    GoalMilestone.fromJson({
      'goal_id': 'goal',
      'title': 'Bốn phiên học',
      'target_value': 4,
      'achieved_value': 4,
      'unit': 'phiên',
      'automatic': true,
      'minimum_minutes': 25,
      'focus_seconds': 6000,
      'start_date': '2030-10-07',
      'end_date': '2030-10-13',
      'achieved_at': '2030-10-09T11:25:00Z',
    }),
  ];
}

void main() {
  late SupabaseClient client;
  setUp(() {
    client = SupabaseClient(
      'https://example.supabase.co',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
  });
  tearDown(() => client.dispose());
  testWidgets(
    'A fast milestone response waits until the saved form has closed',
    (tester) async {
      final repository = _Awards(client);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            home: const Scaffold(body: Text('Danh sách mục tiêu')),
          ),
        ),
      );
      unawaited(
        rootNavigatorKey.currentState!.push<void>(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              body: TextButton(
                onPressed: () {
                  unawaited(celebrateReachedGoals(repository, goalId: 'goal'));
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => rootNavigatorKey.currentState!.pop(),
                  );
                },
                child: const Text('Lưu mục tiêu'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu mục tiêu'));
      await tester.pumpAndSettle();
      expect(find.text('Bạn đã đạt mục tiêu tuần!'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng màn đạt mốc'));
      await tester.pumpAndSettle();
      expect(find.text('Danh sách mục tiêu'), findsOneWidget);
      expect(find.text('Lưu mục tiêu'), findsNothing);
    },
  );
}
