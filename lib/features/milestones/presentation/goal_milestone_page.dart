import '../../personal/presentation/personal_runtime.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/navigation.dart';
import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../data/milestone_repository.dart';
import '../../notifications/data/notification_repository.dart';

Future<void> _celebrations = Future.value();

/// The server awards each goal once; concurrent saves queue their celebrations.
Future<void> celebrateReachedGoals(
  MilestoneRepository repository, {
  String? goalId,
}) async {
  if (rootNavigatorKey.currentState == null) return;
  final owner = repository.client.auth.currentUser?.id;
  try {
    final awards = await repository.claim(goalId: goalId);
    final context = rootNavigatorKey.currentContext;
    if (awards.isNotEmpty && context != null && context.mounted) {
      final container = ProviderScope.containerOf(context, listen: false);
      container.invalidate(notificationListProvider);
      for (final award in awards) {
        container.invalidate(goalMilestoneProvider(award.goalId));
      }
    }
    for (final award in awards) {
      _celebrations = _celebrations.then((_) async {
        // Let the saved form or sheet finish its scheduled pop before opening M40.
        await WidgetsBinding.instance.endOfFrame;
        if (repository.client.auth.currentUser?.id != owner) return;
        final navigator = rootNavigatorKey.currentState;
        if (navigator == null) return;
        await navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => GoalMilestonePage(milestone: award),
            fullscreenDialog: true,
          ),
        );
      });
    }
  } catch (_) {
    // An optional celebration cannot turn a confirmed progress save into an error.
    // The completed goal still offers the award action for a later retry.
  }
}

class GoalMilestonePage extends StatelessWidget {
  const GoalMilestonePage({super.key, required this.milestone});
  final GoalMilestone milestone;

  void _go(BuildContext context, String path) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      final navigator = Navigator.of(context);
      if (navigator.canPop()) navigator.pop();
      router.go(path);
    } else {
      Navigator.maybePop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = milestone;
    final headline = m.weekly
        ? 'Bạn đã đạt mục tiêu tuần!'
        : 'Bạn đã đạt mốc mục tiêu!';
    final today = studyToday();
    final ongoing = m.end == null || !today.isAfter(m.end!);
    final badgeCount = m.target.ceil().clamp(1, 6);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppLayout.pagePadding(context),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'chặng ●●●',
                          style: TextStyle(
                            color: changInk,
                            fontSize: 27,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng màn đạt mốc',
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.close, color: changInk),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Companion(
                    child: Image.asset(
                      'assets/mascot/mascot_m30.png',
                      height: AppLayout.isMobile(context) ? 160 : 210,
                      semanticLabel: 'Chặng chúc mừng bạn đạt mục tiêu',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    header: true,
                    child: Text(
                      headline,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: changInk,
                        fontSize: AppLayout.isMobile(context) ? 28 : 38,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    m.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: changMuted,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (m.automatic) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${quantityLabel(m.target)} phiên tập trung, mỗi phiên ít nhất ${m.minimumMinutes} phút.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: changMuted),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    '${studyDateLabel(m.start)}${m.end == null ? '' : ' – ${studyDateLabel(m.end!)}'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: changMuted),
                  ),
                  const SizedBox(height: 20),
                  FeatureCard(
                    color: const Color(0xFFFFF9E9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            for (var i = 0; i < badgeCount; i++)
                              const Icon(
                                Icons.check_circle,
                                color: Color(0xFF0BA968),
                                size: 40,
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '${quantityLabel(m.achieved)}/${quantityLabel(m.target)} ${m.unit}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: changInk,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const LinearProgressIndicator(
                          value: 1,
                          minHeight: 12,
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                          color: changBlue,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '100%',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: changBlue,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Divider(height: 28),
                        if (m.automatic)
                          _fact(
                            Icons.schedule,
                            '${quantityLabel(m.focusSeconds / 60)} phút',
                            'Tập trung đã ghi nhận',
                          ),
                        _fact(
                          Icons.event_available,
                          '${studyClock(m.achievedAt)} · ${studyDateLabel(studyToday(m.achievedAt))}',
                          'Đạt mốc lúc',
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFAF0),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            ongoing && m.weekly
                                ? 'Mục tiêu hoàn thành; tuần vẫn đang diễn ra.'
                                : 'Mỗi bước bạn đã thực hiện đều được ghi nhận.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF08613E),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  LayoutBuilder(
                    builder: (context, box) {
                      final buttons = [
                        FilledButton(
                          onPressed: () => _go(context, '/'),
                          child: const Text('Về hôm nay'),
                        ),
                        OutlinedButton(
                          onPressed: () => _go(context, '/goals/${m.goalId}'),
                          child: const Text('Xem hành trình đã thực hiện'),
                        ),
                      ];
                      return box.maxWidth < 600
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                buttons[0],
                                const SizedBox(height: 10),
                                buttons[1],
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(child: buttons[0]),
                                const SizedBox(width: 12),
                                Expanded(child: buttons[1]),
                              ],
                            );
                    },
                  ),
                  TextButton(
                    onPressed: () => _go(context, '/goals/new'),
                    child: const Text('Đặt mục tiêu mới'),
                  ),
                  const Text(
                    'Bạn có thể tiếp tục học hoặc nghỉ. Mục tiêu không tự tăng.',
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

  Widget _fact(IconData icon, String value, String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Icon(icon, color: changBlue, size: 30),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: changMuted)),
              Text(
                value,
                style: const TextStyle(
                  color: changInk,
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
