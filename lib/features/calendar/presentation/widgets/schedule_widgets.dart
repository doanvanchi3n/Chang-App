import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/widgets/app_layout.dart';
import '../../../../app/widgets/desktop_top_bar.dart';
import '../../../../app/widgets/feature_surface.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_dimensions.dart';
import '../../../notifications/presentation/notification_bell.dart';
import '../../domain/schedule_event.dart';

class CalendarSurface extends StatelessWidget {
  const CalendarSurface({
    super.key,
    required this.title,
    required this.child,
    required this.onBack,
    this.desktopBackLabel = 'Quay lại',
    this.onNavigate,
    this.onTapNotifications,
  });

  final String title;
  final String desktopBackLabel;
  final Widget child;
  final VoidCallback onBack;
  final ValueChanged<String>? onNavigate;
  final VoidCallback? onTapNotifications;

  @override
  Widget build(BuildContext context) {
    final isDesktop = AppLayout.isDesktop(context);
    if (isDesktop) {
      void go(String path) {
        if (onNavigate != null) {
          onNavigate!(path);
        } else {
          GoRouter.maybeOf(context)?.go(path);
        }
      }

      return Scaffold(
        backgroundColor: AppColors.page,
        body: Column(
          children: [
            DesktopTopBar(
              activeTab: DesktopNavTab.calendar,
              onTapHome: () => go('/'),
              onTapTasks: () => go('/tasks'),
              onTapCalendar: () => go('/calendar'),
              notificationAction: onTapNotifications == null
                  ? null
                  : NotificationBell(onPressed: onTapNotifications!),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppLayout.maxDesktopWidth,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.s24,
                        AppSpacing.s24,
                        AppSpacing.s24,
                        AppSpacing.s40,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: onBack,
                              style: TextButton.styleFrom(
                                foregroundColor: changBlue,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 8,
                                ),
                              ),
                              icon: const Icon(Icons.chevron_left, size: 20),
                              label: Text(
                                desktopBackLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          child,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: onBack,
          icon: const Icon(Icons.chevron_left, color: changInk),
        ),
        titleSpacing: 0,
        title: Text(
          title,
          style: const TextStyle(
            color: changInk,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: changBorder),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppLayout.maxFormWidth,
              ),
              child: Padding(
                padding: AppLayout.pagePadding(context, bottom: 28),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DashedBox extends StatelessWidget {
  const DashedBox({
    super.key,
    required this.child,
    required this.borderColor,
    required this.backgroundColor,
    this.borderRadius = 14,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
  });

  final Widget child;
  final Color borderColor;
  final Color backgroundColor;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return CustomPaint(
      painter: _DashedRRectPainter(color: borderColor, radius: borderRadius),
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(0.7);
    final path = Path()..addRRect(rrect);
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class ScheduleNotice extends StatelessWidget {
  const ScheduleNotice(
    this.text, {
    super.key,
    this.warning = false,
    this.info = false,
  });

  final String text;
  final bool warning;
  final bool info;

  @override
  Widget build(BuildContext context) {
    final (bg, border, iconColor, icon) = warning
        ? (
            const Color(0xFFFFF4DA),
            const Color(0xFFF3D48B),
            const Color(0xFFAA6500),
            Icons.warning_amber_rounded,
          )
        : info
        ? (
            const Color(0xFFEFF6FF),
            changBorder,
            changBlue,
            Icons.info_outline_rounded,
          )
        : (
            const Color(0xFFE3F7EE),
            const Color(0xFFB5E3CC),
            const Color(0xFF12805C),
            Icons.check_circle_rounded,
          );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: changInk,
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void showScheduleSavedSnackBar(
  BuildContext context, {
  required String title,
  required DateTime start,
  required DateTime end,
  int reminderMinutes = 0,
  VoidCallback? onOpenCalendar,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  final reminderText = reminderMinutes > 0
      ? ' · Nhắc trước $reminderMinutes phút'
      : '';
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 4),
      content: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            color: Color(0xFF4ADE80),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đã thêm vào lịch: $title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${scheduleRange(start, end)} · ${scheduleDate(start)}$reminderText',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFFDCE9FA),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      action: onOpenCalendar == null
          ? null
          : SnackBarAction(label: 'Xem lịch', onPressed: onOpenCalendar),
    ),
  );
}

class ScheduleTimeline extends StatelessWidget {
  const ScheduleTimeline({
    super.key,
    required this.events,
    required this.day,
    this.proposed,
    this.onSlot,
    this.showNowIndicator = false,
  });

  final List<ScheduleEvent> events;
  final DateTime day;
  final ScheduleEvent? proposed;
  final ValueChanged<ScheduleSlot>? onSlot;
  final bool showNowIndicator;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final midnight = scheduleDay(day);
    final tomorrow = DateTime(day.year, day.month, day.day + 1);
    final visible = events
        .where(
          (e) => e.overlaps(
            midnight,
            proposed != null && proposed!.end.isAfter(tomorrow)
                ? proposed!.end
                : tomorrow,
          ),
        )
        .toList();
    final all = [...visible, ?proposed]
      ..sort((a, b) => a.start.compareTo(b.start));
    final firstStart = all.isEmpty ? midnight : all.first.start;
    final from = proposed == null || all.isEmpty
        ? midnight
        : firstStart.isBefore(midnight)
        ? midnight
        : firstStart;
    final until = proposed == null || all.isEmpty
        ? tomorrow
        : all.map((e) => e.end).reduce((a, b) => a.isAfter(b) ? a : b);
    final gaps = freeScheduleSlots(
      all,
      from,
      until,
    ).where((s) => s.minutes >= 5);
    final proposedConflict =
        proposed != null &&
        visible.any((e) => e.overlaps(proposed!.start, proposed!.end));
    final rows = <_TimelineRowData>[
      for (final event in all)
        _TimelineRowData(
          start: event.start,
          end: event.end,
          title: event.title,
          isProposed: event.id == proposed?.id,
          isConflicting: event.id == proposed?.id && proposedConflict,
        ),
      for (final gap in gaps)
        _TimelineRowData(
          start: gap.start,
          end: gap.end,
          title: 'Chưa có lịch',
          slot: gap,
        ),
    ]..sort((a, b) => a.start.compareTo(b.start));

    final isToday = scheduleDay(now) == midnight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final compact = constraints.maxWidth < 330 || scale > 1.35;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showNowIndicator && isToday) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEFEA),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFF6C7BA)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFFD94A38),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Hiện tại: ${scheduleClock(now)} · Chọn khoảng trống bên dưới để xếp lịch.',
                        style: const TextStyle(
                          color: Color(0xFF8C2F23),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            for (var i = 0; i < rows.length; i++)
              _TimelineRow(
                row: rows[i],
                isFirst: i == 0,
                isLast: i == rows.length - 1,
                compact: compact,
                now: now,
                onSlot: onSlot,
              ),
          ],
        );
      },
    );
  }
}

class _TimelineRowData {
  const _TimelineRowData({
    required this.start,
    required this.end,
    required this.title,
    this.isProposed = false,
    this.isConflicting = false,
    this.slot,
  });

  final DateTime start;
  final DateTime end;
  final String title;
  final bool isProposed;
  final bool isConflicting;
  final ScheduleSlot? slot;
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.row,
    required this.isFirst,
    required this.isLast,
    required this.compact,
    required this.now,
    this.onSlot,
  });

  final _TimelineRowData row;
  final bool isFirst;
  final bool isLast;
  final bool compact;
  final DateTime now;
  final ValueChanged<ScheduleSlot>? onSlot;

  @override
  Widget build(BuildContext context) {
    final isSlot = row.slot != null;
    final canTap = isSlot && onSlot != null && row.end.isAfter(now);
    final isPastSlot = isSlot && !row.end.isAfter(now);

    final rangeText = scheduleRange(row.start, row.end);
    final dotColor = row.isProposed
        ? (row.isConflicting
              ? const Color(0xFFD97706)
              : const Color(0xFFF59E0B))
        : isSlot
        ? Colors.white
        : changBlue;
    final dotBorderColor = isSlot ? const Color(0xFF94A3B8) : dotColor;

    final badgeText = row.isProposed
        ? (row.isConflicting ? 'Trùng giờ' : 'Dự kiến thêm')
        : isSlot
        ? (canTap ? 'Xếp việc vào đây' : (isPastSlot ? 'Đã qua' : null))
        : 'Đã có';

    final (badgeBg, badgeFg) = row.isProposed
        ? (
            row.isConflicting
                ? const Color(0xFFFEE2B3)
                : const Color(0xFFFDE9B8),
            const Color(0xFF92400E),
          )
        : isSlot
        ? (changSoft, changBlue)
        : (const Color(0xFFD6E9FF), const Color(0xFF0B4DB8));

    Widget? badge;
    if (badgeText != null) {
      badge = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isPastSlot ? const Color(0xFFF1F5F9) : badgeBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canTap) ...[
              Icon(Icons.add_circle_outline, size: 14, color: badgeFg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                badgeText,
                style: TextStyle(
                  color: isPastSlot ? changMuted : badgeFg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final titleStyle = TextStyle(
      color: isSlot ? changMuted : changInk,
      fontSize: 14.5,
      fontWeight: isSlot ? FontWeight.w500 : FontWeight.w700,
      fontStyle: isSlot ? FontStyle.italic : FontStyle.normal,
    );

    final cardContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (compact) ...[
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: dotBorderColor, width: 1.5),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  rangeText,
                  style: const TextStyle(
                    color: changInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(row.title, style: titleStyle),
            ?badge,
          ],
        ),
      ],
    );

    final card = row.isProposed || isSlot
        ? DashedBox(
            borderColor: row.isProposed
                ? (row.isConflicting
                      ? const Color(0xFFD97706)
                      : const Color(0xFFF2B84B))
                : changBorder,
            backgroundColor: row.isProposed
                ? const Color(0xFFFFF8E1)
                : const Color(0xFFFAFCFF),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: canTap ? () => onSlot!(row.slot!) : null,
            child: cardContent,
          )
        : Material(
            color: const Color(0xFFEAF3FF),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFC5DDFC)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: cardContent,
            ),
          );

    if (compact) {
      return Padding(
        padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
        child: card,
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 96,
              child: Padding(
                padding: const EdgeInsets.only(top: 13),
                child: Text(
                  rangeText,
                  style: const TextStyle(
                    color: changInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 24,
              child: Column(
                children: [
                  SizedBox(
                    height: 15,
                    child: isFirst
                        ? null
                        : const VerticalDivider(
                            width: 1,
                            thickness: 1.5,
                            color: changBorder,
                          ),
                  ),
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: dotBorderColor, width: 1.5),
                    ),
                  ),
                  Expanded(
                    child: isLast
                        ? const SizedBox.shrink()
                        : const VerticalDivider(
                            width: 1,
                            thickness: 1.5,
                            color: changBorder,
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(child: card),
          ],
        ),
      ),
    );
  }
}
