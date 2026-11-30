import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/widgets/adaptive_content.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../goals/domain/study_goal.dart';
import '../../goals/presentation/goal_detail_page.dart';
import '../../goals/presentation/goal_form_page.dart';
import '../../habits/domain/study_habit.dart';
import '../../habits/presentation/habit_detail_page.dart';
import '../../habits/presentation/habit_form_page.dart';
import '../data/learning_repository.dart';
import '../../statistics/presentation/statistics_page.dart';
import 'learning_write_state.dart';
import 'widgets/progress_widgets.dart';

class ProgressPage extends ConsumerStatefulWidget {
  const ProgressPage({super.key, this.initialTab = 'goals'});
  final String initialTab;
  @override
  ConsumerState<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends ConsumerState<ProgressPage>
    with LearningWriteState {
  late bool _habits;
  DateTime? _day, _week;
  @override
  void initState() {
    super.initState();
    _habits = widget.initialTab == 'habits';
  }

  Future<void> _create() async {
    final start = await Navigator.push<DateTime>(
      context,
      MaterialPageRoute(
        builder: (_) => _habits ? const HabitFormPage() : const GoalFormPage(),
      ),
    );
    if (start != null && mounted) {
      setState(() {
        if (_habits) {
          _day = start;
        } else {
          _week = studyWeek(start);
        }
      });
    }
  }

  Future<void> _check(StudyHabit h, DateTime day, bool done) async {
    if (locked) return;
    final ok = await changeLearning('habit_check', h.id, {
      'date': studyDateKey(day),
      'done': done,
    });
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        content: Text(
          done ? 'Đã thực hiện · ${h.title}' : 'Đã hoàn tác · ${h.title}',
        ),
        action: done
            ? SnackBarAction(
                label: 'Hoàn tác',
                onPressed: () => _check(h, day, false),
              )
            : null,
      ),
    );
  }

  Future<void> _pickDay(DateTime selected) async {
    final date = await showChangDate(
      context,
      now: studyToday(),
      initial: selected,
      firstDate: DateTime(2000),
      title: _habits ? 'Chọn ngày xem thói quen' : 'Chọn tuần xem mục tiêu',
    );
    if (date != null && mounted) {
      setState(() {
        if (_habits) {
          _day = date;
        } else {
          _week = studyWeek(date);
        }
      });
    }
  }

  void _moveDate(DateTime date, int direction) => setState(() {
    if (_habits) {
      _day = studyNextDay(date, direction);
    } else {
      _week = studyNextDay(date, direction * 7);
    }
  });
  @override
  Widget build(BuildContext context) {
    final today = ref.watch(learningTodayProvider);
    final selected = _habits ? _day ?? today : _week ?? studyWeek(today);
    final title = _habits ? 'Thói quen hôm nay' : 'Mục tiêu học tập';
    final dateLabel = _habits
        ? studyDateLabel(selected)
        : 'Tuần ${studyDateLabel(selected)} – ${studyDateLabel(studyNextDay(selected, 6))}';
    return PopScope(
      canPop: leaving || !locked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leaveLearning('/');
      },
      child: ProgressSurface(
        title: title,
        navigation: true,
        onNavigate: (path) => leaveLearning('/progress', path: path),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                ChoiceChip(
                  label: const Text('Mục tiêu'),
                  selected: !_habits,
                  selectedColor: changSoft,
                  onSelected: locked
                      ? null
                      : (_) => setState(() => _habits = false),
                ),
                ChoiceChip(
                  label: const Text('Thói quen'),
                  selected: _habits,
                  selectedColor: changSoft,
                  onSelected: locked
                      ? null
                      : (_) => setState(() => _habits = true),
                ),
                ActionChip(
                  label: const Text('Thống kê'),
                  onPressed: locked
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const StatisticsPage(),
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              _habits
                  ? 'Xây dựng thói quen tốt, từng ngày một.'
                  : 'Chọn điều bạn muốn tiến gần hơn mỗi ngày.',
              style: const TextStyle(color: changMuted, fontSize: 17),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: locked ? null : () => _pickDay(selected),
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(dateLabel),
                ),
                IconButton(
                  tooltip: _habits ? 'Ngày trước' : 'Tuần trước',
                  onPressed: locked ? null : () => _moveDate(selected, -1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: _habits ? 'Ngày sau' : 'Tuần sau',
                  onPressed: locked ? null : () => _moveDate(selected, 1),
                  icon: const Icon(Icons.chevron_right),
                ),
                FilledButton.icon(
                  key: const ValueKey('create-learning-item'),
                  onPressed: locked ? null : _create,
                  icon: const Icon(Icons.add),
                  label: Text(_habits ? 'Tạo thói quen' : 'Tạo mục tiêu'),
                ),
                IconButton(
                  tooltip: 'Làm mới',
                  onPressed: locked
                      ? null
                      : () => ref.invalidate(
                          _habits ? habitListProvider : goalListProvider,
                        ),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (_habits) ...[
              const SizedBox(height: 12),
              WeekDatePicker(
                day: selected,
                onChanged: locked
                    ? (_) {}
                    : (day) => setState(() => _day = day),
              ),
            ],
            LearningError(
              writeError,
              onRetry: pending != null && !saving ? retryLearning : null,
            ),
            const SizedBox(height: 20),
            if (_habits)
              ref
                  .watch(habitListProvider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => _loadError(true),
                    data: (items) => _habitList(items, selected, today),
                  )
            else
              ref
                  .watch(goalListProvider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => _loadError(false),
                    data: (items) => _goalList(items, selected),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _loadError(bool habits) => Column(
    children: [
      const ProgressNotice(
        'Chưa tải được dữ liệu. Kiểm tra kết nối và chạy file SQL FEAT-21–26 nếu chưa áp dụng.',
        warning: true,
      ),
      TextButton(
        onPressed: () {
          if (habits) {
            ref.invalidate(habitListProvider);
          } else {
            ref.invalidate(goalListProvider);
          }
        },
        child: const Text('Tải lại'),
      ),
    ],
  );
  Widget _goalList(List<StudyGoal> items, DateTime week) {
    final goals = items
        .where(
          (g) =>
              !g.startDate.isAfter(studyNextDay(week, 6)) &&
              (g.deadline == null || !g.deadline!.isBefore(week)),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (goals.isEmpty)
          const FeatureCard(
            child: Text(
              'Chưa có mục tiêu trong tuần này. Tạo một mục tiêu để bắt đầu.',
            ),
          ),
        AdaptiveCardGrid(
          minCardWidth: 300,
          children: [
            for (final g in goals)
              FeatureCard(
                color: g.automatic ? const Color(0xFFFFF9E9) : Colors.white,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        Icon(
                          g.automatic
                              ? Icons.track_changes
                              : Icons.menu_book_outlined,
                          size: 42,
                          color: changBlue,
                        ),
                        Chip(
                          label: Text(
                            g.automatic ? 'Tự động ghi nhận' : 'Tự cập nhật',
                            style: const TextStyle(fontSize: 12),
                          ),
                          backgroundColor: changSoft,
                          side: BorderSide.none,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GoalDetailPage(goalId: g.id),
                        ),
                      ),
                      style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: EdgeInsets.zero,
                      ),
                      child: Text(
                        g.title,
                        style: const TextStyle(
                          color: changInk,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ProgressMeter(current: g.current, target: g.target),
                    const SizedBox(height: 18),
                    Text(
                      g.automatic
                          ? 'Mỗi phiên ít nhất ${g.minimumMinutes} phút'
                          : 'Đơn vị: ${g.unit}',
                      style: const TextStyle(color: changMuted),
                    ),
                    const Divider(height: 26),
                    Text(
                      g.deadline == null
                          ? 'Chưa đặt hạn'
                          : 'Hạn ${studyDateLabel(g.deadline!)}',
                      style: const TextStyle(color: changMuted),
                    ),
                    const SizedBox(height: 16),
                    FeatureButton(
                      g.completed
                          ? 'Đã đạt · Xem hành trình'
                          : g.automatic
                          ? 'Xem chi tiết'
                          : 'Cập nhật tiến độ',
                      secondary: true,
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GoalDetailPage(goalId: g.id),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),
        const ProgressNotice(
          'Tiến bộ theo mục tiêu của bạn. Mỗi bước nhỏ đều đáng ghi nhận.',
        ),
      ],
    );
  }

  Widget _habitList(List<StudyHabit> items, DateTime day, DateTime today) {
    final habits = items
        .where(
          (h) =>
              !day.isBefore(h.startDate) &&
              (h.scheduledOn(day) || h.doneOn(day)),
        )
        .toList();
    final done = habits.where((h) => h.doneOn(day)).length;
    return AdaptiveColumns(
      primaryFlex: 3,
      secondaryFlex: 1,
      minPaneWidth: 260,
      primary: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FeatureCard(
            color: const Color(0xFFFFF9E9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '$done/${habits.length} thói quen đã thực hiện ${day == today ? 'hôm nay' : 'ngày ${studyDateLabel(day)}'}',
                  style: const TextStyle(
                    color: changInk,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: habits.isEmpty ? 0 : done / habits.length,
                  minHeight: 10,
                  color: changBlue,
                  backgroundColor: changSoft,
                  semanticsLabel: 'Tiến độ thói quen',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (habits.isEmpty)
            const FeatureCard(
              child: Text(
                'Ngày này chưa có thói quen cần thực hiện. Thói quen chỉ xuất hiện từ ngày bắt đầu và theo các ngày lặp đã chọn.',
              ),
            ),
          for (final h in habits)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: FeatureCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          h.doneOn(day)
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: h.doneOn(day)
                              ? const Color(0xFF14835E)
                              : changBlue,
                          size: 30,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextButton(
                                onPressed: locked
                                    ? null
                                    : () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              HabitDetailPage(habitId: h.id),
                                        ),
                                      ),
                                style: TextButton.styleFrom(
                                  alignment: Alignment.centerLeft,
                                  padding: EdgeInsets.zero,
                                ),
                                child: Text(
                                  h.title,
                                  style: const TextStyle(
                                    color: changInk,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Text(
                                '${weekdaysLabel(h.days)} · ${h.reminder == null ? 'Không nhắc' : 'Nhắc ${h.reminder}'}',
                                style: const TextStyle(color: changMuted),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          enabled: !locked,
                          tooltip: 'Tùy chọn thói quen',
                          onSelected: (_) => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => HabitFormPage(habit: h),
                            ),
                          ),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text('Chỉnh sửa'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (h.doneOn(day)) ...[
                      const Text(
                        '✓ Đã thực hiện',
                        style: TextStyle(
                          color: Color(0xFF14835E),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton(
                        onPressed: locked ? null : () => _check(h, day, false),
                        child: const Text('Hoàn tác'),
                      ),
                    ] else
                      FeatureButton(
                        day.isAfter(today)
                            ? 'Chưa đến ngày thực hiện'
                            : 'Đánh dấu đã làm',
                        onPressed: locked || day.isAfter(today)
                            ? null
                            : () => _check(h, day, true),
                      ),
                  ],
                ),
              ),
            ),
          if (items.any((h) => h.startDate.isAfter(day)))
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: ProgressNotice(
                'Có thói quen chưa đến ngày bắt đầu. Chọn ngày tiếp theo để xem.',
              ),
            ),
        ],
      ),
      secondary: const LearningMascot(
        'Một lần thực hiện cũng đáng ghi nhận. Ngày không lên lịch không bị tính là bỏ lỡ.',
      ),
    );
  }
}
