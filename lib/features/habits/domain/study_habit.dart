import '../../../core/utils/study_date.dart';

enum HabitDayState { completed, today, missed, rest, future, beforeStart }

class HabitSchedule {
  const HabitSchedule(this.from, this.days);
  final DateTime from;
  final List<int> days;
  factory HabitSchedule.fromJson(Map<String, dynamic> row) => HabitSchedule(
    DateTime.parse(row['effective_from'] as String),
    (row['repeat_days'] as List).cast<int>(),
  );
}

class HabitLog {
  const HabitLog(this.id, this.date, this.loggedAt);
  final String id;
  final DateTime date, loggedAt;
  factory HabitLog.fromJson(Map<String, dynamic> row) => HabitLog(
    row['id'] as String,
    DateTime.parse(row['log_date'] as String),
    DateTime.parse(row['logged_at'] as String),
  );
}

class StudyHabit {
  StudyHabit({
    required this.id,
    required this.title,
    required this.startDate,
    required this.days,
    required this.minutes,
    required this.updatedAt,
    this.reminder,
    this.goalId,
    this.logs = const [],
    List<HabitSchedule> schedules = const [],
  }) : schedules = [...schedules]..sort((a, b) => a.from.compareTo(b.from));
  final String id, title;
  final String? reminder, goalId;
  final DateTime startDate, updatedAt;
  final int minutes;
  final List<int> days;
  final List<HabitLog> logs;
  final List<HabitSchedule> schedules;
  bool doneOn(DateTime day) =>
      logs.any((log) => studyDay(log.date) == studyDay(day));
  bool scheduledOn(DateTime day) {
    if (studyDay(day).isBefore(startDate)) return false;
    final versions = schedules.where(
      (version) => !version.from.isAfter(studyDay(day)),
    );
    return (versions.isEmpty ? days : versions.last.days).contains(day.weekday);
  }

  HabitDayState stateOn(DateTime day, DateTime today) {
    day = studyDay(day);
    if (day.isBefore(startDate)) return HabitDayState.beforeStart;
    if (doneOn(day)) return HabitDayState.completed;
    if (!scheduledOn(day)) return HabitDayState.rest;
    if (day.isAfter(studyDay(today))) return HabitDayState.future;
    return day == studyDay(today) ? HabitDayState.today : HabitDayState.missed;
  }

  ({int current, int longest}) streaks(DateTime today) {
    final done = logs.map((l) => studyDateKey(l.date)).toSet();
    var run = 0, longest = 0;
    for (
      var day = startDate;
      !day.isAfter(studyDay(today));
      day = studyNextDay(day)
    ) {
      if (done.contains(studyDateKey(day))) {
        run++;
        if (run > longest) longest = run;
      } else if (scheduledOn(day) && day != studyDay(today)) {
        run = 0;
      }
    }
    return (current: run, longest: longest);
  }

  double adherence(DateTime month, DateTime today) {
    var count = 0, done = 0;
    for (
      var day = DateTime(month.year, month.month);
      day.month == month.month && !day.isAfter(today);
      day = studyNextDay(day)
    ) {
      if (scheduledOn(day) || doneOn(day)) {
        count++;
        if (doneOn(day)) done++;
      }
    }
    return count == 0 ? 0 : done / count;
  }

  factory StudyHabit.fromJson(
    Map<String, dynamic> row, {
    List<HabitLog> logs = const [],
    List<HabitSchedule> schedules = const [],
  }) => StudyHabit(
    id: row['id'] as String,
    title: row['title'] as String,
    startDate: DateTime.parse(row['start_date'] as String),
    days: (row['repeat_days'] as List).cast<int>(),
    minutes: row['duration_minutes'] as int,
    reminder: (row['reminder_time'] as String?)?.substring(0, 5),
    goalId: row['linked_goal_id'] as String?,
    updatedAt: DateTime.parse(row['updated_at'] as String),
    logs: logs,
    schedules: schedules,
  );
}
