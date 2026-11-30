import '../../../core/utils/study_date.dart';

class StudyGoal {
  const StudyGoal({
    required this.id,
    required this.title,
    required this.target,
    required this.current,
    required this.unit,
    required this.startDate,
    required this.deadline,
    required this.updatedAt,
    this.projectId,
    this.projectName,
    this.reason = '',
    this.automatic = false,
    this.minimumMinutes = 25,
  });
  final String id, title, unit, reason;
  final String? projectId, projectName;
  final double target, current;
  final DateTime startDate, updatedAt;
  final DateTime? deadline;
  final bool automatic;
  final int minimumMinutes;
  int get percent => goalPercent(current, target);
  bool get completed => current >= target;
  factory StudyGoal.fromJson(Map<String, dynamic> row) => StudyGoal(
    id: row['id'] as String,
    title: row['title'] as String,
    target: (row['target_value'] as num).toDouble(),
    current: (row['current_value'] as num).toDouble(),
    unit: row['unit'] as String,
    startDate: DateTime.parse(row['start_date'] as String),
    deadline: row['deadline'] == null
        ? null
        : studyToday(DateTime.parse(row['deadline'] as String)),
    updatedAt: DateTime.parse(row['updated_at'] as String),
    projectId: row['project_id'] as String?,
    projectName: row['project_name'] as String?,
    reason: row['reason'] as String? ?? '',
    automatic: row['measurement'] == 'FOCUS_SESSIONS',
    minimumMinutes: row['minimum_session_minutes'] as int? ?? 25,
  );
}

class GoalProgressLog {
  const GoalProgressLog({
    required this.id,
    required this.delta,
    required this.valueAfter,
    required this.date,
    required this.loggedAt,
    this.note = '',
    this.automatic = false,
  });
  final String id, note;
  final double delta, valueAfter;
  final DateTime date, loggedAt;
  final bool automatic;
  factory GoalProgressLog.fromJson(Map<String, dynamic> row) => GoalProgressLog(
    id: row['id'] as String,
    delta: (row['delta_value'] as num).toDouble(),
    valueAfter: (row['value_after'] as num).toDouble(),
    date: DateTime.parse(row['recorded_on'] as String),
    loggedAt: DateTime.parse(row['logged_at'] as String),
    note: row['note'] as String? ?? '',
  );
}

class GoalDetail {
  const GoalDetail(this.goal, this.logs);
  final StudyGoal goal;
  final List<GoalProgressLog> logs;
}
