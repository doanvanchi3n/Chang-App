import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/adaptive_content.dart';
import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/choice_sheet.dart';
import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../home/data/dashboard_provider.dart';
import '../../notifications/data/notification_repository.dart';
import '../../tasks/data/task_management_repository.dart';
import '../../tasks/domain/task_detail.dart';
import '../data/schedule_repository.dart';
import '../domain/schedule_event.dart';
import 'schedule_conflict_page.dart';
import 'widgets/schedule_widgets.dart';

class ScheduleTaskPage extends ConsumerStatefulWidget {
  const ScheduleTaskPage({
    super.key,
    this.initialStart,
    this.initialTaskId,
    this.initialSubtaskId,
    this.initialDuration = 25,
    this.onSaved,
  });

  final DateTime? initialStart;
  final String? initialTaskId, initialSubtaskId;
  final int initialDuration;
  final ValueChanged<DateTime>? onSaved;

  @override
  ConsumerState<ScheduleTaskPage> createState() => _ScheduleTaskPageState();
}

class _ScheduleTaskPageState extends ConsumerState<ScheduleTaskPage> {
  late DateTime _start;
  late int _minutes;
  int _reminder = 5;
  String? _taskId, _stepId, _error;
  bool _stepChosen = false,
      _dirty = false,
      _saving = false,
      _resolving = false,
      _leaving = false,
      _customTimeHint = false;
  Map<String, dynamic>? _pending;
  final _timeSection = GlobalKey();
  bool get _locked => _saving || _resolving || _pending != null;
  DateTime get _end => _start.add(Duration(minutes: _minutes));

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _start =
        widget.initialStart?.toLocal() ??
        DateTime(
          now.year,
          now.month,
          now.day,
          now.hour,
          (now.minute ~/ 5 + 1) * 5,
        );
    _minutes = widget.initialDuration.clamp(1, 1440);
    _taskId = widget.initialTaskId;
    _stepId = widget.initialSubtaskId;
    _stepChosen = _stepId != null;
  }

  void _edit(VoidCallback action, {bool clearCustomHint = false}) =>
      setState(() {
        action();
        _dirty = true;
        _error = null;
        if (clearCustomHint) _customTimeHint = false;
      });

  Future<void> _leave({bool saved = false, String? path}) async {
    if (_saving || _resolving || _leaving) return;
    if (!saved && (_dirty || _pending != null)) {
      final yes = await showChangConfirmation(
        context,
        title: _pending != null
            ? 'Rời khi chưa nhận được kết quả?'
            : 'Rời form xếp lịch?',
        message: _pending != null
            ? 'Chưa xác nhận được lịch đã lưu hay chưa. Bạn có thể ở lại và thử lưu lại để kiểm tra, hoặc về Lịch để kiểm tra trước khi tạo lịch khác.'
            : 'Các thay đổi chưa lưu sẽ bị bỏ.',
        confirmLabel: 'Rời form',
        cancelLabel: 'Ở lại',
      );
      if (!yes || !mounted) return;
    }
    if (!mounted) return;
    if (_pending != null || saved) {
      ref.invalidate(scheduleEventsProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(notificationListProvider);
    }
    if (saved) {
      widget.onSaved?.call(_start);
    }
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (path != null) {
        GoRouter.maybeOf(context)?.go(path);
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context, saved);
      } else {
        GoRouter.maybeOf(context)
            ?.go('/calendar?date=${scheduleDay(_start).toIso8601String()}');
      }
    });
  }

  Future<void> _chooseTask(List<TaskDetail> tasks, TaskDetail? selected) async {
    final value = await showChangChoices(
      context,
      title: 'Chọn công việc',
      subtitle: 'Các công việc chưa hoàn thành.',
      selected: selected?.id ?? '',
      choices: [
        for (final task in tasks)
          ChangChoice(
            task.id,
            task.title,
            subtitle: task.project?.name ?? 'Không thuộc dự án',
          ),
      ],
    );
    if (value != null && mounted) {
      _edit(() {
        _taskId = value;
        _stepId = null;
        _stepChosen = false;
      });
    }
  }

  Future<void> _chooseStep(TaskDetail task, TaskSubtask? step) async {
    final value = await showChangChoices(
      context,
      title: 'Bước thực hiện',
      subtitle: 'Chọn một bước chưa xong hoặc xếp cả công việc.',
      selected: step?.id ?? '',
      choices: [
        const ChangChoice('', 'Cả công việc'),
        for (final s in task.subtasks.where((s) => !s.isCompleted))
          ChangChoice(
            s.id,
            'Bước ${s.orderIndex} · ${s.title}',
            subtitle: 'Dự kiến ${s.estimatedMinutes} phút',
          ),
      ],
    );
    if (value != null && mounted) {
      _edit(() {
        _stepId = value.isEmpty ? null : value;
        _stepChosen = true;
      });
    }
  }

  Future<void> _chooseDay() async {
    final date = await showChangDate(
      context,
      initial: _start,
      title: 'Chọn ngày thực hiện',
    );
    if (date != null && mounted) {
      _edit(
        () => _start = DateTime(
          date.year,
          date.month,
          date.day,
          _start.hour,
          _start.minute,
        ),
        clearCustomHint: true,
      );
    }
  }

  Future<void> _chooseTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start),
      helpText: 'Giờ bắt đầu',
      cancelText: 'Hủy',
      confirmText: 'Chọn giờ',
      builder: (context, child) => Theme(
        data: changPickerTheme(context),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      ),
    );
    if (time != null && mounted) {
      _edit(
        () => _start = DateTime(
          _start.year,
          _start.month,
          _start.day,
          time.hour,
          time.minute,
        ),
        clearCustomHint: true,
      );
    }
  }

  Future<void> _chooseMinutes() async {
    final options = {_minutes, 5, 10, 15, 20, 25, 30, 45, 60, 90, 120}.toList()
      ..sort();
    final value = await showChangChoices(
      context,
      title: 'Thời lượng',
      subtitle: 'Thời gian dự kiến để thực hiện công việc.',
      selected: '$_minutes',
      choices: [
        for (final n in options)
          ChangChoice('$n', '$n phút', icon: Icons.schedule),
      ],
    );
    if (value != null && mounted) {
      _edit(() => _minutes = int.parse(value), clearCustomHint: true);
    }
  }

  Future<void> _chooseReminder() async {
    final value = await showChangChoices(
      context,
      title: 'Nhắc trước',
      subtitle: 'Nhắc bạn trước khi đến giờ trong lịch.',
      selected: '$_reminder',
      choices: [
        for (final n in [0, 5, 10, 15, 30, 60])
          ChangChoice(
            '$n',
            n == 0 ? 'Không nhắc' : '$n phút',
            icon: Icons.notifications_none,
          ),
      ],
    );
    if (value != null && mounted) _edit(() => _reminder = int.parse(value));
  }

  ScheduleEvent _draft(TaskDetail task, TaskSubtask? step) => ScheduleEvent(
    id: 'draft',
    title: step?.title ?? task.title,
    start: _start,
    end: _end,
    taskId: task.id,
    subtaskId: step?.id,
  );

  Future<void> _resolve(
    TaskDetail task,
    TaskSubtask? step,
    List<ScheduleEvent> events,
  ) async {
    setState(() => _resolving = true);
    final choice = await Navigator.push<ConflictChoice>(
      context,
      MaterialPageRoute(
        builder: (_) => ScheduleConflictPage(
          proposed: _draft(task, step),
          taskTitle: task.title,
          events: events,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _resolving = false);
    if (choice?.action == ConflictAction.suggestion) {
      _edit(() => _start = choice!.start!, clearCustomHint: true);
    } else if (choice?.action == ConflictAction.custom) {
      setState(() {
        _customTimeHint = true;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _timeSection.currentContext;
        if (mounted && target != null) {
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 220),
          );
        }
      });
    } else if (choice?.action == ConflictAction.force) {
      await _add(task, step, allowOverlap: true);
    }
  }

  Future<void> _add(
    TaskDetail task,
    TaskSubtask? step, {
    bool allowOverlap = false,
  }) async {
    if (_saving || _resolving) return;
    if (_pending == null) {
      if (!_start.isAfter(DateTime.now())) {
        setState(() => _error = 'Chọn giờ bắt đầu trong tương lai.');
        return;
      }
      final events = ref
          .read(scheduleEventsProvider(scheduleDay(_start)))
          .asData
          ?.value;
      if (events == null && !allowOverlap) {
        setState(() => _error = 'Hãy tải lại lịch trước khi thêm.');
        return;
      }
      if (!allowOverlap && events!.any((e) => e.overlaps(_start, _end))) {
        await _resolve(task, step, events);
        return;
      }
      _pending = {
        'p_id': const Uuid().v4(),
        'p_task': task.id,
        'p_subtask': step?.id,
        'p_start': _start.toUtc().toIso8601String(),
        'p_minutes': _minutes,
        'p_reminder': _reminder,
        'p_allow_overlap': allowOverlap,
      };
    }
    setState(() {
      _saving = true;
      _error = null;
      _customTimeHint = false;
    });
    final router = GoRouter.maybeOf(context);
    final calendarPath =
        '/calendar?date=${scheduleDay(_start).toIso8601String()}';
    try {
      final result = await ref.read(scheduleRepositoryProvider).save(_pending!);
      if (!mounted) return;
      setState(() => _saving = false);
      if (result.eventId != null) {
        _pending = null;
        showScheduleSavedSnackBar(
          context,
          title: step?.title ?? task.title,
          start: _start,
          end: _end,
          reminderMinutes: _reminder,
          onOpenCalendar: widget.onSaved == null && router != null
              ? () => router.go(calendarPath)
              : null,
        );
        await _leave(saved: true);
      } else {
        _pending = null; // The server confirmed that nothing was inserted.
        final cached =
            ref
                .read(scheduleEventsProvider(scheduleDay(_start)))
                .asData
                ?.value ??
            [];
        final latest = {
          for (final e in [...cached, ...result.conflicts]) e.id: e,
        };
        ref.invalidate(scheduleEventsProvider(scheduleDay(_start)));
        await _resolve(task, step, latest.values.toList());
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        final rejected =
            error is PostgrestException &&
            [
              '22023',
              '42501',
              '23505',
              'PGRST202',
              '42883',
              '42703',
            ].contains(error.code);
        if (rejected) _pending = null;
        _error =
            error is PostgrestException &&
                ['PGRST202', '42883'].contains(error.code)
            ? 'Cần chạy file SQL FEAT-15/16 trên Supabase trước khi lưu lịch.'
            : rejected
            ? 'Không lưu được: công việc, bước hoặc giờ đã thay đổi. Hãy tải lại và kiểm tra.'
            : 'Chưa nhận được kết quả lưu. Bấm “Thử lưu lại” để kiểm tra cùng yêu cầu, tránh tạo lịch trùng.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    String label,
    String value,
    IconData icon,
    VoidCallback? onTap, {
    String? id,
    bool requiredField = false,
  }) {
    final disabled = onTap == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              text: label,
              style: const TextStyle(
                color: changInk,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
              children: [
                if (requiredField)
                  const TextSpan(
                    text: ' *',
                    style: TextStyle(
                      color: Color(0xFFD93025),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            key: id == null ? null : ValueKey(id),
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              foregroundColor: disabled ? changMuted : changInk,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              minimumSize: const Size(0, 48),
              backgroundColor: disabled
                  ? const Color(0xFFF1F5F9)
                  : Colors.white,
              side: const BorderSide(color: changBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 19, color: changMuted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: disabled ? changMuted : changInk,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (!disabled)
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: changMuted,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(
    TaskDetail? task,
    TaskSubtask? step,
    bool loadingTasks,
    bool missingStep,
    bool hasEvents,
  ) {
    final addPressed =
        _saving ||
            _resolving ||
            task == null ||
            missingStep ||
            (_pending == null && (!hasEvents || loadingTasks))
        ? null
        : () => _add(task, step);
    final cancelPressed = _saving || _resolving ? null : () => _leave();

    final primaryLabel = _saving
        ? 'Đang lưu…'
        : _pending != null
        ? 'Thử lưu lại'
        : 'Thêm vào lịch';

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final horizontal = constraints.maxWidth >= 300 && scale <= 1.35;
        final isDesktop = AppLayout.isDesktop(context);

        final cancelButton = OutlinedButton(
          onPressed: cancelPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: changInk,
            backgroundColor: Colors.white,
            minimumSize: Size(isDesktop ? 112 : 48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            side: const BorderSide(color: changBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: const Text('Hủy'),
        );

        final addButton = FilledButton(
          key: const ValueKey('add-to-calendar'),
          onPressed: addPressed,
          style: FilledButton.styleFrom(
            backgroundColor: changBlue,
            foregroundColor: Colors.white,
            minimumSize: Size(isDesktop ? 168 : 48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(primaryLabel),
        );

        if (!horizontal) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [addButton, const SizedBox(height: 10), cancelButton],
          );
        }

        if (isDesktop) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [cancelButton, const SizedBox(width: 12), addButton],
          );
        }

        return Row(
          children: [
            Expanded(child: cancelButton),
            const SizedBox(width: 12),
            Expanded(child: addButton),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(taskListProvider);
    final events = ref.watch(scheduleEventsProvider(scheduleDay(_start)));
    final eligible =
        tasks.asData?.value
            .where((t) => !t.isArchived && t.status != TaskStatus.completed)
            .toList() ??
        [];
    final task = _taskId == null
        ? eligible.firstOrNull
        : eligible.where((t) => t.id == _taskId).firstOrNull;
    final missingTask = _taskId != null && tasks.hasValue && task == null;
    final step = _stepChosen
        ? task?.subtasks
              .where((s) => s.id == _stepId && !s.isCompleted)
              .firstOrNull
        : task?.subtasks.where((s) => !s.isCompleted).firstOrNull;
    final missingStep = _stepChosen && _stepId != null && step == null;
    final draft = task == null ? null : _draft(task, step);
    final conflict =
        events.asData?.value.any((e) => e.overlaps(_start, _end)) ?? false;
    final inPast = !_start.isAfter(DateTime.now());
    final router = GoRouter.maybeOf(context);

    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: CalendarSurface(
        title: 'Xếp công việc',
        desktopBackLabel: 'Về lịch',
        onBack: () => _leave(),
        onNavigate: (path) => _leave(path: path),
        onTapNotifications: router == null
            ? null
            : () => _leave(path: '/notifications'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Xếp công việc vào lịch',
              style: TextStyle(
                color: changInk,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Chọn thời gian dự kiến để thực hiện công việc.',
              style: TextStyle(color: changMuted, fontSize: 15),
            ),
            const SizedBox(height: 22),
            AdaptiveColumns(
              primaryFlex: 3,
              secondaryFlex: 2,
              primary: FeatureCard(
                child: AbsorbPointer(
                  absorbing: _locked,
                  child: ExcludeFocus(
                    excluding: _locked,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Thông tin công việc',
                          style: TextStyle(
                            color: changInk,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (tasks.isLoading) const LinearProgressIndicator(),
                        if (tasks.hasError) ...[
                          const Text('Chưa tải được công việc.'),
                          TextButton(
                            onPressed: () => ref.invalidate(taskListProvider),
                            child: const Text('Tải lại công việc'),
                          ),
                        ],
                        _field(
                          'Công việc',
                          missingTask
                              ? 'Công việc không còn khả dụng, chọn lại'
                              : task?.title ?? 'Chọn công việc',
                          Icons.checklist_rounded,
                          eligible.isEmpty
                              ? null
                              : () => _chooseTask(eligible, task),
                          id: 'schedule-task',
                          requiredField: true,
                        ),
                        if (tasks.hasValue && eligible.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: Text(
                              'Bạn chưa có công việc cần xếp lịch.',
                              style: TextStyle(color: changMuted),
                            ),
                          ),
                        if (task != null) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.folder_outlined,
                                  size: 16,
                                  color: changMuted,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    task.subtasks.isEmpty
                                        ? '${task.project?.name ?? 'Không thuộc dự án'} · Chưa chia bước'
                                        : '${task.project?.name ?? 'Không thuộc dự án'} · ${task.completedSubtaskCount}/${task.subtasks.length} bước',
                                    style: const TextStyle(
                                      color: changMuted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _field(
                            'Bước thực hiện',
                            missingStep
                                ? 'Bước không còn khả dụng, chọn lại'
                                : step == null
                                ? 'Cả công việc'
                                : 'Bước ${step.orderIndex} · ${step.title}',
                            Icons.format_list_bulleted_rounded,
                            () => _chooseStep(task, step),
                            id: 'schedule-step',
                            requiredField: true,
                          ),
                        ],
                        const Divider(height: 20, color: changBorder),
                        Text(
                          key: _timeSection,
                          'Thời gian thực hiện',
                          style: const TextStyle(
                            color: changInk,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (_customTimeHint) ...[
                          const ScheduleNotice(
                            'Chọn lại ngày hoặc giờ bắt đầu rồi xem trước.',
                            info: true,
                          ),
                          const SizedBox(height: 14),
                        ],
                        AdaptiveColumns(
                          minPaneWidth: 132,
                          spacing: 12,
                          primary: _field(
                            'Ngày',
                            scheduleDate(_start),
                            Icons.calendar_month_outlined,
                            _chooseDay,
                            id: 'schedule-day',
                            requiredField: true,
                          ),
                          secondary: _field(
                            'Bắt đầu',
                            scheduleClock(_start),
                            Icons.schedule_outlined,
                            _chooseTime,
                            id: 'schedule-start',
                            requiredField: true,
                          ),
                        ),
                        AdaptiveColumns(
                          minPaneWidth: 132,
                          spacing: 12,
                          primary: _field(
                            'Thời lượng',
                            '$_minutes phút',
                            Icons.timelapse_rounded,
                            _chooseMinutes,
                            id: 'schedule-duration',
                            requiredField: true,
                          ),
                          secondary: _field(
                            'Kết thúc dự kiến',
                            scheduleClock(_end) +
                                (scheduleDay(_end) != scheduleDay(_start)
                                    ? ' (+1 ngày)'
                                    : ''),
                            Icons.schedule_outlined,
                            null,
                          ),
                        ),
                        _field(
                          'Nhắc trước',
                          _reminder == 0 ? 'Không nhắc' : '$_reminder phút',
                          Icons.notifications_none_rounded,
                          _chooseReminder,
                          id: 'schedule-reminder',
                        ),
                        const ScheduleNotice(
                          'Thêm vào lịch không tự bắt đầu phiên tập trung.',
                          info: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              secondary: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FeatureCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Xem trước lịch ngày ${scheduleShortDate(_start)}',
                          style: const TextStyle(
                            color: changInk,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Các công việc trong ngày (theo thời gian)',
                          style: TextStyle(color: changMuted, fontSize: 13.5),
                        ),
                        const SizedBox(height: 16),
                        events.when(
                          loading: () => const LinearProgressIndicator(),
                          error: (_, _) => Column(
                            children: [
                              const Text(
                                'Chưa tải được lịch. Kiểm tra kết nối và thử lại.',
                              ),
                              TextButton(
                                onPressed: _locked
                                    ? null
                                    : () => ref.invalidate(
                                        scheduleEventsProvider(
                                          scheduleDay(_start),
                                        ),
                                      ),
                                child: const Text('Tải lại lịch'),
                              ),
                            ],
                          ),
                          data: (data) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ScheduleTimeline(
                                events: data,
                                day: _start,
                                proposed: draft,
                              ),
                              const SizedBox(height: 14),
                              ScheduleNotice(
                                conflict
                                    ? 'Khung giờ này đang trùng lịch. Chọn “Thêm vào lịch” để xử lý.'
                                    : inPast
                                    ? 'Giờ bắt đầu đã qua. Hãy chọn giờ trong tương lai.'
                                    : 'Không trùng với lịch đã ghi nhận.',
                                warning: conflict || inPast,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Semantics(
                        liveRegion: true,
                        child: ScheduleNotice(_error!, warning: true),
                      ),
                    ),
                  const SizedBox(height: 16),
                  _buildActions(
                    task,
                    step,
                    tasks.isLoading,
                    missingStep,
                    events.hasValue,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
