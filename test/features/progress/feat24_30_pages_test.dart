import 'dart:async';

import 'package:chang_app/core/utils/study_date.dart';
import 'package:chang_app/features/assistant/data/assistant_repository.dart';
import 'package:chang_app/features/assistant/data/plan_lifecycle_repository.dart';
import 'package:chang_app/features/assistant/domain/plan_lifecycle.dart';
import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/assistant/presentation/assistant_page.dart';
import 'package:chang_app/features/assistant/presentation/plan_request_page.dart';
import 'package:chang_app/features/assistant/presentation/plan_generation_page.dart';
import 'package:chang_app/features/milestones/data/milestone_repository.dart';
import 'package:chang_app/features/milestones/presentation/goal_milestone_page.dart';
import 'package:chang_app/features/notifications/data/notification_repository.dart';
import 'package:chang_app/features/progress/data/learning_repository.dart';
import 'package:chang_app/features/statistics/data/statistics_repository.dart';
import 'package:chang_app/features/statistics/domain/weekly_statistics.dart';
import 'package:chang_app/features/statistics/presentation/statistics_page.dart';
import 'package:chang_app/features/statistics/presentation/weekly_review_page.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Assistant extends AssistantRepository {
  _Assistant(SupabaseClient client) : super(client, InboxRepository(client));
  final createdIds = <String>[];
  final sentIds = <String>[];
  final messages = <AssistantMessage>[];
  bool failSend = false;
  Completer<AssistantDraftProposal>? generating;
  Completer<AssistantThread>? delayedThread;
  Map<String, dynamic>? responseIntent;
  AssistantCancellation? token;
  @override
  Future<List<AssistantConversation>> conversations() async => [];
  @override
  Future<AssistantConversation> createConversation({
    required String id,
    String title = 'Cuộc trò chuyện mới',
  }) async {
    createdIds.add(id);
    return AssistantConversation(
      id: id,
      title: title,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<AssistantThread> thread(String id) async => delayedThread != null
      ? delayedThread!.future
      : AssistantThread(
          AssistantConversation(
            id: id,
            title: 'Kế hoạch buổi tối',
            updatedAt: DateTime.now(),
          ),
          [...messages],
        );
  @override
  Future<List<AssistantTaskChoice>> taskChoices() async => const [
    AssistantTaskChoice(id: 'task', title: 'Ôn TOEIC', minutes: 20),
  ];
  @override
  Future<AssistantMessage> send({
    required String conversationId,
    required String messageId,
    required String text,
    bool useSelectedTasks = false,
    List<String> selectedTaskIds = const [],
    bool useDaySchedule = false,
    DateTime? day,
  }) async {
    sentIds.add(messageId);
    if (failSend) {
      failSend = false;
      throw const AssistantException(
        'NOT_CONFIGURED',
        'Trợ lý AI chưa được cấu hình.',
      );
    }
    final reply = AssistantMessage(
      id: 'reply',
      conversationId: conversationId,
      role: 'assistant',
      text: 'Bạn muốn học trong khung giờ nào?',
      planningIntent: responseIntent,
      createdAt: DateTime.now(),
    );
    messages.add(reply);
    return reply;
  }

  @override
  Future<AssistantDraftProposal> generateDraft({
    required String proposalId,
    required String conversationId,
    required AssistantPlanningRequest request,
    required AssistantCancellation cancellation,
  }) async {
    token = cancellation;
    if (generating != null) return generating!.future;
    return AssistantDraftProposal(
      id: proposalId,
      request: request,
      items: buildAssistantDraft(request, []),
      createdAt: DateTime.now(),
    );
  }
}

class _Statistics extends StatisticsRepository {
  _Statistics(SupabaseClient client) : super(client, InboxRepository(client));
  final writes = <Map<String, dynamic>>[];
  WeeklyReview? stored;
  @override
  Future<WeeklyStatistics> summary(DateTime week) async =>
      WeeklyStatistics.aggregate(
        week: week,
        now: DateTime.now(),
        taskCompletions: [DateTime.now()],
        sessions: [
          FocusRecord(
            id: 'session',
            startedAt: DateTime.now().subtract(const Duration(hours: 1)),
            endedAt: DateTime.now().subtract(const Duration(minutes: 1)),
            seconds: 1530,
            projectId: 'project',
            projectName: 'Đồ án UI/UX',
          ),
        ],
      );
  @override
  Future<WeeklyReview?> review(DateTime week) async => stored;
  @override
  Future<WeeklyReview> saveReview(Map<String, dynamic> request) async {
    writes.add(request);
    return stored = WeeklyReview(
      weekStart: DateTime.parse(request['p_week']),
      helped: List<String>.from(request['p_helped']),
      difficulty: request['p_difficulty'],
      nextStep: request['p_next_step'],
      revision: 1,
      updatedAt: DateTime.now(),
    );
  }
}

void main() {
  late SupabaseClient client;
  late _Assistant assistant;
  late _Statistics statistics;
  setUp(() {
    client = SupabaseClient(
      'https://example.supabase.co',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    assistant = _Assistant(client);
    statistics = _Statistics(client);
  });
  tearDown(() => client.dispose());
  final request = AssistantPlanningRequest(
    day: studyNextDay(studyToday()),
    startMinute: 1200,
    endMinute: 1260,
    tasks: const [
      AssistantPlanningTask(taskId: 'task', title: 'Ôn TOEIC', minutes: 20),
    ],
  );
  final milestone = GoalMilestone.fromJson({
    'goal_id': 'goal',
    'title': 'Bốn phiên tập trung trong tuần',
    'target_value': 4,
    'achieved_value': 4,
    'unit': 'phiên',
    'automatic': true,
    'minimum_minutes': 25,
    'focus_seconds': 6000,
    'start_date': studyDateKey(studyWeek(studyToday())),
    'end_date': studyDateKey(studyNextDay(studyWeek(studyToday()), 6)),
    'achieved_at': DateTime.now().toUtc().toIso8601String(),
  });
  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double width = 390,
    double scale = 1,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          assistantRepositoryProvider.overrideWithValue(assistant),
          assistantDataPreferencesProvider.overrideWith(
            (ref) async => const AssistantDataPreferences(),
          ),
          assistantDraftCalendarProvider.overrideWith(
            (ref, request) async => [],
          ),
          statisticsRepositoryProvider.overrideWithValue(statistics),
          notificationListProvider.overrideWith((ref) async => []),
          goalListProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp(
          locale: const Locale('vi'),
          supportedLocales: const [Locale('vi')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              size: Size(width, 900),
            ),
            child: child!,
          ),
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('M38 M39 M40 M41 M43 adapt to $width px', (tester) async {
      for (final page in [
        const StatisticsPage(),
        const WeeklyReviewPage(),
        GoalMilestonePage(milestone: milestone),
        const AssistantPage(),
        PlanRequestPage(
          conversationId: 'conversation',
          initialRequest: request,
        ),
      ]) {
        await pump(tester, page, width: width);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
  testWidgets('Large text stays usable at 390px', (tester) async {
    for (final page in [
      const StatisticsPage(),
      const WeeklyReviewPage(),
      GoalMilestonePage(milestone: milestone),
      const AssistantPage(),
      PlanRequestPage(conversationId: 'conversation', initialRequest: request),
    ]) {
      await pump(tester, page, scale: 2);
      expect(
        tester.takeException(),
        isNull,
        reason: page.runtimeType.toString(),
      );
      await tester.pumpWidget(const SizedBox());
    }
  });
  testWidgets('Weekly note saves chosen factors and preserves entered text', (
    tester,
  ) async {
    await pump(tester, const WeeklyReviewPage());
    await tap(tester, find.text('Chia nhỏ công việc'));
    await tester.enterText(
      find.byKey(const ValueKey('review-next-step')),
      'Chia bài tập thành từng bước.',
    );
    tester.testTextInput.hide();
    await tap(tester, find.text('Lưu ghi chú'));
    expect(statistics.writes.single['p_helped'], ['SMALL_STEPS']);
    expect(
      statistics.writes.single['p_next_step'],
      'Chia bài tập thành từng bước.',
    );
    expect(find.text('Đã lưu ghi chú nhìn lại tuần.'), findsOneWidget);
  });
  testWidgets(
    'Chat retry reuses message identity and displays API configuration failure',
    (tester) async {
      assistant.failSend = true;
      await pump(tester, const AssistantPage());
      await tester.enterText(
        find.byKey(const ValueKey('assistant-message-input')),
        'Giúp mình lập lịch.',
      );
      tester.testTextInput.hide();
      await tap(tester, find.byKey(const ValueKey('assistant-send')));
      expect(find.text('Trợ lý AI chưa được cấu hình.'), findsOneWidget);
      await tap(tester, find.text('Thử lại'));
      expect(assistant.sentIds.length, 2);
      expect(assistant.sentIds[0], assistant.sentIds[1]);
      expect(assistant.createdIds.length, 1);
      expect(find.text('Bạn muốn học trong khung giờ nào?'), findsOneWidget);
    },
  );
  testWidgets(
    'Late assistant replies scroll into view after the thread reloads',
    (tester) async {
      assistant.messages.addAll(
        List.generate(
          8,
          (i) => AssistantMessage(
            id: 'history-$i',
            conversationId: 'conversation',
            role: 'user',
            text: List.filled(12, 'Thông tin học tập trước đó.').join('\n'),
            createdAt: DateTime.now(),
          ),
        ),
      );
      await pump(tester, const AssistantPage(conversationId: 'conversation'));
      assistant.responseIntent = request.toJson();
      final delayed = assistant.delayedThread = Completer<AssistantThread>();
      await tester.enterText(
        find.byKey(const ValueKey('assistant-message-input')),
        'Lập kế hoạch giúp mình.',
      );
      tester.testTextInput.hide();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(assistant.sentIds, hasLength(1));
      delayed.complete(
        AssistantThread(
          AssistantConversation(
            id: 'conversation',
            title: 'Kiểm tra cuộn',
            updatedAt: DateTime.now(),
          ),
          [...assistant.messages],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kiểm tra yêu cầu').hitTestable(), findsOneWidget);
    },
  );
  testWidgets(
    'Cancel generation returns to the same form and ignores a late result',
    (tester) async {
      assistant.generating = Completer<AssistantDraftProposal>();
      await pump(
        tester,
        PlanRequestPage(
          conversationId: 'conversation',
          initialRequest: request,
        ),
      );
      final generate = find.byKey(const ValueKey('assistant-generate-draft'));
      await tester.ensureVisible(generate);
      await tester.pumpAndSettle();
      await tester.tap(generate);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Đang tạo bản nháp kế hoạch'), findsOneWidget);
      final cancel = find.byKey(const ValueKey('assistant-cancel-generation'));
      await tester.ensureVisible(cancel);
      await tester.pump();
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(assistant.token!.isCancelled, true);
      expect(find.text('Kiểm tra yêu cầu lập kế hoạch'), findsOneWidget);
      assistant.generating!.complete(
        AssistantDraftProposal(
          id: 'draft',
          request: request,
          items: buildAssistantDraft(request, []),
          createdAt: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bản nháp đã sẵn sàng'), findsNothing);
      expect(find.text('Ôn TOEIC'), findsOneWidget);
    },
  );
  testWidgets(
    'M42 captured planning details adapt to desktop and large mobile text',
    (tester) async {
      assistant.messages.add(
        AssistantMessage(
          id: 'captured',
          conversationId: 'conversation',
          role: 'assistant',
          text: 'Kiểm tra các thông tin trước khi tạo bản nháp nhé.',
          createdAt: DateTime.now(),
          planningIntent: request.toJson(),
        ),
      );
      for (final width in [390.0, 1440.0]) {
        await pump(
          tester,
          const AssistantPage(conversationId: 'conversation'),
          width: width,
          scale: width == 390 ? 2 : 1,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('THÔNG TIN ĐÃ GHI NHẬN'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
  testWidgets(
    'Successful generation opens a draft preview without applying a schedule',
    (tester) async {
      await pump(
        tester,
        PlanRequestPage(
          conversationId: 'conversation',
          initialRequest: request,
        ),
      );
      await tap(tester, find.byKey(const ValueKey('assistant-generate-draft')));
      expect(find.text('Áp dụng kế hoạch'), findsOneWidget);
      expect(
        find.text('Xem trước kế hoạch trước khi áp dụng vào lịch của bạn.'),
        findsOneWidget,
      );
      await tap(tester, find.byTooltip('Quay lại'));
      expect(find.text('Ôn TOEIC'), findsOneWidget);
    },
  );
  testWidgets('M44 pending state stays usable on desktop', (tester) async {
    assistant.generating = Completer<AssistantDraftProposal>();
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [assistantRepositoryProvider.overrideWithValue(assistant)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(size: const Size(1440, 900)),
            child: child!,
          ),
          home: PlanGenerationPage(
            conversationId: 'conversation',
            request: request,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Đang tạo bản nháp kế hoạch'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(assistant.token!.isCancelled, true);
  });
}
