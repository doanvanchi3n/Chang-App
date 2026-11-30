import 'dart:async';
import 'dart:convert';

import 'package:chang_app/core/utils/study_date.dart';
import 'package:chang_app/features/goals/domain/study_goal.dart';
import 'package:chang_app/features/goals/presentation/goal_form_page.dart';
import 'package:chang_app/features/goals/presentation/goal_detail_page.dart';
import 'package:chang_app/features/habits/domain/study_habit.dart';
import 'package:chang_app/features/habits/presentation/habit_form_page.dart';
import 'package:chang_app/features/habits/presentation/habit_detail_page.dart';
import 'package:chang_app/features/progress/data/learning_repository.dart';
import 'package:chang_app/features/progress/presentation/progress_page.dart';
import 'package:chang_app/features/progress/presentation/widgets/progress_widgets.dart';
import 'package:chang_app/features/projects/data/project_repository.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:chang_app/features/notifications/data/notification_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Learning extends LearningRepository {
  _Learning(SupabaseClient client) : super(client, InboxRepository(client));
  final today = studyToday();
  final requests = <Map<String, dynamic>>[];
  final applied = <String>{};
  double target = 100, current = 40;
  bool loseReply = false;
  final habitLogs = <HabitLog>[];
  late final history = [
    GoalProgressLog(
      id: 'log-1',
      delta: 40,
      valueAfter: 40,
      date: studyNextDay(today, -1),
      loggedAt: DateTime.now().toUtc(),
    ),
  ];
  StudyGoal get sampleGoal => StudyGoal(
    id: 'goal',
    title: 'Ôn 100 từ TOEIC',
    target: target,
    current: current,
    unit: 'từ',
    startDate: studyNextDay(today, -7),
    deadline: studyNextDay(today, 14),
    updatedAt: DateTime.utc(2026, 11, 30),
  );
  StudyHabit get sampleHabit => StudyHabit(
    id: 'habit',
    title: 'Đọc tài liệu 10 phút',
    startDate: studyNextDay(today, -7),
    days: [1, 2, 3, 4, 5, 6, 7],
    minutes: 10,
    updatedAt: DateTime.utc(2026, 11, 30),
    reminder: '18:30',
    logs: [...habitLogs],
  );
  StudyHabit get futureHabit => StudyHabit(
    id: 'future',
    title: 'Thói quen bắt đầu ngày mai',
    startDate: studyNextDay(today),
    days: [1, 2, 3, 4, 5, 6, 7],
    minutes: 15,
    updatedAt: DateTime.utc(2026, 11, 30),
  );
  @override
  Future<List<StudyGoal>> goals() async => [sampleGoal];
  @override
  Future<GoalDetail?> goal(String id) async =>
      GoalDetail(sampleGoal, [...history]);
  @override
  Future<List<StudyHabit>> habits() async => [sampleHabit, futureHabit];
  @override
  Future<void> change(Map<String, dynamic> request) async {
    requests.add(
      Map<String, dynamic>.from(jsonDecode(jsonEncode(request)) as Map),
    );
    if (applied.add(request['p_request'] as String)) {
      final fields = request['p_fields'] as Map;
      if (request['p_action'] == 'goal_log') {
        current += (fields['delta_value'] as num).toDouble();
        history.insert(
          0,
          GoalProgressLog(
            id: 'log-2',
            delta: (fields['delta_value'] as num).toDouble(),
            valueAfter: current,
            date: DateTime.parse(fields['recorded_on'] as String),
            loggedAt: DateTime.now().toUtc(),
          ),
        );
      }
      if (request['p_action'] == 'goal_save') {
        target = (fields['target_value'] as num).toDouble();
      }
      if (request['p_action'] == 'habit_check') {
        final date = DateTime.parse(fields['date'] as String);
        habitLogs.removeWhere((l) => l.date == date);
        if (fields['done'] == true) {
          habitLogs.add(HabitLog('check', date, DateTime.now().toUtc()));
        }
      }
    }
    if (loseReply) {
      loseReply = false;
      throw TimeoutException('Saved, reply lost');
    }
  }
}

void main() {
  late SupabaseClient client;
  late _Learning repo;
  setUp(() {
    client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    repo = _Learning(client);
  });
  tearDown(() => client.dispose());
  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double width = 390,
    double scale = 1,
    bool push = false,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learningRepositoryProvider.overrideWithValue(repo),
          learningTodayProvider.overrideWithValue(repo.today),
          projectListProvider.overrideWith((ref) async => []),
          notificationListProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp(
          builder: (_, child) => MediaQuery(
            data: MediaQueryData(
              size: Size(width, 900),
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
          home: push
              ? Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => page),
                      ),
                      child: const Text('Open'),
                    ),
                  ),
                )
              : KeyedSubtree(key: UniqueKey(), child: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (push) {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('Manual delta previews 50/100 then saves +10 exactly once', (
    tester,
  ) async {
    await pump(tester, const GoalDetailPage(goalId: 'goal'), push: true);
    await tap(tester, find.byKey(const ValueKey('record-goal-progress')));
    await tester.enterText(find.byKey(const ValueKey('goal-delta')), '10');
    await tester.pumpAndSettle();
    expect(find.textContaining('Sau khi lưu: 50/100'), findsOneWidget);
    expect(repo.requests, isEmpty);
    await tap(tester, find.byKey(const ValueKey('save-goal-log')));
    expect(repo.current, 50);
    expect(repo.history, hasLength(2));
    expect(repo.requests.single['p_action'], 'goal_log');
    expect((repo.requests.single['p_fields'] as Map)['delta_value'], 10);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Adjust target 100 to 80 preserves 40 and all history', (
    tester,
  ) async {
    final original = repo.history.single;
    await pump(tester, GoalFormPage(goal: repo.sampleGoal), push: true);
    await tester.enterText(find.byKey(const ValueKey('goal-target')), '80');
    await tester.pumpAndSettle();
    expect(find.text('Tỷ lệ: 40% → 50%'), findsOneWidget);
    expect(repo.current, 40);
    await tap(tester, find.byKey(const ValueKey('save-goal')));
    expect(repo.target, 80);
    expect(repo.current, 40);
    expect(repo.history.single, same(original));
    expect(repo.requests.single['p_action'], 'goal_save');
  });
  testWidgets(
    'Habit starts tomorrow, stays hidden today, check and undo do not add goal progress',
    (tester) async {
      await pump(tester, const ProgressPage(initialTab: 'habits'));
      expect(find.text(repo.futureHabit.title), findsNothing);
      await tap(tester, find.text('Đánh dấu đã làm'));
      expect(repo.habitLogs, hasLength(1));
      expect(repo.current, 40);
      await tap(
        tester,
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Hoàn tác'),
        ),
      );
      expect(repo.habitLogs, isEmpty);
      expect(repo.current, 40);
      await tap(tester, find.byTooltip('Ngày sau'));
      expect(find.text(repo.futureHabit.title), findsOneWidget);
      expect(find.text('Chưa đến ngày thực hiện'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Create habit uses chosen start date and retains repeat days in preview',
    (tester) async {
      await pump(tester, const HabitFormPage(), push: true);
      await tester.enterText(
        find.byKey(const ValueKey('habit-title')),
        'Luyện nghe 15 phút',
      );
      await tap(
        tester,
        find.descendant(
          of: find.byType(ProgressPicker).first,
          matching: find.text(studyDateLabel(repo.today)),
        ),
      );
      await tap(tester, find.text('Ngày mai'));
      await tap(tester, find.text('Chọn ngày'));
      await tap(tester, find.byKey(const ValueKey('save-habit')));
      final fields = repo.requests.single['p_fields'] as Map;
      expect(fields['start_date'], studyDateKey(studyNextDay(repo.today)));
      expect(fields['repeat_days'], [1, 2, 3, 4, 5, 6, 7]);
      expect(fields['linked_goal_id'], isNull);
    },
  );
  testWidgets('Edit habit reuses prefilled form with Save changes', (
    tester,
  ) async {
    await pump(tester, HabitFormPage(habit: repo.sampleHabit), push: true);
    expect(find.text('Đọc tài liệu 10 phút'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('habit-title')),
      'Đọc sách 10 phút',
    );
    await tap(tester, find.byKey(const ValueKey('save-habit')));
    expect(repo.requests.single['p_action'], 'habit_save');
    expect(
      (repo.requests.single['p_fields'] as Map)['start_date'],
      studyDateKey(repo.sampleHabit.startDate),
    );
    expect(repo.requests.single['p_expected'], isNotNull);
  });
  testWidgets(
    'Retry lost reply freezes same request and does not add delta twice',
    (tester) async {
      repo.loseReply = true;
      await pump(tester, const GoalDetailPage(goalId: 'goal'), push: true);
      await tap(tester, find.byKey(const ValueKey('record-goal-progress')));
      await tester.enterText(find.byKey(const ValueKey('goal-delta')), '10');
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('save-goal-log')));
      expect(find.text('Thử lưu lại'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('save-goal-log')));
      expect(repo.requests, hasLength(2));
      expect(repo.requests[0], repo.requests[1]);
      expect(repo.current, 50);
      expect(repo.history, hasLength(2));
    },
  );
  testWidgets('Desktop asks before abandoning an unrecorded delta', (
    tester,
  ) async {
    await pump(
      tester,
      const GoalDetailPage(goalId: 'goal'),
      width: 1440,
      push: true,
    );
    await tester.enterText(find.byKey(const ValueKey('goal-delta')), '10');
    await tap(tester, find.text('Quay lại'));
    expect(find.text('Bỏ ghi nhận chưa lưu?'), findsOneWidget);
    await tap(tester, find.text('Ở lại'));
    expect(find.byType(GoalDetailPage), findsOneWidget);
    expect(repo.requests, isEmpty);
  });
  for (final size in [
    (390.0, 1.0),
    (768.0, 1.0),
    (1440.0, 1.0),
    (390.0, 2.0),
  ]) {
    testWidgets('M31–M37 render at ${size.$1}px, text ${size.$2}x', (
      tester,
    ) async {
      for (final page in [
        const ProgressPage(),
        const GoalFormPage(),
        const GoalDetailPage(goalId: 'goal'),
        GoalFormPage(goal: repo.sampleGoal),
        const ProgressPage(initialTab: 'habits'),
        const HabitFormPage(),
        const HabitDetailPage(habitId: 'habit'),
      ]) {
        await pump(tester, page, width: size.$1, scale: size.$2);
        expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
      }
    });
  }
}
