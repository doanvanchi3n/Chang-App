import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/assistant_repository.dart';
import '../domain/assistant.dart';
import 'widgets/assistant_surface.dart';

class PlanGenerationPage extends ConsumerStatefulWidget {
  const PlanGenerationPage({
    super.key,
    required this.conversationId,
    required this.request,
    this.proposalId,
  });
  final String conversationId;
  final String? proposalId;
  final AssistantPlanningRequest request;
  @override
  ConsumerState<PlanGenerationPage> createState() => _PlanGenerationPageState();
}

class _PlanGenerationPageState extends ConsumerState<PlanGenerationPage> {
  late final String _id = widget.proposalId ?? const Uuid().v4();
  AssistantCancellation _cancellation = AssistantCancellation();
  String? _error;
  bool _busy = true, _leaving = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_generate);
  }

  @override
  void dispose() {
    _cancellation.cancel();
    super.dispose();
  }

  Future<void> _generate() async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    _cancellation = AssistantCancellation();
    try {
      final draft = await ref
          .read(assistantRepositoryProvider)
          .generateDraft(
            proposalId: _id,
            conversationId: widget.conversationId,
            request: widget.request,
            cancellation: _cancellation,
          );
      if (!mounted || _cancellation.isCancelled) return;
      setState(() => _leaving = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context, draft);
      });
    } catch (error) {
      if (!mounted || _cancellation.isCancelled) return;
      setState(() {
        _busy = false;
        _error = assistantErrorMessage(error);
      });
    }
  }

  void _cancel() {
    if (_leaving) return;
    _cancellation.cancel();
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: AssistantSurface(
        onBack: _cancel,
        child: SingleChildScrollView(
          padding: AppLayout.pagePadding(context),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 24),
                  SvgPicture.asset(
                    'assets/mascot/reading.svg',
                    height: 170,
                    semanticsLabel: 'Chặng đang chuẩn bị kế hoạch',
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _busy
                        ? 'Đang tạo bản nháp kế hoạch'
                        : 'Chưa tạo được bản nháp',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: changInk,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Bạn sẽ xem và chỉnh sửa trước khi áp dụng.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: changMuted, fontSize: 17),
                  ),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: CircularProgressIndicator(
                          semanticsLabel:
                              'Đang kiểm tra công việc và khoảng trống',
                        ),
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: AssistantError(_error!),
                    ),
                  const SizedBox(height: 12),
                  FeatureCard(
                    color: const Color(0xFFFFF9E9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Yêu cầu của bạn',
                          style: TextStyle(
                            color: changInk,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${studyDateLabel(request.day)} · ${studyClock(request.start)} – ${studyClock(request.end)}',
                        ),
                        const Divider(height: 24),
                        for (final task in request.tasks)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              '• ${task.title} · ${task.minutes} phút',
                            ),
                          ),
                        if (request.tasks.length > 1 &&
                            request.breakMinutes > 0)
                          Text(
                            '• Nghỉ giữa hai việc · ${request.breakMinutes} phút mỗi lần',
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const ProgressNotice(
                    'Giữ nguyên lịch đã có. Chưa thêm hoặc sửa lịch nào.',
                  ),
                  const SizedBox(height: 20),
                  if (!_busy) ...[
                    FeatureButton('Thử tạo lại', onPressed: _generate),
                    const SizedBox(height: 10),
                  ],
                  FeatureButton(
                    _busy ? 'Hủy tạo bản nháp' : 'Về chỉnh yêu cầu',
                    secondary: true,
                    key: const ValueKey('assistant-cancel-generation'),
                    onPressed: _cancel,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Thông tin yêu cầu vẫn được giữ khi hủy.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: changMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PlanDraftPreviewPage extends StatelessWidget {
  const PlanDraftPreviewPage({super.key, required this.proposal});
  final AssistantDraftProposal proposal;
  @override
  Widget build(BuildContext context) => AssistantSurface(
    title: 'Bản nháp kế hoạch',
    onBack: () => Navigator.maybePop(context),
    child: SingleChildScrollView(
      padding: AppLayout.pagePadding(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Bản nháp đã sẵn sàng',
                style: TextStyle(
                  color: changInk,
                  fontWeight: FontWeight.w800,
                  fontSize: 28,
                ),
              ),
              const SizedBox(height: 12),
              const ProgressNotice(
                'Đã lưu bản nháp theo thời lượng bạn chọn. Lịch của bạn chưa thay đổi.',
              ),
              if (!proposal.request.useDaySchedule) ...[
                const SizedBox(height: 12),
                const ProgressNotice(
                  'Bạn đã tắt quyền dùng lịch trong ngày. Bản nháp này chưa được đối chiếu với lịch đã có.',
                  warning: true,
                ),
              ],
              const SizedBox(height: 20),
              Text(
                studyDateLabel(proposal.request.day),
                style: const TextStyle(color: changMuted),
              ),
              for (final item in proposal.items)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FeatureCard(
                    color: item.isBreak ? const Color(0xFFFFF9E9) : changSoft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${studyClock(item.start)} – ${studyClock(item.end)} · ${item.minutes} phút',
                          style: const TextStyle(color: changMuted),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          item.title,
                          style: const TextStyle(
                            color: changInk,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              FeatureButton(
                'Về yêu cầu để điều chỉnh',
                onPressed: () => Navigator.pop(context),
                secondary: true,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
