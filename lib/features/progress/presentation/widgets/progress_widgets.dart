import '../../../personal/presentation/personal_runtime.dart';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/widgets/adaptive_navigation_frame.dart';
import '../../../../app/widgets/app_layout.dart';
import '../../../../app/widgets/desktop_top_bar.dart';
import '../../../../app/widgets/feature_surface.dart';
import '../../../../app/widgets/main_navigation.dart';
import '../../../../core/utils/study_date.dart';
import '../../../notifications/presentation/notification_bell.dart';

class ProgressSurface extends StatelessWidget {
  const ProgressSurface({
    super.key,
    required this.title,
    required this.child,
    this.onBack,
    this.onNavigate,
    this.navigation = false,
  });
  final String title;
  final Widget child;
  final VoidCallback? onBack;
  final ValueChanged<String>? onNavigate;
  final bool navigation;
  @override
  Widget build(BuildContext context) {
    void go(String path) {
      if (onNavigate != null) {
        onNavigate!(path);
      } else {
        GoRouter.maybeOf(context)?.go(path);
      }
    }

    final desktop = AppLayout.isDesktop(context);
    final content = Column(
      children: [
        if (desktop)
          DesktopTopBar(
            activeTab: DesktopNavTab.progress,
            onTapHome: () => go('/'),
            onTapTasks: () => go('/tasks'),
            onTapCalendar: () => go('/calendar'),
            onTapProgress: () => go('/progress'),
            onTapAssistant: () => go('/assistant'),
            onTapProfile: () => go('/profile'),
            onTapSettings: () => go('/settings'),
            notificationAction: NotificationBell(
              onPressed: () => go('/notifications'),
            ),
          ),
        Expanded(
          child: SafeArea(
            top: !desktop,
            child: SingleChildScrollView(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppLayout.maxDesktopWidth,
                  ),
                  child: Padding(
                    padding: AppLayout.pagePadding(context),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (onBack != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: onBack,
                              icon: const Icon(Icons.chevron_left),
                              label: const Text('Quay lại'),
                            ),
                          ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: const TextStyle(
                                  color: changInk,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (!desktop && navigation)
                              NotificationBell(
                                onPressed: () => go('/notifications'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        child,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return Scaffold(
      backgroundColor: Colors.white,
      bottomNavigationBar: navigation && AppLayout.isMobile(context)
          ? MainNavigation(
              inboxActive: false,
              progressActive: true,
              onHome: () => go('/'),
              onInbox: () => go('/tasks'),
              onCalendar: () => go('/calendar'),
              onProgress: () {},
            )
          : null,
      body: navigation
          ? AdaptiveNavigationFrame(
              workSelected: false,
              progressSelected: true,
              onHome: () => go('/'),
              onWork: () => go('/tasks'),
              onCalendar: () => go('/calendar'),
              onProgress: () {},
              child: content,
            )
          : content,
    );
  }
}

class ProgressNotice extends StatelessWidget {
  const ProgressNotice(this.text, {super.key, this.warning = false});
  final String text;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: warning ? const Color(0xFFFFF3D9) : changSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline,
          size: 21,
          color: warning ? const Color(0xFF9B6200) : changBlue,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: const TextStyle(color: changInk)),
        ),
      ],
    ),
  );
}

class LearningError extends StatelessWidget {
  const LearningError(this.message, {super.key, this.onRetry});
  final String? message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: ProgressNotice(message!, warning: true),
              ),
              if (onRetry != null)
                TextButton(
                  onPressed: onRetry,
                  child: const Text('Thử lưu lại'),
                ),
            ],
          ),
        );
}

class ProgressMeter extends StatelessWidget {
  const ProgressMeter({
    super.key,
    required this.current,
    required this.target,
    this.unit = '',
  });
  final double current, target;
  final String unit;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 16,
        runSpacing: 8,
        children: [
          Text(
            '${quantityLabel(current)}/${quantityLabel(target)}${unit.isEmpty ? '' : ' $unit'}',
            style: const TextStyle(
              color: changInk,
              fontSize: 23,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            '${goalPercent(current, target)}%',
            style: const TextStyle(
              color: changInk,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: LinearProgressIndicator(
          minHeight: 10,
          value: target <= 0 ? 0 : (current / target).clamp(0, 1),
          color: changBlue,
          backgroundColor: const Color(0xFFE3EDF5),
          semanticsLabel: 'Tiến độ',
        ),
      ),
    ],
  );
}

class ProgressPicker extends StatelessWidget {
  const ProgressPicker(
    this.label,
    this.value, {
    super.key,
    this.onTap,
    this.icon = Icons.expand_more,
  });
  final String label, value;
  final VoidCallback? onTap;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: const TextStyle(color: changInk, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 7),
        OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.all(13),
            minimumSize: const Size(48, 48),
            side: const BorderSide(color: changBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(value)),
            ],
          ),
        ),
      ],
    ),
  );
}

class LearningMascot extends StatelessWidget {
  const LearningMascot(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => FeatureCard(
    color: const Color(0xFFFFF9E9),
    child: Column(
      children: [
        Companion(
          child: SvgPicture.asset(
            'assets/mascot/reading.svg',
            width: 110,
            height: 110,
            semanticsLabel: 'Linh vật Chặng đọc sách',
          ),
        ),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: changInk,
            fontWeight: FontWeight.w700,
            fontSize: 17,
          ),
        ),
      ],
    ),
  );
}

const weekdayNames = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
String weekdaysLabel(List<int> days) => days.length == 7
    ? 'Hằng ngày'
    : days.map((d) => weekdayNames[d - 1]).join(', ');

class WeekdaySelector extends StatelessWidget {
  const WeekdaySelector({super.key, required this.days, this.onChanged});
  final List<int> days;
  final ValueChanged<List<int>>? onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 7,
    runSpacing: 8,
    children: [
      for (var i = 1; i <= 7; i++)
        FilterChip(
          label: Text(weekdayNames[i - 1]),
          selected: days.contains(i),
          onSelected: onChanged == null
              ? null
              : (value) {
                  final next = [...days];
                  if (value) {
                    next.add(i);
                  } else {
                    next.remove(i);
                  }
                  next.sort();
                  onChanged!(next);
                },
          selectedColor: changSoft,
          checkmarkColor: changBlue,
        ),
    ],
  );
}

class WeekDatePicker extends StatelessWidget {
  const WeekDatePicker({super.key, required this.day, required this.onChanged});
  final DateTime day;
  final ValueChanged<DateTime> onChanged;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      return Wrap(
        spacing: 4,
        runSpacing: 8,
        children: [
          for (var i = 0; i < 7; i++)
            SizedBox(
              width: (width - 24) / 7,
              child: TextButton(
                onPressed: () => onChanged(studyNextDay(studyWeek(day), i)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  minimumSize: const Size(32, 48),
                  backgroundColor:
                      studyNextDay(studyWeek(day), i) == studyDay(day)
                      ? changSoft
                      : Colors.white,
                ),
                child: Column(
                  children: [
                    Text(weekdayNames[i], style: const TextStyle(fontSize: 12)),
                    Text(
                      '${studyNextDay(studyWeek(day), i).day}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
