import 'dart:async';

import 'package:chang_app/core/utils/study_date.dart';
import 'package:chang_app/features/assistant/data/assistant_repository.dart';
import 'package:chang_app/features/assistant/data/plan_lifecycle_repository.dart';
import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/assistant/domain/plan_lifecycle.dart';
import 'package:chang_app/features/assistant/presentation/assistant_activity_page.dart';
import 'package:chang_app/features/assistant/presentation/plan_edit_page.dart';
import 'package:chang_app/features/assistant/presentation/plan_generation_page.dart';
import 'package:chang_app/features/calendar/domain/schedule_event.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Assistant extends AssistantRepository {
  _Assistant(super.client, super.inbox);
  @override
  Future<AssistantDraftProposal> generateDraft({
    required String proposalId,
    required String conversationId,
    required AssistantPlanningRequest request,
    required AssistantCancellation cancellation,
  }) async => throw const AssistantException(
    'INSUFFICIENT_TIME',
    'Không đủ khoảng trống; hãy chọn khung giờ khác.',
  );
}

class _Plans extends PlanLifecycleRepository {
  _Plans(super.assistant, this.saved);
  AssistantDraftProposal saved;
  AssistantDataPreferences settings = const AssistantDataPreferences();
  int applyCount = 0, editCount = 0, undoCount = 0;
  bool failSettings = false, failApply = false;
  Completer<AssistantDraftProposal>? applying;
  @override
  Future<List<ScheduleEvent>> calendar(
    AssistantPlanningRequest request,
  ) async => [];
  @override
  Future<AssistantDataPreferences> preferences() async => settings;
  @override
  Future<AssistantDataPreferences> savePreferences(
    AssistantDataPreferences value,
  ) async {
    if (failSettings) {
      throw const AssistantException('OFFLINE', 'Chưa lưu được cài đặt.');
    }
    return settings = AssistantDataPreferences(
      selectedTasks: value.selectedTasks,
      daySchedule: value.daySchedule,
      weeklyReview: value.weeklyReview,
      revision: settings.revision + 1,
    );
  }

  @override
  Future<List<AssistantActivity>> activities({int page = 0}) async => [
    AssistantActivity(
      id: 'activity',
      kind: 'DRAFT_CREATED',
      createdAt: DateTime.now(),
      proposalId: saved.id,
      snapshot: {
        'planning_request': saved.request.toJson(),
        'draft_items': saved.items.map((i) => i.toJson()).toList(),
      },
    ),
  ];
  @override
  Future<AssistantDraftProposal> proposal(String id) async => saved;
  AssistantDraftProposal changed({
    String? status,
    List<AssistantDraftItem>? items,
  }) => AssistantDraftProposal(
    id: saved.id,
    request: saved.request,
    items: items ?? saved.items,
    createdAt: saved.createdAt,
    revision: saved.revision + 1,
    status: status ?? saved.status,
  );
  @override
  Future<AssistantDraftProposal> apply(AssistantDraftProposal proposal) async {
    applyCount++;
    if (failApply) {
      throw const PostgrestException(message: 'PLAN_CONFLICT', code: '40001');
    }
    return applying != null
        ? applying!.future
        : saved = changed(status: 'APPLIED');
  }

  @override
  Future<AssistantDraftProposal> edit(
    AssistantDraftProposal proposal,
    List<AssistantDraftItem> items,
    String editId,
  ) async {
    editCount++;
    return saved = changed(items: items);
  }

  @override
  Future<AssistantDraftProposal> revert(String id) async {
    undoCount++;
    return saved = changed(status: 'REVERTED');
  }
}

void main() {
  late SupabaseClient client;
  late _Assistant assistant;
  late _Plans plans;
  final request = AssistantPlanningRequest(
    day: studyNextDay(studyToday()),
    startMinute: 1210,
    endMinute: 1270,
    tasks: const [
      AssistantPlanningTask(
        taskId: 'toeic',
        title: 'Ôn 15 từ TOEIC',
        minutes: 20,
      ),
      AssistantPlanningTask(
        taskId: 'reading',
        title: 'Đọc tài liệu cơ sở dữ liệu',
        minutes: 30,
      ),
    ],
  );
  setUp(() {
    client = SupabaseClient(
      'https://example.supabase.co',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    assistant = _Assistant(client, InboxRepository(client));
    plans = _Plans(
      assistant,
      AssistantDraftProposal(
        id: 'plan',
        request: request,
        items: buildAssistantDraft(request, []),
        createdAt: DateTime.now(),
      ),
    );
  });
  tearDown(() => client.dispose());
  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double width = 390,
    double scale = 1,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          assistantRepositoryProvider.overrideWithValue(assistant),
          planLifecycleRepositoryProvider.overrideWithValue(plans),
        ],
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('vi')],
          locale: const Locale('vi'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: Size(width, 1000),
              textScaler: TextScaler.linear(scale),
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
    await tester.ensureVisible(finder.first);
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'M45–48 and M50 render at mobile/tablet/desktop and 2x mobile text',
    (tester) async {
      for (final size in [
        (390.0, 1.0),
        (768.0, 1.0),
        (1440.0, 1.0),
        (390.0, 2.0),
      ]) {
        for (final page in [
          PlanDraftPreviewPage(proposal: plans.saved),
          PlanExplanationPage(proposal: plans.saved),
          PlanEditPage(proposal: plans.saved),
          PlanDraftPreviewPage(proposal: plans.changed(status: 'APPLIED')),
          const AssistantActivityPage(),
        ]) {
          await pump(tester, page, width: size.$1, scale: size.$2);
          expect(
            tester.takeException(),
            isNull,
            reason: '${page.runtimeType} ${size.$1} scale ${size.$2}',
          );
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    },
  );
  testWidgets(
    'Apply disables repeat clicks while pending and only shows success after storage',
    (tester) async {
      plans.applying = Completer();
      await pump(tester, PlanDraftPreviewPage(proposal: plans.saved));
      await tester.ensureVisible(find.byKey(const ValueKey('plan-apply')));
      await tester.tap(find.byKey(const ValueKey('plan-apply')));
      await tester.pump();
      expect(plans.applyCount, 1);
      expect(find.text('Đã thêm kế hoạch vào lịch'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('plan-apply')));
      await tester.pump();
      expect(plans.applyCount, 1);
      plans.applying!.complete(plans.changed(status: 'APPLIED'));
      await tester.pumpAndSettle();
      expect(find.text('Đã thêm kế hoạch vào lịch'), findsOneWidget);
    },
  );
  testWidgets(
    'An apply conflict preserves the draft and shows no success result',
    (tester) async {
      plans.failApply = true;
      await pump(tester, PlanDraftPreviewPage(proposal: plans.saved));
      await tap(tester, find.byKey(const ValueKey('plan-apply')));
      expect(find.textContaining('Chưa thêm khung nào'), findsOneWidget);
      expect(find.text('Đã thêm kế hoạch vào lịch'), findsNothing);
      expect(plans.saved.status, 'DRAFT');
      expect(find.text('Chỉnh sửa bản nháp'), findsOneWidget);
    },
  );
  testWidgets('Edit changes duration locally; saving updates only the draft', (
    tester,
  ) async {
    await pump(tester, PlanDraftPreviewPage(proposal: plans.saved));
    await tap(tester, find.text('Chỉnh sửa bản nháp'));
    await tester.enterText(find.byType(TextFormField).first, '15');
    await tester.pump();
    expect(plans.editCount, 0);
    expect(plans.applyCount, 0);
    await tap(tester, find.byKey(const ValueKey('plan-save-draft')));
    expect(plans.editCount, 1);
    expect(plans.saved.items.first.minutes, 15);
    expect(plans.applyCount, 0);
    expect(find.text('Áp dụng kế hoạch'), findsOneWidget);
  });
  testWidgets('Cancel edits confirms and leaves the saved draft unchanged', (
    tester,
  ) async {
    await pump(tester, PlanDraftPreviewPage(proposal: plans.saved));
    await tap(tester, find.text('Chỉnh sửa bản nháp'));
    await tester.enterText(find.byType(TextFormField).first, '15');
    await tester.pump();
    await tap(tester, find.text('Hủy chỉnh sửa'));
    expect(find.text('Hủy chỉnh sửa bản nháp?'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Hủy chỉnh sửa'));
    expect(plans.editCount, 0);
    expect(plans.saved.items.first.minutes, 20);
  });
  testWidgets('Undo confirms and updates the displayed result', (tester) async {
    plans.saved = plans.changed(status: 'APPLIED');
    await pump(tester, PlanDraftPreviewPage(proposal: plans.saved));
    await tap(tester, find.byKey(const ValueKey('plan-undo')));
    expect(plans.undoCount, 0);
    await tap(tester, find.widgetWithText(FilledButton, 'Hoàn tác áp dụng'));
    expect(plans.undoCount, 1);
    expect(find.text('Đã hoàn tác kế hoạch'), findsOneWidget);
  });
  testWidgets(
    'M49 retains request and offers retry, manual scheduling and editing',
    (tester) async {
      await pump(
        tester,
        PlanGenerationPage(conversationId: 'conversation', request: request),
      );
      expect(find.text('Chưa tạo được bản nháp'), findsOneWidget);
      expect(find.text('Yêu cầu vẫn được giữ'), findsOneWidget);
      expect(find.text('Tự xếp lịch'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text('Sửa yêu cầu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Failed preference write keeps prior consent; successful retry persists it',
    (tester) async {
      plans.failSettings = true;
      await pump(tester, const AssistantActivityPage());
      final toggle = find.byType(SwitchListTile).last;
      await tap(tester, toggle);
      expect(plans.settings.weeklyReview, false);
      expect(find.text('Chưa lưu được cài đặt.'), findsOneWidget);
      plans.failSettings = false;
      await tap(tester, toggle);
      expect(plans.settings.weeklyReview, true);
      expect(find.text('✓ Cài đặt đã lưu.'), findsOneWidget);
    },
  );
}
