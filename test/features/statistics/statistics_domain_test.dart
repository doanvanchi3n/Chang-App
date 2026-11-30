import 'package:chang_app/core/utils/study_date.dart';
import 'package:chang_app/features/statistics/domain/weekly_statistics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Statistics use actual seconds, day cutoff and independent task completions', () {
    final monday = DateTime(2030, 10, 7);
    final now = DateTime.utc(2030, 10, 9, 12);
    FocusRecord session(
      String id,
      DateTime ended,
      int seconds, {
      String? project,
    }) => FocusRecord(
      id: id,
      endedAt: ended,
      startedAt: ended.subtract(const Duration(hours: 2)),
      seconds: seconds,
      projectId: project,
      projectName: project == null ? null : 'TOEIC',
    );
    final result = WeeklyStatistics.aggregate(
      week: monday,
      now: now,
      sessions: [
        session('one', DateTime.utc(2030, 10, 7, 10), 1500, project: 'p'),
        session('two', DateTime.utc(2030, 10, 8, 17, 1), 61),
        session('future', now.add(const Duration(seconds: 1)), 1500),
        session(
          'old',
          studyMidnightUtc(monday).subtract(const Duration(seconds: 1)),
          1500,
        ),
      ],
      taskCompletions: [now, now, now.add(const Duration(days: 1))],
    );
    expect(result.focusSeconds, 1561);
    expect(result.qualifyingSessions, 1);
    expect(result.completedTasks, 2);
    expect(result.daily.length, 3);
    expect(result.daily.last.seconds, 61);
    expect(result.projects.first.name, 'TOEIC');
    expect(result.projects.last.name, 'Chưa gắn dự án');
  });
  test(
    'Future weeks have no fake zero days; historical weeks contain all seven',
    () {
      final now = DateTime.utc(2030, 10, 9);
      final future = WeeklyStatistics.aggregate(
        week: DateTime(2030, 10, 14),
        now: now,
        sessions: [],
        taskCompletions: [],
      );
      expect(future.futureWeek, true);
      expect(future.daily, isEmpty);
      final past = WeeklyStatistics.aggregate(
        week: DateTime(2030, 9, 30),
        now: now,
        sessions: [],
        taskCompletions: [],
      );
      expect(past.daily.length, 7);
      expect(past.bestStartHour, isNull);
    },
  );
}
