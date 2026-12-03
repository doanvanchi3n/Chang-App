import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/widgets/confirmation_dialog.dart';
import '../../calendar/data/schedule_repository.dart';
import '../../home/data/dashboard_provider.dart';
import '../../notifications/data/notification_repository.dart';
import '../data/plan_lifecycle_repository.dart';
import '../domain/assistant.dart';

void refreshAssistantPlan(WidgetRef ref, String id) {
  ref.invalidate(assistantDraftProvider(id));
  ref.invalidate(assistantActivitiesProvider);
  ref.invalidate(assistantDraftCalendarProvider);
  ref.invalidate(scheduleEventsProvider);
  ref.invalidate(dashboardProvider);
  ref.invalidate(notificationListProvider);
}

Future<AssistantDraftProposal?> undoAssistantPlan(
  BuildContext context,
  WidgetRef ref,
  AssistantDraftProposal proposal,
) async {
  final confirm = await showChangConfirmation(
    context,
    title: 'Hoàn tác lần áp dụng này?',
    message:
        'Gỡ ${proposal.items.length} khung vừa thêm của kế hoạch này. Công việc gốc và lịch khác được giữ nguyên. Nếu một khung đã bị sửa hoặc xóa sau đó, hệ thống sẽ dừng hoàn tác.',
    confirmLabel: 'Hoàn tác áp dụng',
    destructive: true,
  );
  if (!confirm || !context.mounted) return null;
  final result = await ref
      .read(planLifecycleRepositoryProvider)
      .revert(proposal.id);
  if (context.mounted) refreshAssistantPlan(ref, proposal.id);
  return result;
}
