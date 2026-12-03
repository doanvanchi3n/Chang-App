import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/study_date.dart';
import '../../../data/remote/supabase_client_provider.dart';
import '../../tasks/data/inbox_repository.dart';
import '../../tasks/presentation/inbox_provider.dart';
import '../domain/personal_settings.dart';

final personalRepositoryProvider = Provider(
  (ref) => PersonalRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(inboxRepositoryProvider),
  ),
);
final personalSettingsProvider = FutureProvider.autoDispose<PersonalSettings>(
  (ref) => ref.watch(personalRepositoryProvider).load(),
  retry: (_, _) => null,
);
final dayReviewTasksProvider = FutureProvider.autoDispose
    .family<List<DayReviewTask>, DateTime>(
      (ref, day) => ref.watch(personalRepositoryProvider).reviewTasks(day),
      retry: (_, _) => null,
    );

class PersonalRepository {
  PersonalRepository(this.client, this.inbox);
  final SupabaseClient client;
  final InboxRepository inbox;
  Future<PersonalSettings> load() async {
    await inbox.ensureUserId();
    final value = await client
        .rpc('read_personal_settings')
        .timeout(const Duration(seconds: 15));
    return PersonalSettings.fromJson(Map<String, dynamic>.from(value as Map));
  }

  Future<PersonalSettings> saveProfile(
    String requestId,
    PersonalSettings value, {
    bool finishSetup = false,
  }) async {
    if (value.name.trim().isEmpty ||
        value.name.runes.length > 80 ||
        value.area.runes.length > 120 ||
        !studyRoles.containsKey(value.role)) {
      throw ArgumentError(
        'Kiểm tra tên hiển thị (1–80 ký tự), vai trò và lĩnh vực học.',
      );
    }
    final error = value.setup.validationError;
    if (error != null) throw ArgumentError(error);
    await inbox.ensureUserId();
    final data = await client
        .rpc(
          'save_personal_settings',
          params: {
            'p_request': requestId,
            'p_expected': value.studyRevision,
            'p_kind': 'study',
            'p_payload': {
              'name': value.name.trim(),
              'role': value.role,
              'area': value.area.trim(),
              'avatar': value.avatar,
              'setup': value.setup.toJson(),
              'finished': finishSetup,
            },
          },
        )
        .timeout(const Duration(seconds: 20));
    return PersonalSettings.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<PersonalSettings> saveExperience(
    String requestId,
    PersonalSettings value,
  ) async {
    final error = value.experience.validationError;
    if (error != null) throw ArgumentError(error);
    await inbox.ensureUserId();
    final data = await client
        .rpc(
          'save_personal_settings',
          params: {
            'p_request': requestId,
            'p_expected': value.experienceRevision,
            'p_kind': 'experience',
            'p_payload': value.experience.toJson(),
          },
        )
        .timeout(const Duration(seconds: 20));
    return PersonalSettings.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<List<DayReviewTask>> reviewTasks(DateTime day) async {
    final user = await inbox.ensureUserId();
    final result = <DayReviewTask>[];
    for (var offset = 0; ; offset += 100) {
      final rows = await client
          .from('tasks')
          .select('id,title,estimated_minutes,updated_at,projects(name)')
          .eq('user_id', user)
          .eq('scheduled_date', studyDateKey(day))
          .eq('is_archived', false)
          .inFilter('status', ['TODO', 'IN_PROGRESS'])
          .order('created_at')
          .order('id')
          .range(offset, offset + 99)
          .timeout(const Duration(seconds: 15));
      result.addAll(rows.map(DayReviewTask.fromJson));
      if (rows.length < 100) return result;
    }
  }

  Future<void> saveReview(
    String requestId,
    DateTime day,
    List<DayReviewTask> tasks,
    Map<String, String> choices,
  ) async {
    await inbox.ensureUserId();
    await client
        .rpc(
          'save_day_review_checked',
          params: {
            'p_request': requestId,
            'p_day': studyDateKey(day),
            'p_tasks': [
              for (final task in tasks)
                {
                  'id': task.id,
                  'updated_at': task.updatedAt,
                  'action': choices[task.id] ?? 'keep',
                },
            ],
          },
        )
        .timeout(const Duration(seconds: 20));
  }
}

String personalError(Object error) {
  if (error is ArgumentError) return error.message.toString();
  if (error is PostgrestException) {
    if (error.code == '40001') {
      return 'Dữ liệu đã thay đổi ở nơi khác. Các lựa chọn đang giữ nguyên; tải lại trước khi lưu tiếp.';
    }
    if (error.code == '22023') {
      return 'Kiểm tra ngày, giờ, thời lượng và thông tin đã nhập.';
    }
    if (error.code == '42501') {
      return 'Bạn không còn quyền truy cập dữ liệu này.';
    }
  }
  return 'Chưa lưu hoặc tải được dữ liệu. Kiểm tra kết nối rồi thử lại; thông tin đang nhập vẫn được giữ.';
}
