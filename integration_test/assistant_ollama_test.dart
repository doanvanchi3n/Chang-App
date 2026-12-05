import 'package:chang_app/app/app.dart';
import 'package:chang_app/app/router/app_router.dart';
import 'package:chang_app/core/config/ai_api_config.dart';
import 'package:chang_app/features/assistant/data/assistant_repository.dart';
import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Opt-in: real device + Supabase + local Ollama. Creates a conversation/draft,
// never presses Apply or writes tasks/calendar fixtures.
class _AssistantTestBinding extends IntegrationTestWidgetsFlutterBinding {
  // Synthetic Vietnamese input must not compete with the device's real IME.
  @override
  bool get registerTestTextInput => true;
}

void main() {
  _AssistantTestBinding();

  testWidgets(
    'FEAT-29/30: real Vietnamese chat, partial edit and draft review',
    (tester) async {
      expect(
        AiApiConfig.baseUrl,
        isNotEmpty,
        reason: 'Pass --dart-define=AI_API_BASE_URL for this opt-in test.',
      );

      Future<void> waitFor(bool Function() ready, String description) async {
        final deadline = DateTime.now().add(const Duration(seconds: 120));
        while (!ready()) {
          if (DateTime.now().isAfter(deadline)) fail('Timed out: $description');
          await tester.pump(const Duration(milliseconds: 250));
        }
      }

      await app.main();
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChangApp)),
      );
      container.read(appRouterProvider).go('/assistant');
      await waitFor(
        () =>
            find.byKey(const ValueKey('assistant-send')).evaluate().isNotEmpty,
        'assistant page',
      );
      final repo = container.read(assistantRepositoryProvider);
      final beforeConversations = (await repo.conversations())
          .map((c) => c.id)
          .toSet();
      final client = Supabase.instance.client;
      final user = client.auth.currentUser!.id;
      Future<List<Map<String, dynamic>>> business(String table) async =>
          await client.from(table).select().eq('user_id', user).order('id');
      final beforeTasks = await business('tasks');
      final beforeCalendar = await business('schedule_events');

      Future<void> send(String text) async {
        await waitFor(
          () =>
              tester
                  .widget<TextField>(
                    find.byKey(const ValueKey('assistant-message-input')),
                  )
                  .enabled !=
              false,
          'composer enabled after previous response',
        );
        await tester.enterText(
          find.byKey(const ValueKey('assistant-message-input')),
          text,
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await waitFor(
          () =>
              tester
                  .widget<FilledButton>(
                    find.byKey(const ValueKey('assistant-send')),
                  )
                  .onPressed !=
              null,
          'send enabled',
        );
        debugPrint('CHECK: submitting message (${text.length} characters)');
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pump();
      }

      await send(
        'Từ 20:10 đến 21:10, ôn TOEIC 20 phút, nghỉ 10 phút, đọc tài liệu 30 phút',
      );
      await waitFor(
        () => find.text('Tổng 60 phút / khung 60 phút').evaluate().isNotEmpty,
        '60-minute structured reply',
      );
      final conversation = (await repo.conversations()).firstWhere(
        (c) => !beforeConversations.contains(c.id),
      );
      Future<AssistantPlanningRequest> latestRequest() async {
        final thread = await repo.thread(conversation.id);
        return AssistantPlanningRequest.fromJson(
          thread.messages
              .lastWhere((m) => m.role == 'assistant')
              .planningIntent!,
        );
      }

      final first = await latestRequest();
      debugPrint('CHECK: first structured request received');
      expect(first.startMinute, 1210);
      expect(first.endMinute, 1270);
      expect(first.tasks.map((t) => t.minutes), [20, 30]);
      expect(first.breakMinutes, 10);
      expect(first.totalMinutes, 60);

      await send(
        'Chỉ sửa thời lượng TOEIC thành 30 phút, giữ nguyên các mục còn lại.',
      );
      await waitFor(
        () => find.text('Tổng 70 phút / khung 60 phút').evaluate().isNotEmpty,
        '70-minute edit',
      );
      final edited = await latestRequest();
      debugPrint('CHECK: edited structured request received');
      expect(edited.tasks.first.taskId, first.tasks.first.taskId);
      expect(edited.tasks.first.minutes, 30);
      expect(edited.tasks.last.toJson(), first.tasks.last.toJson());
      expect(edited.breakMinutes, first.breakMinutes);
      expect(edited.startMinute, first.startMinute);
      expect(edited.endMinute, first.endMinute);
      expect(edited.validationError, contains('vượt 10 phút'));

      final review = find.text('Kiểm tra yêu cầu').last;
      await tester.ensureVisible(review);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(review);
      await waitFor(
        () => find
            .byKey(const ValueKey('assistant-generate-draft'))
            .evaluate()
            .isNotEmpty,
        'request review',
      );
      final generate = find.byKey(const ValueKey('assistant-generate-draft'));
      await tester.ensureVisible(generate);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(generate);
      await waitFor(
        () => find.textContaining('vượt 10 phút').evaluate().isNotEmpty,
        'overfull request blocked',
      );
      expect(find.text('Đang tạo bản nháp kế hoạch'), findsNothing);
      expect(await business('tasks'), beforeTasks);
      expect(await business('schedule_events'), beforeCalendar);

      final duration = find.byKey(
        ValueKey('assistant-duration-${edited.tasks.first.taskId}'),
      );
      await tester.ensureVisible(duration);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(duration, '20');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(generate);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(generate);
      await waitFor(
        () => find.byKey(const ValueKey('plan-apply')).evaluate().isNotEmpty,
        'draft preview',
      );
      expect(await business('tasks'), beforeTasks);
      expect(await business('schedule_events'), beforeCalendar);
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
