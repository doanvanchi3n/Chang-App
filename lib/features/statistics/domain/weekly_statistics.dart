import '../../../core/utils/study_date.dart';

class FocusRecord {
  const FocusRecord({
    required this.id,
    required this.endedAt,
    required this.startedAt,
    required this.seconds,
    this.projectId,
    this.projectName,
  });
  final String id;
  final DateTime startedAt, endedAt;
  final int seconds;
  final String? projectId, projectName;

  factory FocusRecord.fromJson(Map<String, dynamic> row) {
    final task = row['tasks'] as Map<String, dynamic>?;
    final project = task?['projects'] as Map<String, dynamic>?;
    return FocusRecord(
      id: row['id'] as String,
      startedAt: DateTime.parse(row['started_at'] as String),
      endedAt: DateTime.parse(row['ended_at'] as String),
      seconds: (row['actual_duration_seconds'] as num).toInt(),
      projectId: project?['id'] as String?,
      projectName: project?['name'] as String?,
    );
  }
}

class DailyFocus {
  const DailyFocus(this.day, this.seconds);
  final DateTime day;
  final int seconds;
}

class ProjectFocus {
  const ProjectFocus(this.id, this.name, this.seconds);
  final String? id;
  final String name;
  final int seconds;
}

/// A terminal session belongs to the Vietnam calendar day on which it ended.
/// Only the recorded actual duration is summed; wall time includes pauses.
class WeeklyStatistics {
  const WeeklyStatistics({
    required this.weekStart,
    required this.asOf,
    required this.focusSeconds,
    required this.qualifyingSessions,
    required this.completedTasks,
    required this.daily,
    required this.projects,
    this.bestStartHour,
  });
  final DateTime weekStart, asOf;
  final int focusSeconds, qualifyingSessions, completedTasks;
  final List<DailyFocus> daily;
  final List<ProjectFocus> projects;
  final int? bestStartHour;
  DateTime get weekEnd => studyNextDay(weekStart, 6);
  bool get currentWeek => studyWeek(studyToday(asOf)) == weekStart;
  bool get futureWeek => weekStart.isAfter(studyToday(asOf));
  bool get empty => focusSeconds == 0 && completedTasks == 0;

  factory WeeklyStatistics.aggregate({
    required DateTime week,
    required DateTime now,
    required List<FocusRecord> sessions,
    required List<DateTime> taskCompletions,
  }) {
    final start = studyWeek(week);
    final endUtc = studyMidnightUtc(studyNextDay(start, 7));
    final startUtc = studyMidnightUtc(start);
    final cutoff = now.toUtc().isBefore(endUtc) ? now.toUtc() : endUtc;
    final daily = <DateTime, int>{};
    for (var i = 0; i < 7; i++) {
      final day = studyNextDay(start, i);
      if (!day.isAfter(studyToday(now))) daily[day] = 0;
    }
    final projects = <String?, ProjectFocus>{};
    final hours = <int, int>{};
    var total = 0, qualifying = 0;
    for (final session in sessions) {
      if (session.seconds <= 0 ||
          session.endedAt.isBefore(startUtc) ||
          !session.endedAt.isBefore(endUtc) ||
          session.endedAt.isAfter(cutoff)) {
        continue;
      }
      total += session.seconds;
      if (session.seconds >= 25 * 60) qualifying++;
      final day = studyToday(session.endedAt);
      daily.update(
        day,
        (value) => value + session.seconds,
        ifAbsent: () => session.seconds,
      );
      final previous = projects[session.projectId];
      projects[session.projectId] = ProjectFocus(
        session.projectId,
        session.projectName ?? 'Chưa gắn dự án',
        (previous?.seconds ?? 0) + session.seconds,
      );
      final hour = session.startedAt.toUtc().add(const Duration(hours: 7)).hour;
      hours.update(
        hour,
        (value) => value + session.seconds,
        ifAbsent: () => session.seconds,
      );
    }
    final byProject = projects.values.toList()
      ..sort((a, b) {
        final comparison = b.seconds.compareTo(a.seconds);
        return comparison == 0 ? a.name.compareTo(b.name) : comparison;
      });
    final byHour = hours.entries.toList()
      ..sort((a, b) {
        final comparison = b.value.compareTo(a.value);
        return comparison == 0 ? a.key.compareTo(b.key) : comparison;
      });
    return WeeklyStatistics(
      weekStart: start,
      asOf: now,
      focusSeconds: total,
      qualifyingSessions: qualifying,
      completedTasks: taskCompletions
          .where(
            (date) =>
                !date.isBefore(startUtc) &&
                date.isBefore(endUtc) &&
                !date.isAfter(cutoff),
          )
          .length,
      daily: daily.entries
          .map((entry) => DailyFocus(entry.key, entry.value))
          .toList(),
      projects: byProject,
      bestStartHour: byHour.isEmpty ? null : byHour.first.key,
    );
  }
}

class WeeklyReview {
  const WeeklyReview({
    required this.weekStart,
    required this.helped,
    required this.difficulty,
    required this.nextStep,
    required this.revision,
    required this.updatedAt,
  });
  final DateTime weekStart, updatedAt;
  final List<String> helped;
  final String difficulty, nextStep;
  final int revision;
  factory WeeklyReview.fromJson(Map<String, dynamic> row) => WeeklyReview(
    weekStart: DateTime.parse(row['week_start'] as String),
    helped: List<String>.from(row['helped'] as List),
    difficulty: row['difficulty'] as String,
    nextStep: row['next_step'] as String,
    revision: (row['revision'] as num).toInt(),
    updatedAt: DateTime.parse(row['updated_at'] as String),
  );
}

const reviewFactors = <String, String>{
  'SMALL_STEPS': 'Chia nhỏ công việc',
  'QUIET': 'Tắt thông báo',
  'ON_TIME': 'Học đúng giờ',
  'OTHER': 'Khác',
};
