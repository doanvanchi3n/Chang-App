import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/widgets/adaptive_content.dart';
import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/data/learning_repository.dart';
import '../../progress/presentation/learning_write_state.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../domain/study_habit.dart';
import 'habit_form_page.dart';

String habitStateLabel(HabitDayState state) => switch (state) {
  HabitDayState.completed => 'Đã làm',
  HabitDayState.today => 'Chưa ghi nhận',
  HabitDayState.missed => 'Chưa ghi nhận',
  HabitDayState.rest => 'Không lên lịch',
  HabitDayState.future => 'Chưa đến',
  HabitDayState.beforeStart => 'Chưa bắt đầu',
};
Color habitStateColor(HabitDayState state) => switch (state) {
  HabitDayState.completed => const Color(0xFF14835E),
  HabitDayState.today => changBlue,
  HabitDayState.missed => const Color(0xFFA87522),
  _ => changMuted,
};
IconData habitStateIcon(HabitDayState state) => switch (state) {
  HabitDayState.completed => Icons.check_circle,
  HabitDayState.today => Icons.radio_button_unchecked,
  HabitDayState.future => Icons.schedule,
  _ => Icons.remove_circle_outline,
};

class HabitDetailPage extends ConsumerStatefulWidget {
  const HabitDetailPage({super.key, required this.habitId});
  final String habitId;
  @override
  ConsumerState<HabitDetailPage> createState() => _HabitDetailPageState();
}

class _HabitDetailPageState extends ConsumerState<HabitDetailPage>
    with LearningWriteState {
  late DateTime _selected, _month;
  @override
  void initState() {
    super.initState();
    _selected = studyToday();
    _month = DateTime(_selected.year, _selected.month);
  }

  Future<void> _check(
    StudyHabit habit,
    DateTime day,
    bool done, {
    bool undo = true,
  }) async {
    if (locked) return;
    final ok = await changeLearning('habit_check', habit.id, {
      'date': studyDateKey(day),
      'done': done,
    });
    if (!mounted || !ok) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        content: Text(
          done
              ? 'Đã thực hiện · ${habit.title}'
              : 'Đã hoàn tác ghi nhận ngày ${studyDateLabel(day)}.',
        ),
        action: done && undo
            ? SnackBarAction(
                label: 'Hoàn tác',
                onPressed: () => _check(habit, day, false, undo: false),
              )
            : null,
      ),
    );
  }

  Future<void> _undoLog(StudyHabit habit, HabitLog log) async {
    final yes = await showChangConfirmation(
      context,
      title: 'Hoàn tác lần thực hiện này?',
      message:
          'Bỏ ghi nhận ngày ${studyDateLabel(log.date)}. Các ngày khác được giữ nguyên.',
      confirmLabel: 'Hoàn tác',
    );
    if (mounted && yes) await _check(habit, log.date, false);
  }

  @override
  Widget build(BuildContext context) {
    final habits = ref.watch(habitListProvider);
    final today = ref.watch(learningTodayProvider);
    return PopScope(
      canPop: leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leaveLearning('/progress?tab=habits');
      },
      child: ProgressSurface(
        title: 'Chi tiết thói quen',
        onBack: () => leaveLearning('/progress?tab=habits'),
        onNavigate: (path) => leaveLearning('/progress?tab=habits', path: path),
        child: habits.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Column(
            children: [
              const ProgressNotice(
                'Chưa tải được thói quen. Kiểm tra kết nối và file SQL FEAT-21–26.',
                warning: true,
              ),
              TextButton(
                onPressed: () => ref.invalidate(habitListProvider),
                child: const Text('Tải lại'),
              ),
            ],
          ),
          data: (items) {
            final h = items.where((h) => h.id == widget.habitId).firstOrNull;
            if (h == null) {
              return const ProgressNotice(
                'Thói quen không còn tồn tại.',
                warning: true,
              );
            }
            final state = h.stateOn(_selected, today);
            final canCheck =
                !_selected.isAfter(today) &&
                !locked &&
                (state == HabitDayState.completed || h.scheduledOn(_selected));
            final streaks = h.streaks(today);
            final weekLogs = h.logs
                .where(
                  (l) =>
                      !l.date.isBefore(studyWeek(_selected)) &&
                      l.date.isBefore(studyNextDay(studyWeek(_selected), 7)),
                )
                .length;
            final history = [...h.logs]
              ..sort((a, b) => b.date.compareTo(a.date));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  h.title,
                  style: const TextStyle(
                    color: changInk,
                    fontSize: 29,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${weekdaysLabel(h.days)} · ${h.reminder == null ? 'Không nhắc' : 'Nhắc ${h.reminder}'}',
                      style: const TextStyle(color: changMuted),
                    ),
                    OutlinedButton.icon(
                      onPressed: locked
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => HabitFormPage(habit: h),
                              ),
                            ),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Chỉnh sửa'),
                    ),
                  ],
                ),
                LearningError(
                  writeError,
                  onRetry: pending != null && !saving ? retryLearning : null,
                ),
                const SizedBox(height: 20),
                AdaptiveColumns(
                  primaryFlex: 2,
                  secondaryFlex: 1,
                  minPaneWidth: 280,
                  primary: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FeatureCard(
                        color: changSoft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${_selected == today ? 'Hôm nay, ' : ''}${studyDateLabel(_selected)}',
                              style: const TextStyle(
                                color: changInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              habitStateLabel(state),
                              style: const TextStyle(
                                color: changInk,
                                fontSize: 25,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FeatureButton(
                              state == HabitDayState.completed
                                  ? 'Hoàn tác'
                                  : 'Đánh dấu đã làm',
                              key: const ValueKey('habit-detail-check'),
                              onPressed: canCheck
                                  ? () => _check(
                                      h,
                                      _selected,
                                      state != HabitDayState.completed,
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      FeatureCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                Text(
                                  'Tuần ${studyDateLabel(studyWeek(_selected))}',
                                  style: const TextStyle(
                                    color: changInk,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 19,
                                  ),
                                ),
                                Text(
                                  '$weekLogs lần đã thực hiện tuần này',
                                  style: const TextStyle(color: changMuted),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            WeekDatePicker(
                              day: _selected,
                              onChanged: (day) =>
                                  setState(() => _selected = day),
                            ),
                            const SizedBox(height: 12),
                            AdaptiveCardGrid(
                              minCardWidth: 110,
                              maxColumns: 7,
                              spacing: 8,
                              children: [
                                for (var i = 0; i < 7; i++)
                                  _HabitDayCard(
                                    habit: h,
                                    day: studyNextDay(studyWeek(_selected), i),
                                    today: today,
                                    onTap: () => setState(
                                      () => _selected = studyNextDay(
                                        studyWeek(_selected),
                                        i,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      FeatureCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 10,
                              children: [
                                const Text(
                                  'Chuỗi ngày & lịch tháng',
                                  style: TextStyle(
                                    color: changInk,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Tháng trước',
                                      onPressed: () => setState(
                                        () => _month = DateTime(
                                          _month.year,
                                          _month.month - 1,
                                        ),
                                      ),
                                      icon: const Icon(Icons.chevron_left),
                                    ),
                                    Text('${_month.month}/${_month.year}'),
                                    IconButton(
                                      tooltip: 'Tháng sau',
                                      onPressed: () => setState(
                                        () => _month = DateTime(
                                          _month.year,
                                          _month.month + 1,
                                        ),
                                      ),
                                      icon: const Icon(Icons.chevron_right),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            HabitMonthGrid(
                              habit: h,
                              month: _month,
                              today: today,
                              onDay: (day) => setState(() => _selected = day),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 16,
                              runSpacing: 10,
                              children: [
                                Text(
                                  'Chuỗi hiện tại: ${streaks.current} lần',
                                  style: const TextStyle(
                                    color: changInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text('Dài nhất: ${streaks.longest} lần'),
                                Text(
                                  'Tỷ lệ tháng: ${(h.adherence(_month, today) * 100).round()}%',
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            const ProgressNotice(
                              'Ngày nghỉ theo kế hoạch không làm đứt chuỗi. Hôm nay chưa ghi nhận vẫn có thời gian để thực hiện.',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      FeatureCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Lịch sử thực hiện',
                              style: TextStyle(
                                color: changInk,
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (history.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 20),
                                child: Text('Chưa có lần thực hiện nào.'),
                              ),
                            for (final log in history) ...[
                              const Divider(height: 22),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.check_circle,
                                    color: Color(0xFF14835E),
                                    size: 22,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '${studyDateLabel(log.date)} · Đã thực hiện lúc ${studyClock(log.loggedAt)}',
                                    ),
                                  ),
                                  IconButton(
                                    tooltip:
                                        'Sửa ghi nhận ngày ${studyDateLabel(log.date)}',
                                    onPressed: locked
                                        ? null
                                        : () => _undoLog(h, log),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  secondary: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FeatureCard(
                        color: const Color(0xFFFFF9E9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Cài đặt thói quen',
                              style: TextStyle(
                                color: changInk,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 20),
                            const Text(
                              'Lịch thực hiện',
                              style: TextStyle(color: changMuted),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              weekdaysLabel(h.days),
                              style: const TextStyle(
                                color: changInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Divider(height: 30),
                            Text(
                              '${h.minutes} phút mỗi lần',
                              style: const TextStyle(
                                color: changInk,
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Divider(height: 30),
                            Text('Bắt đầu ${studyDateLabel(h.startDate)}'),
                            const Divider(height: 30),
                            Text(
                              h.reminder == null
                                  ? 'Đã tắt nhắc'
                                  : 'Nhắc lúc ${h.reminder} (UTC+7)',
                            ),
                            TextButton(
                              onPressed: locked
                                  ? null
                                  : () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => HabitFormPage(habit: h),
                                      ),
                                    ),
                              child: const Text('Chỉnh sửa lịch nhắc'),
                            ),
                            if (h.goalId != null)
                              const ProgressNotice(
                                'Thói quen có liên kết mục tiêu. Điểm danh không tự cộng tiến độ số lượng.',
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      const LearningMascot(
                        'Một lần thực hiện cũng đáng ghi nhận. Bỏ lỡ một ngày không xóa lịch sử của bạn.',
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HabitDayCard extends StatelessWidget {
  const _HabitDayCard({
    required this.habit,
    required this.day,
    required this.today,
    required this.onTap,
  });
  final StudyHabit habit;
  final DateTime day, today;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final state = habit.stateOn(day, today);
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.all(12),
        backgroundColor: state == HabitDayState.completed
            ? const Color(0xFFE8F7ED)
            : const Color(0xFFF5F9FD),
      ),
      child: Column(
        children: [
          Text(
            '${weekdayNames[day.weekday - 1]} ${day.day}',
            style: const TextStyle(
              color: changInk,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Icon(habitStateIcon(state), color: habitStateColor(state)),
          const SizedBox(height: 8),
          Text(
            habitStateLabel(state),
            textAlign: TextAlign.center,
            style: TextStyle(color: habitStateColor(state), fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class HabitMonthGrid extends StatelessWidget {
  const HabitMonthGrid({
    super.key,
    required this.habit,
    required this.month,
    required this.today,
    required this.onDay,
  });
  final StudyHabit habit;
  final DateTime month, today;
  final ValueChanged<DateTime> onDay;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = DateTime(month.year, month.month + 1, 0).day;
      final offset = DateTime(month.year, month.month).weekday - 1;
      final width = (constraints.maxWidth - 18) / 7;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 3,
            children: [
              for (final day in weekdayNames)
                SizedBox(
                  width: width,
                  child: Text(
                    day,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: changMuted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 3,
            runSpacing: 5,
            children: [
              for (var i = 0; i < offset; i++)
                SizedBox(width: width, height: 30),
              for (var i = 1; i <= count; i++)
                Builder(
                  builder: (context) {
                    final date = DateTime(month.year, month.month, i);
                    final state = habit.stateOn(date, today);
                    return SizedBox(
                      width: width,
                      child: Tooltip(
                        message:
                            '${studyDateLabel(date)} · ${habitStateLabel(state)}',
                        child: Semantics(
                          label:
                              '${studyDateLabel(date)} · ${habitStateLabel(state)}',
                          button: true,
                          child: InkWell(
                            onTap: () => onDay(date),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                color: state == HabitDayState.completed
                                    ? const Color(0xFFE0F5E9)
                                    : state == HabitDayState.rest ||
                                          state == HabitDayState.beforeStart
                                    ? const Color(0xFFF1F3F5)
                                    : changSoft,
                                border: Border.all(
                                  color: date == today
                                      ? changBlue
                                      : Colors.transparent,
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    '$i',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: changInk,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Icon(
                                    habitStateIcon(state),
                                    size: 16,
                                    color: habitStateColor(state),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              for (final state in [
                HabitDayState.completed,
                HabitDayState.missed,
                HabitDayState.rest,
                HabitDayState.future,
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      habitStateIcon(state),
                      size: 16,
                      color: habitStateColor(state),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        habitStateLabel(state),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      );
    },
  );
}
