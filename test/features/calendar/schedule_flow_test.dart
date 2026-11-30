import 'dart:async';

import 'package:chang_app/features/calendar/data/schedule_repository.dart';
import 'package:chang_app/features/calendar/domain/schedule_event.dart';
import 'package:chang_app/features/calendar/presentation/calendar_day_page.dart';
import 'package:chang_app/features/calendar/presentation/schedule_task_page.dart';
import 'package:chang_app/features/calendar/presentation/schedule_conflict_page.dart';
import 'package:chang_app/features/notifications/data/notification_repository.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:chang_app/features/tasks/data/task_management_repository.dart';
import 'package:chang_app/features/tasks/domain/task_detail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

DateTime at(int hour, [int minute = 0]) => DateTime(2030, 10, 8, hour, minute);
final english = ScheduleEvent(
  id: 'english',
  title: 'Tiếng Anh',
  start: at(19),
  end: at(20),
);
final task = TaskDetail(
  id: 'task',
  title: 'Phác thảo luồng đăng ký',
  priority: TaskPriority.medium,
  status: TaskStatus.inProgress,
  isArchived: false,
  progressPercentage: 40,
  updatedAt: DateTime.utc(2030),
  project: const TaskProjectSummary(
    id: 'project',
    name: 'Đồ án UI/UX',
    colorHex: '#006BFF',
  ),
  subtasks: const [
    TaskSubtask(
      id: 'step',
      taskId: 'task',
      title: 'Vẽ luồng đăng ký',
      orderIndex: 3,
      estimatedMinutes: 25,
      isCompleted: false,
    ),
  ],
);

class FakeScheduleRepository extends ScheduleRepository {
  FakeScheduleRepository(SupabaseClient client)
    : super(client, InboxRepository(client));
  final events = <ScheduleEvent>[english];
  final requests = <Map<String, dynamic>>[];
  bool timeoutOnce = false, raceOnce = false;
  @override
  Future<List<ScheduleEvent>> list(DateTime date) async => [...events];
  @override
  Future<ScheduleSaveResult> save(Map<String, dynamic> request) async {
    requests.add(Map.of(request));
    if (timeoutOnce) {
      timeoutOnce = false;
      throw TimeoutException('lost response');
    }
    if (raceOnce) {
      raceOnce = false;
      events.add(
        ScheduleEvent(
          id: 'race',
          title: 'Lịch vừa thêm',
          start: at(18),
          end: at(19),
        ),
      );
      return ScheduleSaveResult({
        'conflicts': [
          {
            'id': 'race',
            'title': 'Lịch vừa thêm',
            'start_time': at(18).toUtc().toIso8601String(),
            'end_time': at(19).toUtc().toIso8601String(),
          },
        ],
      });
    }
    final start = DateTime.parse(request['p_start'] as String).toLocal();
    events.add(
      ScheduleEvent(
        id: request['p_id'] as String,
        title: 'Vẽ luồng đăng ký',
        start: start,
        end: start.add(Duration(minutes: request['p_minutes'] as int)),
      ),
    );
    return ScheduleSaveResult({'event_id': request['p_id']});
  }
}

void main() {
  late SupabaseClient client;
  late FakeScheduleRepository repo;
  setUp(() {
    client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    repo = FakeScheduleRepository(client);
  });
  tearDown(() => client.dispose());

  Future<void> open(
    WidgetTester tester, {
    int hour = 19,
    int minute = 10,
    double width = 390,
    bool calendar = false,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scheduleRepositoryProvider.overrideWithValue(repo),
          taskListProvider.overrideWith((ref) async => [task]),
          notificationListProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp(
          home: calendar
              ? CalendarDayPage(initialDay: at(0))
              : Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ScheduleTaskPage(
                            initialTaskId: 'task',
                            initialSubtaskId: 'step',
                            initialStart: at(hour, minute),
                          ),
                        ),
                      ),
                      child: const Text('Open'),
                    ),
                  ),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (!calendar) {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> conflict(WidgetTester tester) async {
    await tapVisible(tester, find.byKey(const ValueKey('add-to-calendar')));
    expect(find.byType(ScheduleConflictPage), findsOneWidget);
    expect(repo.requests, isEmpty);
  }

  testWidgets('Suggested time only changes preview; Add persists once', (
    tester,
  ) async {
    await open(tester);
    await conflict(tester);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('confirm-conflict-choice')),
    );
    expect(find.byType(ScheduleConflictPage), findsNothing);
    expect(repo.requests, isEmpty);
    expect(find.text('20:10'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('add-to-calendar')));
    expect(repo.requests, hasLength(1));
    expect(
      DateTime.parse(repo.requests.single['p_start'] as String).toLocal(),
      at(20, 10),
    );
    expect(repo.requests.single['p_allow_overlap'], false);
    expect(repo.events.first, same(english));
    expect(repo.events, hasLength(2));
    expect(
      find.textContaining('Đã thêm vào lịch: Vẽ luồng đăng ký'),
      findsOneWidget,
    );
    expect(find.textContaining('20:10–20:35'), findsOneWidget);
    expect(find.byType(ScheduleTaskPage), findsNothing);
  });
  testWidgets('Custom time returns to editable form without writes', (
    tester,
  ) async {
    await open(tester);
    await conflict(tester);
    await tapVisible(tester, find.text('Tự chọn giờ khác'));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('confirm-conflict-choice')),
    );
    expect(find.byType(ScheduleConflictPage), findsNothing);
    expect(repo.requests, isEmpty);
    expect(
      find.text('Chọn lại ngày hoặc giờ bắt đầu rồi xem trước.'),
      findsOneWidget,
    );
    await tapVisible(tester, find.byKey(const ValueKey('schedule-start')));
    expect(find.byType(TimePickerDialog), findsOneWidget);
  });
  testWidgets('Force adds new overlapping event and preserves English', (
    tester,
  ) async {
    await open(tester, width: 1440);
    await conflict(tester);
    await tapVisible(tester, find.text('Vẫn thêm vào giờ trùng'));
    expect(repo.requests.single['p_allow_overlap'], true);
    expect(repo.events.first.start, at(19));
    expect(repo.events.first.end, at(20));
    expect(repo.events.last.start, at(19, 10));
    expect(repo.events, hasLength(2));
    expect(tester.takeException(), isNull);
  });
  testWidgets('Retry keeps request ID and payload after uncertain save', (
    tester,
  ) async {
    repo.timeoutOnce = true;
    await open(tester, hour: 18, minute: 0, width: 768);
    await tapVisible(tester, find.byKey(const ValueKey('add-to-calendar')));
    expect(find.text('Thử lưu lại'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('add-to-calendar')));
    expect(repo.requests, hasLength(2));
    expect(repo.requests[0], repo.requests[1]);
    expect(repo.events, hasLength(2));
    expect(tester.takeException(), isNull);
  });
  testWidgets('New server conflict returns M26 before any successful write', (
    tester,
  ) async {
    repo.raceOnce = true;
    await open(tester, hour: 18, minute: 0);
    await tapVisible(tester, find.byKey(const ValueKey('add-to-calendar')));
    expect(find.byType(ScheduleConflictPage), findsOneWidget);
    expect(find.textContaining('Lịch vừa thêm'), findsWidgets);
    expect(
      repo.events,
      hasLength(2),
    ); // English + a concurrent event, no draft.
  });
  testWidgets('Calendar free slot opens preview without saving', (
    tester,
  ) async {
    await open(tester, calendar: true);
    await tapVisible(tester, find.text('Xếp việc vào đây').first);
    expect(find.byType(ScheduleTaskPage), findsOneWidget);
    expect(repo.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Calendar uses Chang date picker and weekly strip switches day', (
    tester,
  ) async {
    await open(tester, calendar: true);
    expect(find.text('Lịch ngày 08/10'), findsOneWidget);
    await tapVisible(tester, find.text('9'));
    expect(find.text('Lịch ngày 09/10'), findsOneWidget);
    await tapVisible(tester, find.text('09/10/2030'));
    expect(find.text('Chọn ngày xem lịch'), findsOneWidget);
    expect(find.byType(DatePickerDialog), findsNothing);
    await tapVisible(tester, find.text('Hủy'));
    expect(tester.takeException(), isNull);
  });
  testWidgets('Back confirmation protects unsaved schedule changes', (
    tester,
  ) async {
    await open(tester, hour: 18, minute: 0);
    await tapVisible(tester, find.byKey(const ValueKey('schedule-duration')));
    await tester.scrollUntilVisible(
      find.text('30 phút'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tapVisible(tester, find.text('30 phút'));
    await tapVisible(tester, find.byTooltip('Quay lại'));
    expect(find.text('Rời form xếp lịch?'), findsOneWidget);
    await tapVisible(tester, find.text('Ở lại'));
    expect(find.byType(ScheduleTaskPage), findsOneWidget);
    await tapVisible(tester, find.byTooltip('Quay lại'));
    await tapVisible(tester, find.text('Rời form'));
    expect(find.byType(ScheduleTaskPage), findsNothing);
    expect(repo.requests, isEmpty);
  });
  for (final width in [320.0, 390.0, 768.0, 1440.0]) {
    testWidgets('M25 and M26 render without overflow at width $width', (
      tester,
    ) async {
      await open(tester, width: width);
      expect(tester.takeException(), isNull);
      await conflict(tester);
      expect(
        find.textContaining('Trùng 25 phút với Tiếng Anh.'),
        findsOneWidget,
      );
      expect(find.text('Cách lịch Tiếng Anh 10 phút.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
