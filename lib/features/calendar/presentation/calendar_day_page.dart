import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/widgets/adaptive_navigation_frame.dart';
import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/desktop_top_bar.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../app/widgets/main_navigation.dart';
import '../../../theme/app_colors.dart';
import '../../notifications/presentation/notification_bell.dart';
import '../data/schedule_repository.dart';
import '../domain/schedule_event.dart';
import 'schedule_task_page.dart';
import 'widgets/schedule_widgets.dart';

class CalendarDayPage extends ConsumerStatefulWidget {
  const CalendarDayPage({super.key, this.initialDay});
  final DateTime? initialDay;

  @override
  ConsumerState<CalendarDayPage> createState() => _CalendarDayPageState();
}

class _CalendarDayPageState extends ConsumerState<CalendarDayPage> {
  late DateTime _day;

  @override
  void initState() {
    super.initState();
    _day = scheduleDay(widget.initialDay ?? DateTime.now());
  }

  Future<void> _chooseDay() async {
    final day = await showChangDate(
      context,
      initial: _day,
      firstDate: DateTime(2000),
      title: 'Chọn ngày xem lịch',
      confirmLabel: 'Xem ngày này',
    );
    if (day != null && mounted) setState(() => _day = scheduleDay(day));
  }

  Future<void> _schedule([ScheduleSlot? slot]) async {
    final now = DateTime.now();
    final next = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      (now.minute ~/ 5 + 1) * 5,
    );
    var start = slot?.start ?? DateTime(_day.year, _day.month, _day.day, 8);
    if (slot != null &&
        slot.start.hour == 0 &&
        slot.start.minute == 0 &&
        slot.end.difference(slot.start).inHours >= 10) {
      final morning = DateTime(_day.year, _day.month, _day.day, 8);
      if (!morning.isBefore(next) &&
          !morning.add(const Duration(minutes: 25)).isAfter(slot.end)) {
        start = morning;
      }
    }
    if (start.isBefore(next)) start = next;
    final available = slot?.end.difference(start).inMinutes;
    if (available != null && available < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Khoảng trống này đã qua. Hãy chọn giờ khác.'),
        ),
      );
      return;
    }
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ScheduleTaskPage(
          initialStart: start,
          initialDuration: available != null && available < 25 ? available : 25,
          onSaved: (scheduledStart) {
            if (mounted) {
              setState(() => _day = scheduleDay(scheduledStart));
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(scheduleEventsProvider(_day));
    final desktop = AppLayout.isDesktop(context);
    final today = scheduleDay(DateTime.now());
    final isToday = _day == today;
    void go(String path) => context.go(path);

    return Scaffold(
      backgroundColor: desktop ? AppColors.page : Colors.white,
      bottomNavigationBar: AppLayout.isMobile(context)
          ? MainNavigation(
              inboxActive: false,
              calendarActive: true,
              onHome: () => go('/'),
              onInbox: () => go('/tasks'),
              onCalendar: () {},
            )
          : null,
      body: AdaptiveNavigationFrame(
        workSelected: false,
        calendarSelected: true,
        onHome: () => go('/'),
        onWork: () => go('/tasks'),
        onCalendar: () {},
        child: Column(
          children: [
            if (desktop)
              DesktopTopBar(
                activeTab: DesktopNavTab.calendar,
                onTapHome: () => go('/'),
                onTapTasks: () => go('/tasks'),
                onTapCalendar: () {},
                onRefresh: () => ref.invalidate(scheduleEventsProvider(_day)),
                notificationAction: NotificationBell(
                  onPressed: () => context.push('/notifications'),
                ),
              ),
            Expanded(
              child: SafeArea(
                top: !desktop,
                child: RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(scheduleEventsProvider(_day));
                    await ref.read(scheduleEventsProvider(_day).future);
                  },
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppLayout.maxFormWidth,
                        ),
                        child: Padding(
                          padding: AppLayout.pagePadding(context),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Lịch học tập',
                                      style: TextStyle(
                                        color: changInk,
                                        fontSize: 28,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (!desktop)
                                    NotificationBell(
                                      onPressed: () =>
                                          context.push('/notifications'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Chọn khoảng trống để xếp công việc vào lịch.',
                                style: TextStyle(color: changMuted),
                              ),
                              const SizedBox(height: 18),
                              Wrap(
                                spacing: 8,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  IconButton(
                                    tooltip: 'Ngày trước',
                                    onPressed: () => setState(
                                      () => _day = DateTime(
                                        _day.year,
                                        _day.month,
                                        _day.day - 1,
                                      ),
                                    ),
                                    icon: const Icon(Icons.chevron_left),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _chooseDay,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: changInk,
                                      backgroundColor: Colors.white,
                                      side: const BorderSide(
                                        color: changBorder,
                                      ),
                                      minimumSize: const Size(48, 44),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.calendar_month_outlined,
                                      color: changBlue,
                                    ),
                                    label: Text(
                                      scheduleDate(_day),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Ngày sau',
                                    onPressed: () => setState(
                                      () => _day = DateTime(
                                        _day.year,
                                        _day.month,
                                        _day.day + 1,
                                      ),
                                    ),
                                    icon: const Icon(Icons.chevron_right),
                                  ),
                                  if (!isToday)
                                    TextButton(
                                      onPressed: () =>
                                          setState(() => _day = today),
                                      child: const Text('Hôm nay'),
                                    ),
                                  FilledButton.icon(
                                    onPressed: _schedule,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: changBlue,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(48, 44),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(Icons.add),
                                    label: const Text('Xếp công việc'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              _WeeklyDateStrip(
                                selectedDay: _day,
                                today: today,
                                onSelectDay: (d) => setState(() => _day = d),
                              ),
                              const SizedBox(height: 18),
                              events.when(
                                loading: () => const Padding(
                                  padding: EdgeInsets.all(32),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                ),
                                error: (_, _) => FeatureCard(
                                  child: Column(
                                    children: [
                                      const Text(
                                        'Chưa tải được lịch. Kiểm tra kết nối và thử lại.',
                                      ),
                                      TextButton(
                                        onPressed: () => ref.invalidate(
                                          scheduleEventsProvider(_day),
                                        ),
                                        child: const Text('Tải lại lịch'),
                                      ),
                                    ],
                                  ),
                                ),
                                data: (data) {
                                  final dayEvents = data
                                      .where(
                                        (e) => e.overlaps(
                                          _day,
                                          DateTime(
                                            _day.year,
                                            _day.month,
                                            _day.day + 1,
                                          ),
                                        ),
                                      )
                                      .toList();
                                  return FeatureCard(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          alignment: WrapAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              'Lịch ngày ${scheduleShortDate(_day)}',
                                              style: const TextStyle(
                                                color: changInk,
                                                fontSize: 19,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: changSoft,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                dayEvents.isEmpty
                                                    ? 'Trống cả ngày'
                                                    : '${dayEvents.length} lịch đã xếp',
                                                style: const TextStyle(
                                                  color: changBlue,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 16),
                                        ScheduleTimeline(
                                          events: data,
                                          day: _day,
                                          onSlot: _schedule,
                                          showNowIndicator: true,
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeklyDateStrip extends StatelessWidget {
  const _WeeklyDateStrip({
    required this.selectedDay,
    required this.today,
    required this.onSelectDay,
  });

  final DateTime selectedDay;
  final DateTime today;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final monday = DateTime(
      selectedDay.year,
      selectedDay.month,
      selectedDay.day - (selectedDay.weekday - 1),
    );
    const labels = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final scrollable = constraints.maxWidth < 360 || scale > 1.3;
        final items = [
          for (var i = 0; i < 7; i++)
            Builder(
              builder: (context) {
                final day = DateTime(monday.year, monday.month, monday.day + i);
                final selected = day == selectedDay;
                final isToday = day == today;
                final item = Material(
                  color: selected ? changBlue : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: selected
                          ? changBlue
                          : isToday
                          ? const Color(0xFF8CBAFF)
                          : changBorder,
                      width: isToday && !selected ? 1.5 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onSelectDay(day),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            labels[i],
                            style: TextStyle(
                              color: selected ? Colors.white : changMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${day.day}',
                            style: TextStyle(
                              color: selected ? Colors.white : changInk,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isToday
                                  ? (selected ? Colors.white : changBlue)
                                  : Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
                if (scrollable) {
                  return Padding(
                    padding: EdgeInsets.only(right: i < 6 ? 8 : 0),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 52),
                      child: item,
                    ),
                  );
                }
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i < 6 ? 8 : 0),
                    child: item,
                  ),
                );
              },
            ),
        ];

        if (scrollable) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: items),
          );
        }
        return Row(children: items);
      },
    );
  }
}
