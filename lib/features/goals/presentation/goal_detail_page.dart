import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/widgets/adaptive_content.dart';
import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/data/learning_repository.dart';
import '../../progress/presentation/learning_write_state.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../domain/study_goal.dart';
import 'goal_form_page.dart';
import '../../milestones/data/milestone_repository.dart';
import '../../milestones/presentation/goal_milestone_page.dart';
import '../../notifications/data/notification_repository.dart';

class GoalDetailPage extends ConsumerStatefulWidget {
  const GoalDetailPage({super.key, required this.goalId});
  final String goalId;
  @override
  ConsumerState<GoalDetailPage> createState() => _GoalDetailPageState();
}

class _GoalDetailPageState extends ConsumerState<GoalDetailPage>
    with LearningWriteState {
  final _entry = GlobalKey<_GoalLogEditorState>();
  Future<void> _leaveGoal({String? path}) async {
    final editor = _entry.currentState;
    if (editor?.saving == true) return;
    if (editor != null && (editor.dirty || editor.pending != null)) {
      final yes = await showChangConfirmation(
        context,
        title: editor.pending != null
            ? 'Rời khi chưa nhận được kết quả?'
            : 'Bỏ ghi nhận chưa lưu?',
        message: editor.pending != null
            ? 'Thử lưu lại sẽ kiểm tra cùng yêu cầu. Nếu rời đi, hãy kiểm tra lịch sử trước khi ghi nhận lại.'
            : 'Số lượng đang nhập chưa được ghi nhận.',
        confirmLabel: 'Rời trang',
        cancelLabel: 'Ở lại',
      );
      if (!yes || !mounted) return;
      if (editor.pending != null) refreshLearning();
    }
    await leaveLearning('/progress', path: path);
  }

  Future<void> _log(GoalDetail detail, [GoalProgressLog? log]) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: AppLayout.maxSheetWidth),
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: GoalLogEditor(detail: detail, log: log, inSheet: true),
        ),
      ),
    );
  }

  Future<void> _remove(GoalDetail detail, GoalProgressLog log) async {
    final yes = await showChangConfirmation(
      context,
      title: 'Xóa lần ghi nhận này?',
      message:
          'Tiến độ sẽ giảm ${quantityLabel(log.delta)} ${detail.goal.unit}. Các lần ghi nhận khác vẫn được giữ nguyên.',
      confirmLabel: 'Xóa ghi nhận',
      destructive: true,
    );
    if (!mounted || !yes) return;
    await changeLearning('goal_log_delete', widget.goalId, {
      'log_id': log.id,
    }, expected: detail.goal.updatedAt);
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(goalDetailProvider(widget.goalId));
    final wide = AppLayout.isDesktop(context);
    return PopScope(
      canPop: leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leaveGoal();
      },
      child: ProgressSurface(
        title: 'Chi tiết mục tiêu',
        onBack: () => _leaveGoal(),
        onNavigate: (path) => _leaveGoal(path: path),
        child: value.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Column(
            children: [
              const ProgressNotice(
                'Chưa tải được mục tiêu. Kiểm tra kết nối và file SQL FEAT-21–26.',
                warning: true,
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(goalDetailProvider(widget.goalId)),
                child: const Text('Tải lại'),
              ),
            ],
          ),
          data: (detail) {
            if (detail == null) {
              return const ProgressNotice(
                'Mục tiêu không còn tồn tại.',
                warning: true,
              );
            }
            final goal = detail.goal;
            final canRecord =
                !goal.automatic &&
                !goal.startDate.isAfter(ref.watch(learningTodayProvider));
            final primary = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FeatureCard(
                  color: const Color(0xFFFFF9E9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ProgressMeter(
                        current: goal.current,
                        target: goal.target,
                        unit: goal.unit,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        goal.automatic
                            ? 'Tự động ghi nhận · Mỗi phiên ít nhất ${goal.minimumMinutes} phút.'
                            : 'Tiến độ do bạn tự ghi nhận.',
                        style: const TextStyle(color: changMuted),
                      ),
                      if (goal.completed) ...[
                        const Padding(
                          padding: EdgeInsets.only(top: 14),
                          child: Text(
                            'Bạn đã đạt mục tiêu này!',
                            style: TextStyle(
                              color: Color(0xFF12805C),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.emoji_events_outlined),
                          label: const Text('Xem huy hiệu đạt mục tiêu'),
                          onPressed: () async {
                            final repository = ref.read(
                              milestoneRepositoryProvider,
                            );
                            try {
                              var award = await repository.find(goal.id);
                              award ??= (await repository.claim(
                                goalId: goal.id,
                              )).firstOrNull;
                              if (!context.mounted || award == null) return;
                              ref.invalidate(notificationListProvider);
                              await Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      GoalMilestonePage(milestone: award!),
                                ),
                              );
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Chưa tải được huy hiệu. Vui lòng thử lại.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                FeatureCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Lịch sử cập nhật',
                        style: TextStyle(
                          color: changInk,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text('Tổng: ${quantityLabel(goal.current)} ${goal.unit}'),
                      if (detail.logs.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'Chưa có lần ghi nhận nào.',
                            style: TextStyle(color: changMuted),
                          ),
                        ),
                      for (final log in detail.logs) ...[
                        const Divider(height: 24),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 5),
                              child: Icon(
                                Icons.event_available,
                                color: changBlue,
                                size: 21,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    studyDateLabel(log.date),
                                    style: const TextStyle(
                                      color: changInk,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '+${quantityLabel(log.delta)} ${goal.unit} · Tổng: ${quantityLabel(log.valueAfter)}',
                                    style: const TextStyle(color: changBlue),
                                  ),
                                  if (log.note.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 5),
                                      child: Text(
                                        log.note,
                                        style: const TextStyle(
                                          color: changMuted,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (!goal.automatic)
                              PopupMenuButton<String>(
                                enabled: !locked,
                                tooltip: 'Sửa ghi nhận',
                                onSelected: (action) {
                                  if (action == 'edit') {
                                    _log(detail, log);
                                  } else {
                                    _remove(detail, log);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Sửa ghi nhận'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Xóa ghi nhận'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  goal.title,
                  style: const TextStyle(
                    color: changInk,
                    fontSize: 29,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 10,
                  children: [
                    Text(
                      'Dự án: ${goal.projectName ?? 'Không liên kết'}',
                      style: const TextStyle(color: changMuted),
                    ),
                    Text(
                      goal.deadline == null
                          ? 'Chưa đặt hạn'
                          : 'Hạn ${studyDateLabel(goal.deadline!)}',
                      style: const TextStyle(color: changMuted),
                    ),
                    OutlinedButton.icon(
                      onPressed: locked
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => GoalFormPage(goal: goal),
                              ),
                            ),
                      icon: const Icon(Icons.tune),
                      label: const Text('Điều chỉnh mục tiêu'),
                    ),
                  ],
                ),
                if (goal.reason.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      goal.reason,
                      style: const TextStyle(color: changMuted),
                    ),
                  ),
                LearningError(
                  writeError,
                  onRetry: pending != null && !saving ? retryLearning : null,
                ),
                const SizedBox(height: 20),
                if (wide && canRecord)
                  AdaptiveColumns(
                    primaryFlex: 2,
                    secondaryFlex: 1,
                    minPaneWidth: 290,
                    primary: primary,
                    secondary: FeatureCard(
                      child: GoalLogEditor(key: _entry, detail: detail),
                    ),
                  )
                else ...[
                  if (canRecord) ...[
                    FeatureButton(
                      'Ghi nhận thêm',
                      key: const ValueKey('record-goal-progress'),
                      onPressed: locked ? null : () => _log(detail),
                    ),
                    const SizedBox(height: 18),
                  ],
                  primary,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class GoalLogEditor extends ConsumerStatefulWidget {
  const GoalLogEditor({
    super.key,
    required this.detail,
    this.log,
    this.inSheet = false,
  });
  final GoalDetail detail;
  final GoalProgressLog? log;
  final bool inSheet;
  @override
  ConsumerState<GoalLogEditor> createState() => _GoalLogEditorState();
}

class _GoalLogEditorState extends ConsumerState<GoalLogEditor>
    with LearningWriteState {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _delta, _note;
  late DateTime _date;
  DateTime get _lastDate {
    final today = ref.read(learningTodayProvider);
    final deadline = widget.detail.goal.deadline;
    return deadline != null && deadline.isBefore(today) ? deadline : today;
  }

  @override
  void initState() {
    super.initState();
    _delta = TextEditingController(
      text: widget.log == null ? '' : quantityLabel(widget.log!.delta),
    );
    _note = TextEditingController(text: widget.log?.note ?? '');
    _date = widget.log?.date ?? _lastDate;
  }

  @override
  void dispose() {
    _delta.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final value = await showChangDate(
      context,
      now: studyToday(),
      initial: _date,
      firstDate: widget.detail.goal.startDate,
      lastDate: _lastDate,
      title: 'Ngày ghi nhận',
    );
    if (value != null && mounted) changed(() => _date = value);
  }

  Future<void> _save() async {
    if (saving || (pending == null && !_form.currentState!.validate())) return;
    final ok = await changeLearning(
      widget.log == null ? 'goal_log' : 'goal_log_edit',
      widget.detail.goal.id,
      {
        'delta_value': parseQuantity(_delta.text),
        'recorded_on': studyDateKey(_date),
        'note': _note.text.trim(),
        if (widget.log != null) 'log_id': widget.log!.id,
      },
      expected: widget.detail.goal.updatedAt,
    );
    if (!mounted || !ok) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Đã lưu tiến độ mới.')));
    if (widget.inSheet) {
      await leaveLearning('/progress', saved: true);
    } else {
      setState(() {
        _delta.clear();
        _note.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.detail.goal;
    final next =
        g.current -
        (widget.log?.delta ?? 0) +
        (parseQuantity(_delta.text) ?? 0);
    final body = Form(
      key: _form,
      onChanged: () => changed(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.log == null ? 'Ghi nhận tiến độ mới' : 'Sửa lần ghi nhận',
            style: const TextStyle(
              color: changInk,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 18),
          AbsorbPointer(
            absorbing: locked,
            child: ExcludeFocus(
              excluding: locked,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProgressPicker(
                    'Ngày ghi nhận',
                    studyDateLabel(_date),
                    icon: Icons.calendar_today,
                    onTap: _pickDate,
                  ),
                  TextFormField(
                    key: const ValueKey('goal-delta'),
                    controller: _delta,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: changInput(
                      'Số lượng ${widget.log == null ? 'mới ' : ''}đã học (${g.unit})',
                    ),
                    validator: (v) => parseQuantity(v ?? '') == null
                        ? 'Nhập số dương, tối đa 2 số thập phân.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Chỉ nhập số lượng mới, không nhập lại tổng số.',
                    style: TextStyle(color: changMuted),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _note,
                    maxLength: 1000,
                    minLines: 1,
                    maxLines: 3,
                    decoration: changInput('Ghi chú (tùy chọn)'),
                  ),
                ],
              ),
            ),
          ),
          ProgressNotice(
            'Sau khi lưu: ${quantityLabel(next)}/${quantityLabel(g.target)} ${g.unit} · ${goalPercent(next, g.target)}%',
            warning: true,
          ),
          LearningError(writeError),
          const SizedBox(height: 18),
          FeatureButton(
            saving
                ? 'Đang lưu…'
                : pending != null
                ? 'Thử lưu lại'
                : 'Lưu tiến độ',
            key: const ValueKey('save-goal-log'),
            onPressed: saving ? null : _save,
          ),
          if (widget.inSheet) ...[
            const SizedBox(height: 10),
            FeatureButton(
              'Hủy',
              secondary: true,
              onPressed: saving ? null : () => leaveLearning('/progress'),
            ),
          ],
        ],
      ),
    );
    return widget.inSheet
        ? PopScope(
            canPop: leaving,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) leaveLearning('/progress');
            },
            child: body,
          )
        : body;
  }
}
