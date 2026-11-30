import 'package:chang_app/app/widgets/main_navigation.dart';
import 'package:chang_app/features/calendar/data/schedule_repository.dart';
import 'package:chang_app/features/calendar/domain/schedule_event.dart';
import 'package:chang_app/features/calendar/presentation/calendar_day_page.dart';
import 'package:chang_app/features/home/data/dashboard_provider.dart';
import 'package:chang_app/features/home/presentation/pages/home_page.dart';
import 'package:chang_app/features/home/presentation/widgets/dashboard_sections.dart';
import 'package:chang_app/features/notifications/data/notification_repository.dart';
import 'package:chang_app/features/notifications/domain/app_notification.dart';
import 'package:chang_app/features/notifications/presentation/notifications_page.dart';
import 'package:chang_app/features/notifications/presentation/notification_bell.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

DashboardData _sampleDashboard() => DashboardData(
  name: 'Chiến',
  tasks: [
    DashboardTask.fromJson({
      'id': 'task-1',
      'title': 'Phác thảo luồng đăng ký',
      'estimated_minutes': 25,
      'projects': {'name': 'UI/UX'},
      'due_date': '2026-11-27T10:00:00Z',
      'subtasks': [
        {'is_completed': true},
        {'is_completed': true},
        {'is_completed': false},
        {'is_completed': false},
        {'is_completed': false},
      ],
    }),
  ],
  todayCount: 3,
  todayDone: 1,
  inboxCount: 2,
  overdueCount: 0,
  nextEvent: DashboardEvent.fromJson({
    'title': 'Tiếng Anh',
    'start_time': '2026-11-26T12:00:00Z',
    'end_time': '2026-11-26T13:00:00Z',
  }),
  weekSeconds: 4500,
  weekTargetMinutes: 420,
  completedSessions: 3,
);

class _FakeScheduleRepository extends ScheduleRepository {
  _FakeScheduleRepository(SupabaseClient client)
    : super(client, InboxRepository(client));

  @override
  Future<List<ScheduleEvent>> list(DateTime date) async => [
    ScheduleEvent(
      id: 'e1',
      title: 'Tiếng Anh',
      start: DateTime(2026, 11, 26, 19),
      end: DateTime(2026, 11, 26, 20),
    ),
  ];
}

void main() {
  late SupabaseClient client;
  setUp(
    () => client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    ),
  );
  tearDown(() => client.dispose());

  Future<void> pumpHome(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scheduleRepositoryProvider.overrideWithValue(
            _FakeScheduleRepository(client),
          ),
          dashboardProvider.overrideWith((ref) async => _sampleDashboard()),
          notificationListProvider.overrideWith(
            (ref) async => [
              AppNotification(
                id: 'n1',
                title: 'Sẵn sàng học cùng Chặng',
                body: 'Một chặng học mới.',
                kind: NotificationKind.system,
                isRead: false,
                createdAt: DateTime(2026, 11, 27),
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'W05 (Desktop 1920x1080) hiển thị top bar web, 2 cột và ẩn thanh bottom nav mobile',
    (tester) async {
      await pumpHome(tester, const Size(1920, 1080));

      expect(find.byKey(const ValueKey('desktop-top-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-desktop-layout')), findsOneWidget);
      expect(find.byType(DashboardWeek), findsOneWidget);
      expect(find.byType(MainNavigation), findsNothing);
      expect(find.text('Chào Chiến, đi từng chặng nhé.'), findsOneWidget);
      expect(find.text('Việc ưu tiên'), findsOneWidget);
      expect(find.text('Chi tiết và tập trung'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Nút tập trung mở luồng focus của công việc', (tester) async {
    String? focusedTaskId;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardPriorities(
            data: _sampleDashboard(),
            onCreate: () {},
            onTask: (_) {},
            onFocusTask: (taskId) => focusedTaskId = taskId,
            onPlan: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.text('Chi tiết và tập trung'));

    expect(focusedTaskId, 'task-1');
  });

  testWidgets(
    'M05 (Mobile 390x844) hiển thị 1 cột mobile kèm thanh MainNavigation dưới đáy',
    (tester) async {
      await pumpHome(tester, const Size(390, 844));

      expect(find.byKey(const ValueKey('home-mobile-layout')), findsOneWidget);
      expect(find.byType(MainNavigation), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop-top-bar')), findsNothing);
      expect(find.byKey(const ValueKey('home-desktop-layout')), findsNothing);
      expect(find.text('Việc ưu tiên'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [390.0, 840.0, 1920.0]) {
    testWidgets('Chuông thông báo mở danh sách ở chiều rộng $width', (
      tester,
    ) async {
      await pumpHome(tester, Size(width, 1080));
      expect(
        find.descendant(
          of: find.byType(NotificationBell),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Thông báo'));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsPage), findsOneWidget);
      expect(find.text('Sẵn sàng học cùng Chặng'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Chạm thẻ lịch gần nhất trên Home mở trang Lịch ngày', (
    tester,
  ) async {
    await pumpHome(tester, const Size(390, 844));
    await tester.tap(find.text('LỊCH GẦN NHẤT'));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDayPage), findsOneWidget);
    expect(find.text('Lịch học tập'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
