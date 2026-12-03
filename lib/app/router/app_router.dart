import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/onboarding/presentation/pages/startup_page.dart';
import '../../features/notifications/presentation/notifications_page.dart';
import '../../features/tasks/presentation/task_detail_page.dart';
import '../../features/tasks/presentation/task_list_page.dart';
import '../../features/tasks/presentation/completed_tasks_page.dart';
import '../../features/projects/presentation/project_list_page.dart';
import '../../features/projects/presentation/create_project_page.dart';
import '../../features/projects/presentation/project_detail_page.dart';
import '../../features/calendar/presentation/calendar_day_page.dart';
import '../../features/calendar/presentation/schedule_task_page.dart';
import '../../features/progress/presentation/progress_page.dart';
import '../../features/goals/presentation/goal_form_page.dart';
import '../../features/goals/presentation/goal_detail_page.dart';
import '../../features/habits/presentation/habit_form_page.dart';
import '../../features/habits/presentation/habit_detail_page.dart';
import '../../features/statistics/presentation/statistics_page.dart';
import '../../features/statistics/presentation/weekly_review_page.dart';
import '../../features/assistant/presentation/assistant_page.dart';
import '../../features/assistant/presentation/assistant_activity_page.dart';
import '../../features/assistant/presentation/plan_preview_page.dart';
import '../../features/goals/presentation/goal_edit_page.dart';
import '../navigation.dart';
import '../../features/personal/presentation/profile_page.dart';
import '../../features/personal/presentation/experience_settings_page.dart';
import '../../features/personal/presentation/day_review_page.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    routes: [
      GoRoute(path: '/', builder: (context, state) => const StartupPage()),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfilePage(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const ExperienceSettingsPage(),
      ),
      GoRoute(
        path: '/day-review',
        builder: (context, state) => DayReviewPage(
          initialDay: DateTime.tryParse(
            state.uri.queryParameters['date'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/progress',
        builder: (context, state) =>
            state.uri.queryParameters['tab'] == 'statistics'
            ? StatisticsPage(
                initialWeek: DateTime.tryParse(
                  state.uri.queryParameters['week'] ?? '',
                ),
              )
            : ProgressPage(
                initialTab: state.uri.queryParameters['tab'] ?? 'goals',
              ),
      ),
      GoRoute(
        path: '/progress/review',
        builder: (context, state) => WeeklyReviewPage(
          initialWeek: DateTime.tryParse(
            state.uri.queryParameters['week'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/assistant',
        builder: (context, state) => AssistantPage(
          conversationId: state.uri.queryParameters['conversation'],
        ),
      ),
      GoRoute(
        path: '/assistant/activity',
        builder: (context, state) => const AssistantActivityPage(),
      ),
      GoRoute(
        path: '/assistant/plans/:id',
        builder: (context, state) =>
            AssistantPlanLoaderPage(proposalId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/goals/new',
        builder: (context, state) => const GoalFormPage(),
      ),
      GoRoute(
        path: '/goals/:id/edit',
        builder: (context, state) =>
            GoalEditPage(goalId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/goals/:id',
        builder: (context, state) =>
            GoalDetailPage(goalId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/habits/new',
        builder: (context, state) => const HabitFormPage(),
      ),
      GoRoute(
        path: '/habits/:id',
        builder: (context, state) =>
            HabitDetailPage(habitId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/calendar',
        builder: (context, state) => CalendarDayPage(
          initialDay: DateTime.tryParse(
            state.uri.queryParameters['date'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/calendar/schedule',
        builder: (context, state) => ScheduleTaskPage(
          initialStart: DateTime.tryParse(
            state.uri.queryParameters['start'] ?? '',
          ),
          initialTaskId: state.uri.queryParameters['task'],
          initialSubtaskId: state.uri.queryParameters['step'],
          initialDuration:
              int.tryParse(state.uri.queryParameters['duration'] ?? '') ?? 25,
        ),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsPage(),
      ),
      GoRoute(
        path: '/tasks',
        builder: (context, state) => const TaskListPage(),
      ),
      GoRoute(
        path: '/tasks/completed',
        builder: (context, state) => CompletedTasksPage(
          initialProjectId: state.uri.queryParameters['project'],
        ),
      ),
      GoRoute(
        path: '/projects',
        builder: (context, state) => const ProjectListPage(),
      ),
      GoRoute(
        path: '/projects/new',
        builder: (context, state) => const CreateProjectPage(),
      ),
      GoRoute(
        path: '/projects/:projectId',
        builder: (context, state) =>
            ProjectDetailPage(projectId: state.pathParameters['projectId']!),
      ),
      GoRoute(
        path: '/tasks/:taskId',
        builder: (context, state) =>
            TaskDetailPage(taskId: state.pathParameters['taskId']!),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
