import '../../../core/utils/study_date.dart';
import '../../calendar/domain/schedule_event.dart';

class AssistantException implements Exception {
  const AssistantException(this.code, this.message);
  final String code, message;
  @override
  String toString() => message;
}

class AssistantCancellation {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
  void throwIfCancelled() {
    if (_cancelled) {
      throw const AssistantException('CANCELLED', 'Đã hủy tạo bản nháp.');
    }
  }
}

class AssistantConversation {
  const AssistantConversation({
    required this.id,
    required this.title,
    required this.updatedAt,
  });
  final String id, title;
  final DateTime updatedAt;
  factory AssistantConversation.fromJson(Map<String, dynamic> json) =>
      AssistantConversation(
        id: json['id'] as String,
        title: json['title'] as String,
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );
}

class AssistantMessage {
  const AssistantMessage({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.text,
    required this.createdAt,
    this.planningIntent,
  });
  final String id, conversationId, role, text;
  final DateTime createdAt;
  final Map<String, dynamic>? planningIntent;
  factory AssistantMessage.fromJson(Map<String, dynamic> json) =>
      AssistantMessage(
        id: json['id'] as String,
        conversationId: json['conversation_id'] as String,
        role: json['role'] as String,
        text: json['content'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        planningIntent: json['planning_intent'] is Map
            ? Map<String, dynamic>.from(json['planning_intent'] as Map)
            : null,
      );
}

class AssistantThread {
  const AssistantThread(this.conversation, this.messages);
  final AssistantConversation conversation;
  final List<AssistantMessage> messages;
}

class AssistantTaskChoice {
  const AssistantTaskChoice({
    required this.id,
    required this.title,
    required this.minutes,
    this.projectName,
  });
  final String id, title;
  final int minutes;
  final String? projectName;
  factory AssistantTaskChoice.fromJson(Map<String, dynamic> json) =>
      AssistantTaskChoice(
        id: json['id'] as String,
        title: json['title'] as String,
        minutes: (json['estimated_minutes'] as int?) ?? 25,
        projectName: (json['projects'] as Map?)?['name'] as String?,
      );
}

class AssistantPlanningTask {
  const AssistantPlanningTask({
    required this.taskId,
    required this.title,
    required this.minutes,
    this.isAdHoc = false,
  });
  final String taskId, title;
  final int minutes;
  final bool isAdHoc;
  AssistantPlanningTask copyWith({int? minutes}) => AssistantPlanningTask(
    taskId: taskId,
    title: title,
    minutes: minutes ?? this.minutes,
    isAdHoc: isAdHoc,
  );
  Map<String, dynamic> toJson() => {
    'task_id': taskId,
    'title': title,
    'minutes': minutes,
    if (isAdHoc) 'is_ad_hoc': true,
  };
  factory AssistantPlanningTask.fromJson(Map<String, dynamic> json) =>
      AssistantPlanningTask(
        taskId: json['task_id'] as String,
        title: json['title'] as String,
        minutes: json['minutes'] as int,
        isAdHoc: json['is_ad_hoc'] == true,
      );
}

class AssistantPlanningRequest {
  const AssistantPlanningRequest({
    required this.day,
    required this.startMinute,
    required this.endMinute,
    required this.tasks,
    this.breakMinutes = 10,
    this.useSelectedTasks = true,
    this.useDaySchedule = true,
  });
  final DateTime day;
  final int startMinute, endMinute, breakMinutes;
  final List<AssistantPlanningTask> tasks;
  final bool useSelectedTasks, useDaySchedule;
  int get studyMinutes => tasks.fold(0, (total, task) => total + task.minutes);
  int get totalMinutes =>
      studyMinutes + (tasks.length > 1 ? (tasks.length - 1) * breakMinutes : 0);
  int get windowMinutes => endMinute - startMinute;
  DateTime get start =>
      studyMidnightUtc(day).add(Duration(minutes: startMinute));
  DateTime get end => studyMidnightUtc(day).add(Duration(minutes: endMinute));
  String? get validationError {
    if (!useSelectedTasks) {
      return 'Cho phép dùng công việc đã chọn để tạo bản nháp.';
    }
    if (startMinute < 0 || endMinute > 1440 || endMinute <= startMinute) {
      return 'Giờ kết thúc phải sau giờ bắt đầu trong cùng ngày.';
    }
    if (tasks.isEmpty || tasks.length > 20) {
      return 'Chọn từ 1 đến 20 công việc.';
    }
    if (tasks.map((task) => task.taskId).toSet().length != tasks.length) {
      return 'Mỗi công việc chỉ được chọn một lần.';
    }
    if (tasks.any((task) => task.minutes < 1 || task.minutes > 1440)) {
      return 'Thời lượng công việc phải từ 1 đến 1.440 phút.';
    }
    if (tasks.any(
      (task) => task.title.trim().isEmpty || task.title.runes.length > 200,
    )) {
      return 'Tên hoạt động cần có từ 1 đến 200 ký tự.';
    }
    if (breakMinutes < 0 || breakMinutes > 120) {
      return 'Thời gian nghỉ phải từ 0 đến 120 phút.';
    }
    if (totalMinutes > windowMinutes) {
      return 'Tổng $totalMinutes phút, vượt ${totalMinutes - windowMinutes} phút so với khung $windowMinutes phút. Giảm thời lượng hoặc mở rộng khung giờ trước khi tạo bản nháp.';
    }
    return null;
  }

  AssistantPlanningRequest copyWith({
    DateTime? day,
    int? startMinute,
    int? endMinute,
    List<AssistantPlanningTask>? tasks,
    int? breakMinutes,
    bool? useSelectedTasks,
    bool? useDaySchedule,
  }) => AssistantPlanningRequest(
    day: day ?? this.day,
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
    tasks: tasks ?? this.tasks,
    breakMinutes: breakMinutes ?? this.breakMinutes,
    useSelectedTasks: useSelectedTasks ?? this.useSelectedTasks,
    useDaySchedule: useDaySchedule ?? this.useDaySchedule,
  );
  Map<String, dynamic> toJson() => {
    'day': studyDateKey(day),
    'start_minute': startMinute,
    'end_minute': endMinute,
    'tasks': tasks.map((task) => task.toJson()).toList(),
    'break_minutes': breakMinutes,
    'use_selected_tasks': useSelectedTasks,
    'use_day_schedule': useDaySchedule,
    'keep_existing': true,
  };
  factory AssistantPlanningRequest.fromJson(Map<String, dynamic> json) =>
      AssistantPlanningRequest(
        day: DateTime.parse(json['day'] as String),
        startMinute: json['start_minute'] as int,
        endMinute: json['end_minute'] as int,
        tasks: (json['tasks'] as List)
            .map(
              (task) => AssistantPlanningTask.fromJson(
                Map<String, dynamic>.from(task as Map),
              ),
            )
            .toList(),
        breakMinutes: json['break_minutes'] as int? ?? 0,
        useSelectedTasks: json['use_selected_tasks'] == true,
        useDaySchedule: json['use_day_schedule'] == true,
      );
}

class AssistantDraftItem {
  const AssistantDraftItem({
    this.taskId,
    required this.title,
    required this.start,
    required this.end,
    this.isBreak = false,
    this.isAdHoc = false,
  });
  final String? taskId;
  final String title;
  final DateTime start, end;
  final bool isBreak;
  final bool isAdHoc;
  int get minutes => end.difference(start).inMinutes;
  AssistantDraftItem copyWith({DateTime? start, DateTime? end}) =>
      AssistantDraftItem(
        taskId: taskId,
        title: title,
        start: start ?? this.start,
        end: end ?? this.end,
        isBreak: isBreak,
        isAdHoc: isAdHoc,
      );
  Map<String, dynamic> toJson() => {
    'task_id': taskId,
    'title': title,
    'start_time': start.toUtc().toIso8601String(),
    'end_time': end.toUtc().toIso8601String(),
    'is_break': isBreak,
    if (isAdHoc) 'is_ad_hoc': true,
  };
  factory AssistantDraftItem.fromJson(Map<String, dynamic> json) =>
      AssistantDraftItem(
        taskId: json['task_id'] as String?,
        title: json['title'] as String,
        start: DateTime.parse(json['start_time'] as String),
        end: DateTime.parse(json['end_time'] as String),
        isBreak: json['is_break'] == true,
        isAdHoc: json['is_ad_hoc'] == true,
      );
}

class AssistantDraftProposal {
  const AssistantDraftProposal({
    required this.id,
    required this.request,
    required this.items,
    required this.createdAt,
    this.status = 'DRAFT',
    this.revision = 1,
    this.conversationId,
    this.dataSnapshot = const {},
    this.appliedAt,
    this.revertedAt,
  });
  final String id;
  final AssistantPlanningRequest request;
  final List<AssistantDraftItem> items;
  final DateTime createdAt;
  final String status;
  final int revision;
  final String? conversationId;
  final Map<String, dynamic> dataSnapshot;
  final DateTime? appliedAt, revertedAt;
  bool get isDraft => status == 'DRAFT';
  bool get isApplied => status == 'APPLIED';
  factory AssistantDraftProposal.fromJson(Map<String, dynamic> json) =>
      AssistantDraftProposal(
        id: json['id'] as String,
        request: AssistantPlanningRequest.fromJson(
          Map<String, dynamic>.from(json['planning_request'] as Map),
        ),
        items: (json['draft_items'] as List)
            .map(
              (item) => AssistantDraftItem.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList(),
        createdAt: DateTime.parse(json['created_at'] as String),
        status: json['status'] as String? ?? 'DRAFT',
        revision: json['revision'] as int? ?? 1,
        conversationId: json['conversation_id'] as String?,
        dataSnapshot: Map<String, dynamic>.from(
          json['data_snapshot'] as Map? ?? {},
        ),
        appliedAt: DateTime.tryParse(json['applied_at'] as String? ?? ''),
        revertedAt: DateTime.tryParse(json['reverted_at'] as String? ?? ''),
      );
}

/// Deterministic draft only: existing events are read and never mutated.
List<AssistantDraftItem> buildAssistantDraft(
  AssistantPlanningRequest request,
  List<ScheduleEvent> events,
) {
  final error = request.validationError;
  if (error != null) throw AssistantException('VALIDATION', error);
  final slots = freeScheduleSlots(
    request.useDaySchedule ? events : const [],
    request.start,
    request.end,
  );
  final result = <AssistantDraftItem>[];
  var cursor = request.start;
  void append(
    String title,
    int minutes, {
    String? taskId,
    bool isBreak = false,
    bool isAdHoc = false,
  }) {
    for (final slot in slots) {
      final from = cursor.isAfter(slot.start) ? cursor : slot.start;
      final until = from.add(Duration(minutes: minutes));
      if (!until.isAfter(slot.end)) {
        result.add(
          AssistantDraftItem(
            taskId: taskId,
            title: title,
            start: from,
            end: until,
            isBreak: isBreak,
            isAdHoc: isAdHoc,
          ),
        );
        cursor = until;
        return;
      }
    }
    throw const AssistantException(
      'INSUFFICIENT_TIME',
      'Không đủ khoảng trống cho thời lượng đã chọn. Hãy mở rộng khung giờ hoặc giảm thời lượng.',
    );
  }

  for (var i = 0; i < request.tasks.length; i++) {
    final task = request.tasks[i];
    append(
      task.title,
      task.minutes,
      taskId: task.taskId,
      isAdHoc: task.isAdHoc,
    );
    if (i < request.tasks.length - 1 && request.breakMinutes > 0) {
      append('Nghỉ giữa hai việc', request.breakMinutes, isBreak: true);
    }
  }
  return result;
}
