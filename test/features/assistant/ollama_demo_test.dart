import 'package:chang_app/core/config/ai_api_config.dart';
import 'package:chang_app/features/assistant/domain/assistant.dart';
import 'package:chang_app/features/assistant/domain/plan_lifecycle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AssistantPlanningRequest request() => AssistantPlanningRequest(
    day: DateTime(2030, 10, 8),
    startMinute: 1210,
    endMinute: 1270,
    breakMinutes: 10,
    tasks: const [
      AssistantPlanningTask(
        taskId: '11111111-1111-4111-8111-111111111111',
        title: 'Ôn TOEIC',
        minutes: 20,
        isAdHoc: true,
      ),
      AssistantPlanningTask(
        taskId: '22222222-2222-4222-8222-222222222222',
        title: 'Đọc tài liệu',
        minutes: 30,
        isAdHoc: true,
      ),
    ],
  );
  test('FEAT-30: unlinked activities produce 20/10/30 draft only, edits retain links and window', () {
    final before = request();
    final draft = buildAssistantDraft(before, []);
    expect(draft.map((b) => b.minutes), [20, 10, 30]);
    expect(draft.last.end, before.end);
    expect(draft.first.isAdHoc, isTrue);
    expect(draft[1].isBreak, isTrue);
    expect(validateAssistantDraft(before, draft), isNull);
    expect(AssistantDraftItem.fromJson(draft.first.toJson()).isAdHoc, isTrue);
    final changed = before.copyWith(
      tasks: [before.tasks.first.copyWith(minutes: 30), before.tasks.last],
    );
    expect(changed.totalMinutes, 70);
    expect(changed.breakMinutes, 10);
    expect(changed.tasks.last.minutes, 30);
    expect(changed.validationError, contains('vượt 10 phút'));
    expect(
      () => buildAssistantDraft(changed, []),
      throwsA(isA<AssistantException>()),
    );
    expect(
      AssistantPlanningRequest.fromJson(changed.toJson()).tasks.first.isAdHoc,
      isTrue,
    );
  });
  test('LAN config only permits a private IPv4 in debug/demo', () {
    expect(
      AiApiConfig.demoEndpoint(
        'http://192.168.1.82:8080',
        allowHttp: true,
      ).toString(),
      'http://192.168.1.82:8080/assistant/replies',
    );
    for (final url in [
      'http://8.8.8.8:8080',
      'http://0.0.0.0:8080',
      'http://192.168.1.82:8080?x=1',
      'http://name:password@192.168.1.82:8080',
    ]) {
      expect(
        () => AiApiConfig.demoEndpoint(url, allowHttp: true),
        throwsArgumentError,
      );
    }
    expect(
      () => AiApiConfig.demoEndpoint(
        'http://192.168.1.82:8080',
        allowHttp: false,
      ),
      throwsArgumentError,
    );
  });
}
