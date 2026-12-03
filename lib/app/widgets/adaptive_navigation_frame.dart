import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/onboarding/presentation/pages/onboarding_page.dart';
import 'app_layout.dart';

/// Tablet navigation sits alongside content; mobile/desktop use their own bars.
class AdaptiveNavigationFrame extends StatelessWidget {
  const AdaptiveNavigationFrame({
    super.key,
    required this.child,
    required this.workSelected,
    required this.onHome,
    required this.onWork,
    this.calendarSelected = false,
    this.onCalendar,
    this.progressSelected = false,
    this.onProgress,
    this.assistantSelected = false,
    this.onAssistant,
    this.personalSelected = false,
    this.onPersonal,
  });

  final bool personalSelected;
  final VoidCallback? onPersonal;
  final Widget child;
  final bool workSelected;
  final bool calendarSelected;
  final VoidCallback? onCalendar;
  final bool progressSelected;
  final VoidCallback? onProgress;
  final bool assistantSelected;
  final VoidCallback? onAssistant;
  final VoidCallback onHome, onWork;

  @override
  Widget build(BuildContext context) {
    if (!AppLayout.isTabletWidth(MediaQuery.sizeOf(context).width)) {
      return child;
    }
    return Row(
      children: [
        SafeArea(
          right: false,
          child: NavigationRail(
            key: const ValueKey('tablet-navigation-rail'),
            selectedIndex: personalSelected
                ? 5
                : assistantSelected
                ? 4
                : progressSelected
                ? 3
                : calendarSelected
                ? 2
                : workSelected
                ? 1
                : 0,
            scrollable: true,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: (index) {
              if (index == 5) {
                if (onPersonal != null) {
                  onPersonal!();
                } else {
                  GoRouter.maybeOf(context)?.go('/profile');
                }
              }
              if (index == 0) onHome();
              if (index == 1) onWork();
              if (index == 2) {
                if (onCalendar != null) {
                  onCalendar!();
                } else {
                  GoRouter.maybeOf(context)?.go('/calendar');
                }
              }
              if (index == 3) {
                if (onProgress != null) {
                  onProgress!();
                } else {
                  GoRouter.maybeOf(context)?.go('/progress');
                }
              }
              if (index == 4) {
                if (onAssistant != null) {
                  onAssistant!();
                } else {
                  GoRouter.maybeOf(context)?.go('/assistant');
                }
              }
            },
            trailing: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: IconButton(
                tooltip: 'Xem lại giới thiệu Chặng',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OnboardingPage(autoForward: false),
                  ),
                ),
                icon: const Icon(Icons.more_horiz),
              ),
            ),
            destinations: [
              const NavigationRailDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: Text('Hôm nay'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.checklist_outlined),
                label: Text('Công việc'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.calendar_month_outlined),
                label: Text('Lịch'),
                disabled:
                    onCalendar == null && GoRouter.maybeOf(context) == null,
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.flag_outlined),
                label: const Text('Tiến độ'),
                disabled:
                    onProgress == null && GoRouter.maybeOf(context) == null,
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Trợ lý AI'),
                disabled:
                    onAssistant == null && GoRouter.maybeOf(context) == null,
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.person_outline),
                label: Text('Cá nhân'),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: child),
      ],
    );
  }
}
