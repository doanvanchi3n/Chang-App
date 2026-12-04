import '../../calendar/domain/schedule_event.dart';
import 'assistant.dart';

List<AssistantDraftItem> reflowAssistantDraft(
  List<AssistantDraftItem> items,
  DateTime start,
) {
  var cursor = start;
  final result = <AssistantDraftItem>[];
  for (final item in items) {
    final end = cursor.add(Duration(minutes: item.minutes));
    result.add(item.copyWith(start: cursor, end: end));
    cursor = end;
  }
  return result;
}

String? validateAssistantDraft(
  AssistantPlanningRequest request,
  List<AssistantDraftItem> items, {
  List<ScheduleEvent> events = const [],
  bool checkSchedule = false,
}) {
  if (items.isEmpty ||
      items.length > 39 ||
      items.every((item) => item.isBreak)) {
    return 'Bản nháp cần có ít nhất một khung tự học (tối đa 39 khung).';
  }
  final selected = request.tasks.map((task) => task.taskId).toSet();
  final seen = <String>{};
  final selectedTasks = {for (final task in request.tasks) task.taskId: task};
  var previousEnd = request.start;
  for (final item in items) {
    if (item.isBreak
        ? item.taskId != null
        : !selected.contains(item.taskId) || !seen.add(item.taskId!)) {
      return 'Mỗi công việc đã chọn chỉ được xuất hiện một lần trong bản nháp.';
    }
    if (item.isBreak
        ? item.isAdHoc
        : selectedTasks[item.taskId]?.isAdHoc != item.isAdHoc) {
      return 'Kiểu hoạt động phải giữ nguyên như yêu cầu đã chọn.';
    }
    if (item.minutes < 1 ||
        item.minutes > (item.isBreak ? 120 : 1440) ||
        item.end.difference(item.start).inSeconds != item.minutes * 60 ||
        item.start.millisecondsSinceEpoch % 60000 != 0) {
      return 'Nhập số phút nguyên hợp lệ; mỗi khoảng nghỉ tối đa 120 phút.';
    }
    if (item.start.isBefore(previousEnd) || item.end.isAfter(request.end)) {
      return 'Các khung phải theo thứ tự, không trùng nhau và nằm trong khung giờ đã chọn.';
    }
    if (checkSchedule &&
        events.any((event) => event.overlaps(item.start, item.end))) {
      return 'Bản nháp đang trùng lịch đã có. Hãy chỉnh giờ hoặc thứ tự trước khi lưu.';
    }
    previousEnd = item.end;
  }
  return null;
}

class AssistantDataPreferences {
  const AssistantDataPreferences({
    this.selectedTasks = true,
    this.daySchedule = true,
    this.weeklyReview = false,
    this.revision = 0,
  });
  final bool selectedTasks, daySchedule, weeklyReview;
  final int revision;
  AssistantDataPreferences copyWith({
    bool? selectedTasks,
    bool? daySchedule,
    bool? weeklyReview,
  }) => AssistantDataPreferences(
    selectedTasks: selectedTasks ?? this.selectedTasks,
    daySchedule: daySchedule ?? this.daySchedule,
    weeklyReview: weeklyReview ?? this.weeklyReview,
    revision: revision,
  );
  Map<String, dynamic> toJson() => {
    'selected_tasks': selectedTasks,
    'day_schedule': daySchedule,
    'weekly_review': weeklyReview,
  };
  factory AssistantDataPreferences.fromJson(Map<String, dynamic> json) =>
      AssistantDataPreferences(
        selectedTasks: json['selected_tasks'] == true,
        daySchedule: json['day_schedule'] == true,
        weeklyReview: json['weekly_review'] == true,
        revision: json['revision'] as int? ?? 0,
      );
}

class AssistantActivity {
  const AssistantActivity({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.snapshot,
    this.proposalId,
  });
  final String id, kind;
  final String? proposalId;
  final DateTime createdAt;
  final Map<String, dynamic> snapshot;
  factory AssistantActivity.fromJson(Map<String, dynamic> json) =>
      AssistantActivity(
        id: json['id'] as String,
        kind: json['kind'] as String,
        proposalId: json['proposal_id'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        snapshot: Map<String, dynamic>.from(json['snapshot'] as Map? ?? {}),
      );
}
