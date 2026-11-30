class ScheduleEvent {
  const ScheduleEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.taskId,
    this.subtaskId,
  });
  final String id, title;
  final DateTime start, end;
  final String? taskId, subtaskId;
  factory ScheduleEvent.fromJson(Map<String, dynamic> row) => ScheduleEvent(
    id: row['id'] as String,
    title: row['title'] as String,
    start: DateTime.parse(row['start_time'] as String).toLocal(),
    end: DateTime.parse(row['end_time'] as String).toLocal(),
    taskId: row['task_id'] as String?,
    subtaskId: row['subtask_id'] as String?,
  );
  bool overlaps(DateTime from, DateTime to) =>
      start.isBefore(to) && end.isAfter(from);
  int overlapMinutes(DateTime from, DateTime to) {
    if (!overlaps(from, to)) return 0;
    final a = start.isAfter(from) ? start : from;
    final b = end.isBefore(to) ? end : to;
    return (b.difference(a).inSeconds / 60).ceil();
  }
}

class ScheduleSlot {
  const ScheduleSlot(this.start, this.end);
  final DateTime start, end;
  int get minutes => end.difference(start).inMinutes;
}

class ScheduleSuggestion {
  const ScheduleSuggestion({
    required this.start,
    this.afterEvent,
    this.gapMinutes = 0,
  });
  final DateTime start;
  final ScheduleEvent? afterEvent;
  final int gapMinutes;
}

List<ScheduleSlot> freeScheduleSlots(
  List<ScheduleEvent> events,
  DateTime from,
  DateTime until,
) {
  final ordered = events.where((e) => e.overlaps(from, until)).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final result = <ScheduleSlot>[];
  var cursor = from;
  for (final event in ordered) {
    if (event.start.isAfter(cursor)) {
      result.add(ScheduleSlot(cursor, event.start));
    }
    if (event.end.isAfter(cursor)) cursor = event.end;
  }
  if (cursor.isBefore(until)) result.add(ScheduleSlot(cursor, until));
  return result;
}

/// Search the remaining day; touching boundaries are free, overlaps are not.
ScheduleSuggestion? findScheduleSuggestion(
  DateTime start,
  int minutes,
  List<ScheduleEvent> events, {
  int bufferMinutes = 10,
}) {
  final until = DateTime(start.year, start.month, start.day + 1);
  final ordered = [...events]
    ..sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.end.compareTo(b.end);
    });
  var candidate = start;
  ScheduleEvent? blocker;
  for (final event in ordered) {
    if (event.overlaps(candidate, candidate.add(Duration(minutes: minutes)))) {
      final next = event.end.add(Duration(minutes: bufferMinutes));
      if (next.isAfter(candidate)) {
        candidate = next;
        blocker = event;
      }
    }
  }
  if (candidate.add(Duration(minutes: minutes)).isAfter(until)) {
    return null;
  }
  return ScheduleSuggestion(
    start: candidate,
    afterEvent: blocker,
    gapMinutes: blocker == null
        ? 0
        : candidate.difference(blocker.end).inMinutes,
  );
}

DateTime? nextScheduleSlot(
  DateTime start,
  int minutes,
  List<ScheduleEvent> events, {
  int bufferMinutes = 10,
}) => findScheduleSuggestion(
  start,
  minutes,
  events,
  bufferMinutes: bufferMinutes,
)?.start;

String scheduleClock(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
String scheduleRange(DateTime start, DateTime end) =>
    '${scheduleClock(start)}–${scheduleClock(end)}${scheduleDay(start) != scheduleDay(end) ? ' (+1 ngày)' : ''}';
String scheduleShortDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';
String scheduleDate(DateTime date) => '${scheduleShortDate(date)}/${date.year}';
DateTime scheduleDay(DateTime date) =>
    DateTime(date.year, date.month, date.day);
