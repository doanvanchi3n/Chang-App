import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/assistant/domain/plan_lifecycle.dart';
import 'package:chang_app/features/calendar/domain/schedule_event.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final request = AssistantPlanningRequest(
    day: DateTime(2030, 10, 8),
    startMinute: 1210,
    endMinute: 1270,
    tasks: const [
      AssistantPlanningTask(taskId: 'toeic', title: 'Ôn TOEIC', minutes: 20),
      AssistantPlanningTask(
        taskId: 'reading',
        title: 'Đọc tài liệu',
        minutes: 30,
      ),
    ],
  );
  final original = buildAssistantDraft(request, []);
  test('Reordering recalculates times without changing task identity or original draft', () {
    final reordered = reflowAssistantDraft([
      original[2],
      original[1],
      original[0],
    ], request.start);
    expect(reordered.map((item) => item.taskId), ['reading', null, 'toeic']);
    expect(reordered.last.end, request.end);
    expect(original.first.taskId, 'toeic');
    expect(validateAssistantDraft(request, reordered), isNull);
  });
  test('Edited drafts reject duplicate, foreign or missing study tasks, overlaps and overflow', () {
    expect(
      validateAssistantDraft(request, [original.first, original.first]),
      isNotNull,
    );
    expect(validateAssistantDraft(request, [original[1]]), isNotNull);
    expect(
      validateAssistantDraft(request, [
        AssistantDraftItem(
          taskId: 'foreign',
          title: 'X',
          start: request.start,
          end: request.end,
        ),
      ]),
      isNotNull,
    );
    expect(
      validateAssistantDraft(
        request,
        reflowAssistantDraft(
          original,
          request.start.add(const Duration(minutes: 1)),
        ),
      ),
      isNotNull,
    );
    expect(validateAssistantDraft(request, [original.first]), isNull);
  });
  test('Schedule checks include breaks and allow touching boundaries', () {
    final event = ScheduleEvent(
      id: 'existing',
      title: 'Tiếng Anh',
      start: original[1].start,
      end: original[1].end,
    );
    expect(
      validateAssistantDraft(
        request,
        original,
        events: [event],
        checkSchedule: true,
      ),
      isNotNull,
    );
    expect(validateAssistantDraft(request, original, events: [event]), isNull);
    final before = ScheduleEvent(
      id: 'before',
      title: 'Tiếng Anh',
      start: request.start.subtract(const Duration(hours: 1)),
      end: request.start,
    );
    expect(
      validateAssistantDraft(
        request,
        original,
        events: [before],
        checkSchedule: true,
      ),
      isNull,
    );
  });
}
