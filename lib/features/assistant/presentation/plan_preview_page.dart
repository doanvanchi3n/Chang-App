import '../../personal/presentation/personal_runtime.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/plan_lifecycle_repository.dart';
import '../domain/assistant.dart';
import 'assistant_activity_page.dart';
import 'plan_actions.dart';
import 'plan_edit_page.dart';
import 'widgets/assistant_surface.dart';
import 'widgets/plan_widgets.dart';

String assistantPlanStatus(String status) => switch (status) {
  'APPLIED' => 'Đã áp dụng',
  'REVERTED' => 'Đã hoàn tác',
  'DISCARDED' => 'Đã bỏ bản nháp',
  _ => 'Bản nháp · Chưa áp dụng',
};

class AssistantPlanLoaderPage extends ConsumerWidget {
  const AssistantPlanLoaderPage({super.key, required this.proposalId});
  final String proposalId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(assistantDraftProvider(proposalId))
      .when(
        loading: () => const AssistantSurface(
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (e, _) => AssistantSurface(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: AssistantError(
                assistantErrorMessage(e),
                onRetry: () =>
                    ref.invalidate(assistantDraftProvider(proposalId)),
              ),
            ),
          ),
        ),
        data: (proposal) => PlanDraftPreviewPage(
          key: ValueKey('${proposal.id}-${proposal.revision}'),
          proposal: proposal,
        ),
      );
}

class PlanDraftPreviewPage extends ConsumerStatefulWidget {
  const PlanDraftPreviewPage({super.key, required this.proposal});
  final AssistantDraftProposal proposal;
  @override
  ConsumerState<PlanDraftPreviewPage> createState() =>
      _PlanDraftPreviewPageState();
}

class _PlanDraftPreviewPageState extends ConsumerState<PlanDraftPreviewPage> {
  late AssistantDraftProposal _proposal = widget.proposal;
  bool _busy = false;
  String? _error;
  void _go(String path) {
    if (!_busy) GoRouter.maybeOf(context)?.go(path);
  }

  void _back() {
    if (_busy) return;
    if (Navigator.canPop(context)) {
      Navigator.pop(context, _proposal);
    } else {
      _go('/assistant');
    }
  }

  Future<void> _edit() async {
    if (_busy) return;
    final result = await Navigator.push<AssistantDraftProposal>(
      context,
      MaterialPageRoute(builder: (_) => PlanEditPage(proposal: _proposal)),
    );
    if (result != null && mounted) {
      setState(() {
        _proposal = result;
        _error = null;
      });
      ref.invalidate(assistantDraftProvider(_proposal.id));
      ref.invalidate(assistantDraftCalendarProvider(_proposal.request));
    }
  }

  Future<void> _write(
    Future<AssistantDraftProposal?> Function() action, {
    bool calendar = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await action();
      if (!mounted) return;
      if (result != null) {
        setState(() => _proposal = result);
        if (calendar) {
          refreshAssistantPlan(ref, _proposal.id);
        } else {
          ref.invalidate(assistantDraftProvider(_proposal.id));
          ref.invalidate(assistantActivitiesProvider);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = assistantErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _discard() async {
    if (!await showChangConfirmation(
          context,
          title: 'Bỏ bản nháp này?',
          message: 'Bản nháp sẽ không thể áp dụng. Lịch và công việc của bạn được giữ nguyên; lịch sử vẫn ghi lại thao tác này.',
          confirmLabel: 'Bỏ bản nháp',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    await _write(
      () => ref.read(planLifecycleRepositoryProvider).discard(_proposal),
    );
  }

  Future<void> _reload() => _write(
    () => ref.read(planLifecycleRepositoryProvider).proposal(_proposal.id),
  );

  @override
  Widget build(BuildContext context) {
    final draft = _proposal.isDraft;
    final short = studyDateLabel(_proposal.request.day).substring(0, 5);
    return PopScope(
      canPop: !_busy,
      child: AssistantSurface(
        title: draft ? 'Xem trước kế hoạch' : 'Kết quả kế hoạch',
        onBack: _back,
        onNavigate: _go,
        child: PlanPageBody(
          title: draft
              ? 'Kế hoạch ngày $short'
              : switch (_proposal.status) {
                  'APPLIED' => 'Đã thêm kế hoạch vào lịch',
                  'REVERTED' => 'Đã hoàn tác kế hoạch',
                  _ => 'Đã bỏ bản nháp',
                },
          badge: assistantPlanStatus(_proposal.status),
          onBack: _back,
          backLabel: draft ? 'Về yêu cầu' : 'Về trợ lý',
          subtitle: draft
              ? 'Xem trước kế hoạch trước khi áp dụng vào lịch của bạn.'
              : 'Công việc gốc và các lịch khác được giữ nguyên.',
          children: [
            if (!draft) ...[
              FeatureCard(
                color: const Color(0xFFEAF9F1),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Companion(
                      child: SvgPicture.asset(
                        'assets/mascot/checktask.svg',
                        width: 90,
                        height: 90,
                        semanticsLabel: 'Chặng đã thêm kế hoạch',
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        _proposal.isApplied
                            ? '${_proposal.items.where((i) => !i.isBreak).length} khung tự học và ${_proposal.items.where((i) => i.isBreak).length} khoảng nghỉ đã được thêm.\n${studyDateLabel(_proposal.request.day)}'
                            : _proposal.status == 'REVERTED'
                            ? 'Đã gỡ các khung của lần áp dụng này. Lịch sử được giữ lại.'
                            : 'Bản nháp này chưa tạo sự kiện lịch nào.',
                        style: const TextStyle(
                          color: changInk,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            PlanColumns(
              main: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PlanSummary(
                    request: _proposal.request,
                    items: _proposal.items,
                  ),
                  const SizedBox(height: 16),
                  PlanItems(
                    items: _proposal.items,
                    applied: _proposal.isApplied,
                  ),
                  const ProgressNotice(
                    'Không tạo lại công việc, không đánh dấu hoàn thành và không tự bắt đầu phiên tập trung.',
                  ),
                ],
              ),
              side: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (draft) ...[
                    PlanDataUsed(proposal: _proposal),
                    const SizedBox(height: 14),
                    if (_error == null) PlanCalendarNotice(proposal: _proposal),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              final edit = await Navigator.push<bool>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      PlanExplanationPage(proposal: _proposal),
                                ),
                              );
                              if (edit == true && mounted) _edit();
                            },
                      icon: const Icon(Icons.info_outline),
                      label: const Text('Vì sao đề xuất như vậy?'),
                    ),
                    const SizedBox(height: 12),
                    FeatureCard(
                      color: const Color(0xFFFFF9E9),
                      child: Text(
                        'Khi áp dụng\n\nThêm ${_proposal.items.length} khung vào lịch sau khi kiểm tra trùng giờ lại. Các lịch đã có được giữ nguyên.',
                        style: const TextStyle(color: changInk),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FeatureButton(
                      _busy ? 'Đang xử lý…' : 'Áp dụng kế hoạch',
                      key: const ValueKey('plan-apply'),
                      onPressed: _busy
                          ? null
                          : () => _write(
                              () => ref
                                  .read(planLifecycleRepositoryProvider)
                                  .apply(_proposal),
                              calendar: true,
                            ),
                    ),
                    const SizedBox(height: 10),
                    FeatureButton(
                      'Chỉnh sửa bản nháp',
                      secondary: true,
                      onPressed: _busy ? null : _edit,
                    ),
                    TextButton(
                      onPressed: _busy ? null : _discard,
                      child: const Text('Bỏ bản nháp'),
                    ),
                  ] else ...[
                    FeatureButton(
                      'Mở lịch ngày $short',
                      onPressed: _busy
                          ? null
                          : () => _go(
                              '/calendar?date=${studyDateKey(_proposal.request.day)}',
                            ),
                    ),
                    const SizedBox(height: 10),
                    FeatureButton(
                      'Về hôm nay',
                      secondary: true,
                      onPressed: _busy ? null : () => _go('/'),
                    ),
                    const SizedBox(height: 18),
                    if (_proposal.isApplied)
                      FeatureCard(
                        color: const Color(0xFFFFF9E9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Muốn quay lại trước khi áp dụng?',
                              style: TextStyle(
                                color: changInk,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Hoàn tác sẽ gỡ các khung của lần áp dụng này; giữ công việc gốc và lịch khác.',
                            ),
                            const SizedBox(height: 12),
                            FeatureButton(
                              'Hoàn tác lần áp dụng này',
                              key: const ValueKey('plan-undo'),
                              secondary: true,
                              onPressed: _busy
                                  ? null
                                  : () => _write(
                                      () => undoAssistantPlan(
                                        context,
                                        ref,
                                        _proposal,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    AssistantError(_error!),
                    TextButton(
                      onPressed: _busy ? null : _reload,
                      child: const Text('Tải lại trạng thái kế hoạch'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const AssistantActivityPage(),
                            ),
                          ),
                    child: const Text('Xem lịch sử hoạt động'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PlanExplanationPage extends StatelessWidget {
  const PlanExplanationPage({super.key, required this.proposal});
  final AssistantDraftProposal proposal;
  @override
  Widget build(BuildContext context) => AssistantSurface(
    title: 'Giải thích đề xuất',
    onBack: () => Navigator.pop(context),
    child: PlanPageBody(
      title: 'Vì sao có kế hoạch này?',
      badge: assistantPlanStatus(proposal.status),
      onBack: () => Navigator.pop(context),
      subtitle: 'Các căn cứ thực tế của bản nháp; bạn có thể xem và thay đổi.',
      children: [
        PlanColumns(
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _reason('1', 'Theo thông tin bạn cung cấp', [
                'Khung học ${studyClock(proposal.request.start)} – ${studyClock(proposal.request.end)} ngày ${studyDateLabel(proposal.request.day)}.',
                ...proposal.request.tasks.map(
                  (t) => '${t.title}: ${t.minutes} phút.',
                ),
                if (proposal.request.tasks.length > 1)
                  'Nghỉ ${proposal.request.breakMinutes} phút giữa các việc trong yêu cầu ban đầu.',
              ]),
              const SizedBox(height: 12),
              _reason('2', 'Theo lịch được phép sử dụng', [
                proposal.request.useDaySchedule
                    ? 'Bộ xếp lịch tìm khoảng trống trong khung giờ đã chọn tại lúc tạo bản nháp. Lịch sẽ được kiểm tra lại khi áp dụng.'
                    : 'Bạn không cho dùng lịch để tạo đề xuất. Bản nháp chưa được đối chiếu lịch; hệ thống vẫn chặn trùng giờ khi áp dụng.',
                if (proposal.request.useDaySchedule)
                  for (final event
                      in proposal.dataSnapshot['calendar'] as List? ?? [])
                    'Lịch đã đối chiếu khi tạo: ${event['title']} · ${studyClock(DateTime.parse(event['start_time'] as String))} – ${studyClock(DateTime.parse(event['end_time'] as String))}.',
              ]),
              const SizedBox(height: 12),
              _reason('3', 'Phần bạn có thể thay đổi', [
                'Thứ tự ban đầu theo danh sách công việc bạn chọn. Bản hiện tại có thể gồm các chỉnh sửa bạn đã lưu.',
                'Bạn có thể đổi thứ tự, giờ, thời lượng hoặc bỏ khối. Không suy đoán sở thích học, năng lượng hay thời gian di chuyển.',
              ]),
              const SizedBox(height: 12),
              const ProgressNotice(
                'Chưa biết mức năng lượng hoặc thời gian di chuyển của bạn.',
                warning: true,
              ),
              const SizedBox(height: 12),
              const ProgressNotice(
                'Bộ xếp bản nháp theo quy tắc không sử dụng ghi chú nhìn lại tuần hoặc hội thoại khác.',
              ),
            ],
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Kế hoạch đề xuất',
                style: TextStyle(
                  fontSize: 21,
                  color: changInk,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              PlanItems(items: proposal.items),
              if (proposal.isDraft)
                FeatureButton(
                  'Chỉnh sửa bản nháp',
                  onPressed: () => Navigator.pop(context, true),
                ),
              const SizedBox(height: 10),
              FeatureButton(
                'Về bản nháp',
                secondary: true,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget _reason(String n, String title, List<String> lines) => FeatureCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$n. $title',
          style: const TextStyle(
            color: changInk,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '• $line',
              style: const TextStyle(color: changInk, height: 1.5),
            ),
          ),
      ],
    ),
  );
}
