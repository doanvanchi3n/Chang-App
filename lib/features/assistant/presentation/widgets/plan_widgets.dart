import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/widgets/app_layout.dart';
import '../../../../app/widgets/feature_surface.dart';
import '../../../../core/utils/study_date.dart';
import '../../../progress/presentation/widgets/progress_widgets.dart';
import '../../data/plan_lifecycle_repository.dart';
import '../../domain/assistant.dart';
import '../../domain/plan_lifecycle.dart';
import 'assistant_surface.dart';

class PlanPageBody extends StatelessWidget {
  const PlanPageBody({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.badge,
    this.onBack,
    this.backLabel = 'Về bản nháp',
  });
  final String title, backLabel;
  final String? subtitle, badge;
  final VoidCallback? onBack;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: AppLayout.pagePadding(context),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onBack != null && AppLayout.isDesktop(context))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back),
              label: Text(backLabel),
            ),
          ),
        Wrap(
          spacing: 14,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: changInk,
              ),
            ),
            if (badge != null)
              Chip(
                label: Text(badge!),
                backgroundColor: const Color(0xFFFFF4D8),
                side: BorderSide.none,
              ),
          ],
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              subtitle!,
              style: const TextStyle(color: changMuted, fontSize: 16),
            ),
          ),
        const SizedBox(height: 20),
        ...children,
      ],
    ),
  );
}

class PlanColumns extends StatelessWidget {
  const PlanColumns({super.key, required this.main, required this.side});
  final Widget main, side;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) =>
        size.maxWidth >= 920 && MediaQuery.textScalerOf(context).scale(16) < 25
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: main),
              const SizedBox(width: 24),
              Expanded(flex: 2, child: side),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [main, const SizedBox(height: 20), side],
          ),
  );
}

class PlanSummary extends StatelessWidget {
  const PlanSummary({super.key, required this.request, required this.items});
  final AssistantPlanningRequest request;
  final List<AssistantDraftItem> items;
  @override
  Widget build(BuildContext context) {
    final study = items
        .where((i) => !i.isBreak)
        .fold(0, (sum, i) => sum + i.minutes);
    final rest = items
        .where((i) => i.isBreak)
        .fold(0, (sum, i) => sum + i.minutes);
    return FeatureCard(
      color: changSoft,
      child: Wrap(
        spacing: 24,
        runSpacing: 12,
        children: [
          Text(
            '${studyDateLabel(request.day)} · ${studyClock(request.start)} – ${studyClock(request.end)}',
            style: const TextStyle(
              color: changInk,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '$study phút học · $rest phút nghỉ',
            style: const TextStyle(
              color: changInk,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class PlanItems extends StatelessWidget {
  const PlanItems({super.key, required this.items, this.applied = false});
  final List<AssistantDraftItem> items;
  final bool applied;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < items.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FeatureCard(
            child: LayoutBuilder(
              builder: (context, size) {
                final item = items[i];
                final details = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${studyClock(item.start)} – ${studyClock(item.end)}',
                      style: const TextStyle(
                        color: changBlue,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: changInk,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${item.minutes} phút · ${item.isBreak ? 'Nghỉ' : 'Tự học'}',
                      style: const TextStyle(color: changMuted),
                    ),
                    if (applied)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          '✓ Đã thêm',
                          style: TextStyle(
                            color: Color(0xFF007B58),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: item.isBreak
                          ? const Color(0xFFFFF1CB)
                          : changSoft,
                      foregroundColor: changBlue,
                      child: Text('${i + 1}'),
                    ),
                    const SizedBox(width: 12),
                    if (size.maxWidth > 450) ...[
                      Icon(
                        item.isBreak
                            ? Icons.free_breakfast_outlined
                            : Icons.menu_book_outlined,
                        color: changInk,
                      ),
                      const SizedBox(width: 16),
                    ],
                    Expanded(child: details),
                  ],
                );
              },
            ),
          ),
        ),
    ],
  );
}

class PlanDataUsed extends StatelessWidget {
  const PlanDataUsed({super.key, required this.proposal});
  final AssistantDraftProposal proposal;
  @override
  Widget build(BuildContext context) => FeatureCard(
    color: changSoft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Dữ liệu đã dùng',
          style: TextStyle(
            fontSize: 21,
            color: changInk,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        for (final task in proposal.request.tasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('• ${task.title} (đã chọn)'),
          ),
        Text(
          proposal.request.useDaySchedule
              ? '• Lịch trong khung giờ ngày ${studyDateLabel(proposal.request.day)}'
              : '• Không dùng lịch trong ngày để đề xuất.',
        ),
        const SizedBox(height: 8),
        const Text(
          'Không dùng ghi chú nhìn lại tuần hoặc hội thoại khác để xếp bản nháp này.',
          style: TextStyle(color: changMuted, fontSize: 13),
        ),
      ],
    ),
  );
}

class PlanCalendarNotice extends ConsumerWidget {
  const PlanCalendarNotice({super.key, required this.proposal, this.items});
  final AssistantDraftProposal proposal;
  final List<AssistantDraftItem>? items;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!proposal.request.useDaySchedule) {
      return const ProgressNotice(
        'Chưa dùng lịch để đối chiếu bản nháp. Khi áp dụng, hệ thống vẫn kiểm tra trùng giờ để giữ lịch đã có.',
        warning: true,
      );
    }
    final events = ref.watch(assistantDraftCalendarProvider(proposal.request));
    return events.when(
      loading: () => const ProgressNotice('Đang kiểm tra lịch đã ghi nhận…'),
      error: (e, _) => AssistantError(
        'Chưa kiểm tra được lịch. ${assistantErrorMessage(e)}',
        onRetry: () =>
            ref.invalidate(assistantDraftCalendarProvider(proposal.request)),
      ),
      data: (events) {
        final error = validateAssistantDraft(
          proposal.request,
          items ?? proposal.items,
          events: events,
          checkSchedule: true,
        );
        return ProgressNotice(
          error ?? 'Không trùng với lịch đã ghi nhận. Các lịch đã có được giữ nguyên.',
          warning: error != null,
        );
      },
    );
  }
}
