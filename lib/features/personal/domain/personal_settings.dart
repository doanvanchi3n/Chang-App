const studyPriorities = <String, String>{
  'organize': 'Sắp xếp bài tập',
  'routine': 'Duy trì tự học',
  'exams': 'Chuẩn bị ôn thi',
  'progress': 'Theo dõi tiến độ',
};
const studyRoles = <String, String>{
  'student': 'Sinh viên',
  'school': 'Học sinh',
  'self': 'Tự học',
  'other': 'Khác',
};
String minuteLabel(int value) =>
    '${(value ~/ 60).toString().padLeft(2, '0')}:${(value % 60).toString().padLeft(2, '0')}';

class StudyWindow {
  const StudyWindow(this.start, this.end);
  final int start, end;
  Map<String, dynamic> toJson() => {'start': start, 'end': end};
  factory StudyWindow.fromJson(Map<String, dynamic> json) =>
      StudyWindow(json['start'] as int, json['end'] as int);
}

class StudySetup {
  const StudySetup({
    this.priorities = const [],
    this.weekdays = const [1, 3, 5],
    this.windows = const [StudyWindow(1200, 1260)],
    this.focusMinutes = 25,
    this.breakMinutes = 5,
  });
  final List<String> priorities;
  final List<int> weekdays;
  final List<StudyWindow> windows;
  final int focusMinutes, breakMinutes;
  String? get validationError {
    if (priorities.toSet().length != priorities.length ||
        priorities.any((p) => !studyPriorities.containsKey(p))) {
      return 'Chọn các ưu tiên trong danh sách.';
    }
    if (weekdays.isEmpty ||
        weekdays.toSet().length != weekdays.length ||
        weekdays.any((d) => d < 1 || d > 7)) {
      return 'Chọn ít nhất một ngày ưu tiên.';
    }
    if (![15, 25, 45].contains(focusMinutes) ||
        ![0, 5, 10, 15].contains(breakMinutes)) {
      return 'Chọn thời lượng phiên và thời gian nghỉ hợp lệ.';
    }
    if (windows.isEmpty || windows.length > 4) {
      return 'Chọn từ 1 đến 4 khung giờ ưu tiên.';
    }
    final ordered = [...windows]..sort((a, b) => a.start.compareTo(b.start));
    var end = 0;
    for (final window in ordered) {
      if (window.start < end ||
          window.start < 0 ||
          window.end > 1440 ||
          window.end <= window.start) {
        return 'Giờ kết thúc phải sau giờ bắt đầu; các khung không được trùng nhau.';
      }
      end = window.end;
    }
    return null;
  }

  StudySetup copyWith({
    List<String>? priorities,
    List<int>? weekdays,
    List<StudyWindow>? windows,
    int? focusMinutes,
    int? breakMinutes,
  }) => StudySetup(
    priorities: priorities ?? this.priorities,
    weekdays: weekdays ?? this.weekdays,
    windows: windows ?? this.windows,
    focusMinutes: focusMinutes ?? this.focusMinutes,
    breakMinutes: breakMinutes ?? this.breakMinutes,
  );
  Map<String, dynamic> toJson() => {
    'priorities': priorities,
    'weekdays': weekdays,
    'windows': windows.map((w) => w.toJson()).toList(),
    'focus_minutes': focusMinutes,
    'break_minutes': breakMinutes,
  };
  factory StudySetup.fromJson(Map<String, dynamic> json) => StudySetup(
    priorities: List<String>.from(json['priorities'] as List? ?? []),
    weekdays: List<int>.from(json['weekdays'] as List? ?? [1, 3, 5]),
    windows:
        (json['windows'] as List? ??
                [
                  {'start': 1200, 'end': 1260},
                ])
            .map(
              (w) => StudyWindow.fromJson(Map<String, dynamic>.from(w as Map)),
            )
            .toList(),
    focusMinutes: json['focus_minutes'] as int? ?? 25,
    breakMinutes: json['break_minutes'] as int? ?? 5,
  );
}

class ExperienceSettings {
  const ExperienceSettings({
    this.scheduleReminders = true,
    this.taskReminders = true,
    this.learningSuggestions = false,
    this.quietEnabled = false,
    this.quietStart = 1320,
    this.quietEnd = 420,
    this.showCompanion = true,
    this.reducedMotion = false,
    this.interactionSounds = false,
  });
  final bool scheduleReminders,
      taskReminders,
      learningSuggestions,
      quietEnabled,
      showCompanion,
      reducedMotion,
      interactionSounds;
  final int quietStart, quietEnd;
  bool isQuietAt(DateTime instant) {
    if (!quietEnabled) return false;
    final date = instant.toUtc().add(const Duration(hours: 7));
    final minute = date.hour * 60 + date.minute;
    return quietStart < quietEnd
        ? minute >= quietStart && minute < quietEnd
        : minute >= quietStart || minute < quietEnd;
  }

  String? get validationError =>
      quietStart < 0 ||
          quietStart >= 1440 ||
          quietEnd < 0 ||
          quietEnd >= 1440 ||
          (quietEnabled && quietStart == quietEnd)
      ? 'Giờ bắt đầu và kết thúc yên tĩnh phải khác nhau.'
      : null;
  Map<String, dynamic> toJson() => {
    'schedule_reminders': scheduleReminders,
    'task_reminders': taskReminders,
    'learning_suggestions': learningSuggestions,
    'quiet_enabled': quietEnabled,
    'quiet_start': quietStart,
    'quiet_end': quietEnd,
    'show_companion': showCompanion,
    'reduced_motion': reducedMotion,
    'interaction_sounds': interactionSounds,
  };
  ExperienceSettings change(String key, Object value) =>
      ExperienceSettings.fromJson({...toJson(), key: value});
  factory ExperienceSettings.fromJson(Map<String, dynamic> json) =>
      ExperienceSettings(
        scheduleReminders: json['schedule_reminders'] as bool? ?? true,
        taskReminders: json['task_reminders'] as bool? ?? true,
        learningSuggestions: json['learning_suggestions'] as bool? ?? false,
        quietEnabled: json['quiet_enabled'] as bool? ?? false,
        quietStart: json['quiet_start'] as int? ?? 1320,
        quietEnd: json['quiet_end'] as int? ?? 420,
        showCompanion: json['show_companion'] as bool? ?? true,
        reducedMotion: json['reduced_motion'] as bool? ?? false,
        interactionSounds: json['interaction_sounds'] as bool? ?? false,
      );
}

class PersonalSettings {
  const PersonalSettings({
    this.name = 'Bạn',
    this.role = 'student',
    this.area = '',
    this.avatar,
    this.setup = const StudySetup(),
    this.experience = const ExperienceSettings(),
    this.studyRevision = 0,
    this.experienceRevision = 0,
  });
  final String name, role, area;
  final String? avatar;
  final StudySetup setup;
  final ExperienceSettings experience;
  final int studyRevision, experienceRevision;
  PersonalSettings copyWith({
    String? name,
    String? role,
    String? area,
    String? avatar,
    bool clearAvatar = false,
    StudySetup? setup,
    ExperienceSettings? experience,
  }) => PersonalSettings(
    name: name ?? this.name,
    role: role ?? this.role,
    area: area ?? this.area,
    avatar: clearAvatar ? null : avatar ?? this.avatar,
    setup: setup ?? this.setup,
    experience: experience ?? this.experience,
    studyRevision: studyRevision,
    experienceRevision: experienceRevision,
  );
  Map<String, dynamic> toJson() => {
    'name': name,
    'role': role,
    'area': area,
    'avatar': avatar,
    'setup': setup.toJson(),
    'experience': experience.toJson(),
    'study_revision': studyRevision,
    'experience_revision': experienceRevision,
  };
  factory PersonalSettings.fromJson(Map<String, dynamic> json) =>
      PersonalSettings(
        name: json['name'] as String? ?? 'Bạn',
        role: json['role'] as String? ?? 'student',
        area: json['area'] as String? ?? '',
        avatar: json['avatar'] as String?,
        setup: StudySetup.fromJson(
          Map<String, dynamic>.from(json['setup'] as Map? ?? {}),
        ),
        experience: ExperienceSettings.fromJson(
          Map<String, dynamic>.from(json['experience'] as Map? ?? {}),
        ),
        studyRevision: json['study_revision'] as int? ?? 0,
        experienceRevision: json['experience_revision'] as int? ?? 0,
      );
}

class DayReviewTask {
  DayReviewTask.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      title = row['title'] as String,
      project = (row['projects'] as Map?)?['name'] as String?,
      minutes = row['estimated_minutes'] as int? ?? 25,
      updatedAt = row['updated_at'] as String;
  final String id, title, updatedAt;
  final String? project;
  final int minutes;
}
