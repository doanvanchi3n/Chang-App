import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/plan_lifecycle_repository.dart';
import '../domain/assistant.dart';
import '../domain/plan_lifecycle.dart';
import 'plan_preview_page.dart';
import 'widgets/assistant_surface.dart';
import 'widgets/plan_widgets.dart';

class AssistantActivityPage extends ConsumerStatefulWidget {
  const AssistantActivityPage({super.key});
  @override
  ConsumerState<AssistantActivityPage> createState() =>
      _AssistantActivityPageState();
}

class _AssistantActivityPageState extends ConsumerState<AssistantActivityPage> {
  int _page = 0;
  bool _saving = false;
  String? _error;
  AssistantDataPreferences? _saved;
  void _back() {
    if (_saving) return;
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      GoRouter.maybeOf(context)?.go('/assistant');
    }
  }

  Future<void> _save(AssistantDataPreferences value) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(planLifecycleRepositoryProvider)
          .savePreferences(value);
      if (!mounted) return;
      setState(() => _saved = saved);
      ref.invalidate(assistantDataPreferencesProvider);
    } catch (e) {
      if (mounted) setState(() => _error = assistantErrorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AssistantSurface(
      title: 'Dữ liệu và hoạt động AI',
      onBack: _back,
      onNavigate: (path) {
        if (!_saving) GoRouter.maybeOf(context)?.go(path);
      },
      child: PlanPageBody(
        title: 'Dữ liệu và hoạt động AI',
        onBack: _back,
        backLabel: 'Về trợ lý',
        subtitle:
            'Kiểm soát dữ liệu được dùng để gợi ý và xem lịch sử hoạt động.',
        children: [
          PlanColumns(
            main: ref
                .watch(assistantDataPreferencesProvider)
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => AssistantError(
                    assistantErrorMessage(e),
                    onRetry: () {
                      setState(() => _saved = null);
                      ref.invalidate(assistantDataPreferencesProvider);
                    },
                  ),
                  data: (value) => _preferences(
                    _saved != null && _saved!.revision >= value.revision
                        ? _saved!
                        : value,
                  ),
                ),
            side: _history(),
          ),
        ],
      ),
    ),
  );

  Widget _preferences(AssistantDataPreferences value) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FeatureCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Cho phép dùng để gợi ý',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: changInk,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Chọn dữ liệu AI được phép dùng trong yêu cầu mới.',
              style: TextStyle(color: changMuted),
            ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Công việc do bạn chọn'),
              subtitle: const Text(
                'Chỉ các công việc được chọn trong từng yêu cầu.',
              ),
              value: value.selectedTasks,
              onChanged: _saving
                  ? null
                  : (v) => _save(value.copyWith(selectedTasks: v)),
            ),
            const Divider(),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lịch trong khoảng đã chọn'),
              subtitle: const Text(
                'Dùng để tìm khoảng trống và kiểm tra trùng giờ.',
              ),
              value: value.daySchedule,
              onChanged: _saving
                  ? null
                  : (v) => _save(value.copyWith(daySchedule: v)),
            ),
            const Divider(),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ghi chú nhìn lại tuần'),
              subtitle: const Text(
                'Khi bật, gửi ghi chú tuần hiện tại kèm tin nhắn mới. Bản nháp theo quy tắc không dùng ghi chú.',
              ),
              value: value.weeklyReview,
              onChanged: _saving
                  ? null
                  : (v) => _save(value.copyWith(weeklyReview: v)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      const ProgressNotice(
        'Tắt quyền chỉ áp dụng cho yêu cầu tiếp theo; không tự xóa hội thoại hay lịch đã tạo.',
      ),
      const SizedBox(height: 12),
      const ProgressNotice(
        'Chỉ áp dụng thay đổi sau khi bạn xác nhận. AI không tự thay đổi công việc hay lịch.',
        warning: true,
      ),
      const SizedBox(height: 12),
      const ProgressNotice(
        'Trợ lý AI chưa cấu hình API. Quyền dữ liệu và các thao tác bản nháp vẫn được lưu.',
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        AssistantError(_error!),
        TextButton(
          onPressed: _saving
              ? null
              : () {
                  setState(() {
                    _saved = null;
                    _error = null;
                  });
                  ref.invalidate(assistantDataPreferencesProvider);
                },
          child: const Text('Tải lại cài đặt'),
        ),
      ],
      if (_saving || _saved != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _saving ? 'Đang lưu cài đặt…' : '✓ Cài đặt đã lưu.',
              style: const TextStyle(color: Color(0xFF007B58)),
            ),
          ),
        ),
    ],
  );

  Widget _history() => FeatureCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Lịch sử hoạt động',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: changInk,
              ),
            ),
            IconButton(
              tooltip: 'Tải lại lịch sử',
              onPressed: () => ref.invalidate(assistantActivitiesProvider),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const Text(
          'Hoàn tác sẽ kiểm tra các lịch đã được sửa sau đó.',
          style: TextStyle(color: changMuted),
        ),
        const SizedBox(height: 16),
        ref
            .watch(assistantActivitiesProvider(_page))
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => AssistantError(
                assistantErrorMessage(e),
                onRetry: () =>
                    ref.invalidate(assistantActivitiesProvider(_page)),
              ),
              data: (items) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (items.isEmpty)
                    const Text(
                      'Chưa có hoạt động trong trang này. Các bản nháp mới sẽ xuất hiện ở đây.',
                    ),
                  for (final activity in items) _activity(activity),
                  Wrap(
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(
                        onPressed: _page == 0
                            ? null
                            : () => setState(() => _page--),
                        child: const Text('Trang trước'),
                      ),
                      Text('Trang ${_page + 1}'),
                      TextButton(
                        onPressed: items.length < 30
                            ? null
                            : () => setState(() => _page++),
                        child: const Text('Trang sau'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    ),
  );

  Widget _activity(AssistantActivity activity) {
    final date = activity.createdAt.toUtc().add(const Duration(hours: 7));
    final label = switch (activity.kind) {
      'DRAFT_CREATED' => 'Đã tạo bản nháp',
      'DRAFT_EDITED' => 'Đã chỉnh sửa bản nháp',
      'APPLIED' => 'Đã áp dụng theo xác nhận của bạn',
      'REVERTED' => 'Đã hoàn tác',
      _ => 'Đã bỏ bản nháp',
    };
    final items = (activity.snapshot['draft_items'] as List? ?? [])
        .map(
          (i) =>
              AssistantDraftItem.fromJson(Map<String, dynamic>.from(i as Map)),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: FeatureCard(
        color: changSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${studyDateLabel(date)} · ${studyClock(activity.createdAt)}',
              style: const TextStyle(color: changMuted),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                color: changInk,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (activity.snapshot['planning_request']
                case final Map request) ...[
              const SizedBox(height: 8),
              Text(
                'Kế hoạch ngày ${studyDateLabel(DateTime.parse(request['day'] as String))}',
              ),
            ],
            if (items.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Nội dung tại thời điểm này'),
                children: [
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${studyClock(item.start)} – ${studyClock(item.end)} · ${item.title}',
                        ),
                      ),
                    ),
                ],
              ),
            if (activity.proposalId != null)
              TextButton(
                onPressed: _saving
                    ? null
                    : () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AssistantPlanLoaderPage(
                            proposalId: activity.proposalId!,
                          ),
                        ),
                      ),
                child: Text(
                  activity.kind == 'APPLIED'
                      ? 'Xem thay đổi / Hoàn tác'
                      : 'Chi tiết kế hoạch',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
