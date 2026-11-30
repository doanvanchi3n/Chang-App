import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/calendar/domain/schedule_event.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final request = AssistantPlanningRequest(
    day: DateTime(2030, 10, 8),
    startMinute: 19 * 60,
    endMinute: 21 * 60,
    tasks: const [
      AssistantPlanningTask(taskId: 'one', title: 'Ôn từ', minutes: 20),
      AssistantPlanningTask(taskId: 'two', title: 'Đọc tài liệu', minutes: 30),
    ],
    breakMinutes: 10,
  );
  test(
    'Draft includes breaks only between tasks and keeps existing appointments',
    () {
      final english = ScheduleEvent(
        id: 'english',
        title: 'Tiếng Anh',
        start: request.start,
        end: request.start.add(const Duration(minutes: 60)),
      );
      final draft = buildAssistantDraft(request, [english]);
      expect(draft.map((item) => item.minutes), [20, 10, 30]);
      expect(draft.first.start, english.end);
      expect(draft.last.end, request.end);
      expect(draft[1].isBreak, true);
      expect(english.end, request.start.add(const Duration(minutes: 60)));
    },
  );
  test('Overfull, duplicate tasks and missing permission are rejected', () {
    expect(
      request.copyWith(endMinute: request.startMinute + 59).validationError,
      isNotNull,
    );
    expect(
      request
          .copyWith(tasks: [request.tasks.first, request.tasks.first])
          .validationError,
      isNotNull,
    );
    expect(
      request.copyWith(useSelectedTasks: false).validationError,
      isNotNull,
    );
    expect(
      request.copyWith(endMinute: request.startMinute).validationError,
      isNotNull,
    );
  });
  test('No available slot gives a useful error; disabled schedule scope skips existing events', () {
    final occupied = ScheduleEvent(
      id: 'busy',
      title: 'Lịch đã có',
      start: request.start,
      end: request.end,
    );
    expect(
      () => buildAssistantDraft(request, [occupied]),
      throwsA(isA<AssistantException>()),
    );
    final items = buildAssistantDraft(request.copyWith(useDaySchedule: false), [
      occupied,
    ]);
    expect(items.first.start, request.start);
  });
  test('Cancellation remains cancelled across asynchronous stages', () {
    final token = AssistantCancellation()..cancel();
    expect(token.throwIfCancelled, throwsA(isA<AssistantException>()));
  });
}
