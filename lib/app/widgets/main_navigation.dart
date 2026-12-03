import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The dashboard and Inbox share the same destinations and active-tab rules.
class MainNavigation extends StatelessWidget {
  const MainNavigation({
    super.key,
    required this.inboxActive,
    this.onHome,
    this.onInbox,
    this.calendarActive = false,
    this.onCalendar,
    this.progressActive = false,
    this.onProgress,
    this.personalActive = false,
    this.assistantActive = false,
    this.onPersonal,
    this.onAssistant,
  });
  final bool personalActive, assistantActive;
  final VoidCallback? onPersonal, onAssistant;
  final bool inboxActive;
  final bool calendarActive;
  final bool progressActive;
  final VoidCallback? onProgress;
  final VoidCallback? onHome;
  final VoidCallback? onInbox;
  final VoidCallback? onCalendar;

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Color(0xFFD8E7FF))),
          ),
          child: Row(
            children: [
              _item(
                Icons.home_outlined,
                'Hôm nay',
                !inboxActive &&
                    !calendarActive &&
                    !progressActive &&
                    !personalActive &&
                    !assistantActive,
                onHome,
              ),
              _item(
                Icons.check_box_outlined,
                'Công việc',
                inboxActive,
                onInbox,
              ),
              _item(
                Icons.calendar_today_outlined,
                'Lịch',
                calendarActive,
                onCalendar ??
                    (router == null ? null : () => router.go('/calendar')),
              ),
              _item(
                Icons.auto_awesome_outlined,
                'Trợ lý AI',
                assistantActive,
                onAssistant ??
                    (router == null ? null : () => router.go('/assistant')),
              ),
              _item(
                Icons.person_outline,
                'Cá nhân',
                personalActive || progressActive,
                onPersonal ??
                    (router == null ? null : () => router.go('/profile')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(
    IconData icon,
    String text,
    bool selected,
    VoidCallback? onTap,
  ) => Expanded(
    child: Semantics(
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF4268A2),
            disabledForegroundColor: selected
                ? const Color(0xFF0874CB)
                : const Color(0xFF8A97AA),
            backgroundColor: selected
                ? const Color(0xFFE8F3FF)
                : Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 25),
              const SizedBox(height: 5),
              Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
