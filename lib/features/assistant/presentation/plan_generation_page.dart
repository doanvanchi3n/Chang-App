import '../../personal/presentation/personal_runtime.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:uuid/uuid.dart';

export 'plan_preview_page.dart';

import 'package:go_router/go_router.dart';

import '../../../app/widgets/app_layout.dart';
import '../../calendar/presentation/schedule_task_page.dart';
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
                  if (_busy)
                    Companion(
                      child: SvgPicture.asset(
                        'assets/mascot/reading.svg',
                        height: 170,
                        semanticsLabel: 'Chặng đang chuẩn bị kế hoạch',
                      ),
                    )
                  else
                    Companion(
                      child: Image.asset(
                        'assets/mascot/mascot_m49.png',
                        height: 170,
                        semanticLabel: 'Chặng đang xem lại kế hoạch',
                      ),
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
                  Text(
                    _busy ? 'Bạn sẽ xem và chỉnh sửa trước khi áp dụng.' : 'Yêu cầu vẫn được giữ. Bạn có thể thử lại hoặc tự xếp lịch.',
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
                        Text(
                          _busy ? 'Yêu cầu của bạn' : 'Yêu cầu vẫn được giữ',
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
                    FeatureButton('Thử lại', onPressed: _generate),
                    const SizedBox(height: 10),
                    FeatureButton(
                      'Tự xếp lịch',
                      secondary: true,
                      onPressed: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ScheduleTaskPage(
                            initialStart: request.start.toLocal(),
                            initialTaskId: request.tasks.firstOrNull?.taskId,
                            initialDuration:
                                request.tasks.firstOrNull?.minutes ?? 25,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          GoRouter.maybeOf(context)?.go('/assistant'),
                      child: const Text('Về trợ lý'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  FeatureButton(
                    _busy ? 'Hủy tạo bản nháp' : 'Sửa yêu cầu',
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
