import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/adaptive_content.dart';
import '../../../app/widgets/choice_sheet.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../projects/data/project_repository.dart';
import '../../progress/presentation/learning_write_state.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../domain/study_goal.dart';

class GoalFormPage extends ConsumerStatefulWidget {
  const GoalFormPage({super.key, this.goal});
  final StudyGoal? goal;
  @override
  ConsumerState<GoalFormPage> createState() => _GoalFormPageState();
}

class _GoalFormPageState extends ConsumerState<GoalFormPage>
    with LearningWriteState {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title, _target, _unit, _reason, _minimum;
  late final String _id;
  late DateTime _start, _deadline;
  late bool _automatic;
  String? _project;
  bool get _editing => widget.goal != null;
  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    _id = goal?.id ?? const Uuid().v4();
    _title = TextEditingController(text: goal?.title ?? '');
    _target = TextEditingController(
      text: goal == null ? '' : quantityLabel(goal.target),
    );
    _unit = TextEditingController(text: goal?.unit ?? 'từ');
    _reason = TextEditingController(text: goal?.reason ?? '');
    _minimum = TextEditingController(text: '${goal?.minimumMinutes ?? 25}');
    _automatic = goal?.automatic ?? false;
    _start = goal?.startDate ?? studyToday();
    _deadline = goal?.deadline ?? studyNextDay(studyToday(), 14);
    _project = goal?.projectId;
  }

  @override
  void dispose() {
    for (final controller in [_title, _target, _unit, _reason, _minimum]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _date(bool start) async {
    final value = await showChangDate(
      context,
      now: studyToday(),
      initial: start ? _start : _deadline,
      firstDate: start ? studyToday() : _start,
      title: start ? 'Ngày bắt đầu' : 'Hạn hoàn thành',
    );
    if (!mounted || value == null) return;
    changed(() {
      if (start) {
        _start = value;
        if (_deadline.isBefore(value)) _deadline = value;
      } else {
        _deadline = value;
      }
    });
  }

  Future<void> _projectChoice() async {
    final projects = ref.read(projectListProvider).asData?.value;
    if (projects == null) return;
    final value = await showChangChoices(
      context,
      title: 'Dự án liên quan',
      subtitle: 'Có thể để trống.',
      selected: _project ?? '',
      choices: [
        const ChangChoice('', 'Không liên kết dự án'),
        for (final p in projects)
          ChangChoice(p.id, p.name, icon: Icons.folder_outlined),
      ],
    );
    if (value != null && mounted) {
      changed(() => _project = value.isEmpty ? null : value);
    }
  }

  Future<void> _save() async {
    if (saving) return;
    if (pending == null && !_form.currentState!.validate()) return;
    final saved = await changeLearning('goal_save', _id, {
      'title': _title.text.trim(),
      'target_value': parseQuantity(_target.text),
      'unit': _unit.text.trim(),
      'measurement': _automatic ? 'FOCUS_SESSIONS' : 'MANUAL',
      'start_date': studyDateKey(_start),
      'deadline': studyDateKey(_deadline),
      'minimum_session_minutes': int.tryParse(_minimum.text) ?? 25,
      'project_id': _project,
      'reason': _reason.text.trim(),
    }, expected: widget.goal?.updatedAt);
    if (!mounted || !saved) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _editing
              ? 'Đã lưu thay đổi. Tiến độ và lịch sử được giữ nguyên.'
              : 'Đã tạo mục tiêu.',
        ),
      ),
    );
    await leaveLearning('/progress', saved: true, result: _start);
  }

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(projectListProvider);
    final project = projects.asData?.value
        .where((p) => p.id == _project)
        .firstOrNull;
    final target = parseQuantity(_target.text) ?? 0;
    final current = widget.goal?.current ?? 0;
    final heading = _editing ? 'Điều chỉnh mục tiêu' : 'Tạo mục tiêu học tập';
    return PopScope(
      canPop: leaving,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) leaveLearning('/progress');
      },
      child: ProgressSurface(
        title: heading,
        onBack: () => leaveLearning('/progress'),
        onNavigate: (path) => leaveLearning('/progress', path: path),
        child: Form(
          key: _form,
          onChanged: () => changed(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _editing
                    ? 'Đổi mục tiêu không xóa tiến độ đã ghi nhận.'
                    : 'Xác định kết quả và cách ghi nhận tiến độ.',
                style: const TextStyle(color: changMuted),
              ),
              const SizedBox(height: 24),
              AdaptiveColumns(
                primaryFlex: 3,
                secondaryFlex: 2,
                primary: AbsorbPointer(
                  absorbing: locked,
                  child: ExcludeFocus(
                    excluding: locked,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          key: const ValueKey('goal-title'),
                          controller: _title,
                          maxLength: 200,
                          decoration: changInput('Tên mục tiêu *').copyWith(
                            suffixIcon: IconButton(
                              tooltip: 'Xóa tên mục tiêu',
                              onPressed: () => changed(_title.clear),
                              icon: const Icon(Icons.close),
                            ),
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Nhập tên mục tiêu.'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        ProgressPicker(
                          'Cách ghi nhận',
                          _automatic
                              ? 'Tự động ghi nhận phiên tập trung'
                              : 'Số lượng tự cập nhật',
                          icon: Icons.bar_chart,
                          onTap: _editing
                              ? null
                              : () async {
                                  final value = await showChangChoices(
                                    context,
                                    title: 'Cách ghi nhận',
                                    subtitle: 'Chọn cách đo tiến độ.',
                                    selected: _automatic ? 'auto' : 'manual',
                                    choices: const [
                                      ChangChoice(
                                        'manual',
                                        'Số lượng tự cập nhật',
                                        subtitle:
                                            'Tự nhập số lượng mới đã học.',
                                      ),
                                      ChangChoice(
                                        'auto',
                                        'Phiên tập trung',
                                        subtitle: 'Tự đếm phiên đạt thời lượng tối thiểu.',
                                      ),
                                    ],
                                  );
                                  if (value != null && mounted) {
                                    changed(() {
                                      _automatic = value == 'auto';
                                      _unit.text = _automatic ? 'phiên' : 'từ';
                                    });
                                  }
                                },
                        ),
                        AdaptiveColumns(
                          minPaneWidth: 160,
                          spacing: 16,
                          primary: TextFormField(
                            key: const ValueKey('goal-target'),
                            controller: _target,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: changInput('Số lượng mục tiêu *'),
                            validator: (v) {
                              final n = parseQuantity(v ?? '');
                              return n == null ||
                                      (_automatic && n != n.truncateToDouble())
                                  ? 'Nhập số dương${_automatic ? ' nguyên' : ', tối đa 2 số thập phân'}.'
                                  : null;
                            },
                          ),
                          secondary: TextFormField(
                            controller: _unit,
                            enabled: !_editing && !_automatic,
                            maxLength: 50,
                            decoration: changInput('Đơn vị *').copyWith(
                              suffixIcon: !_editing && !_automatic
                                  ? PopupMenuButton<String>(
                                      tooltip: 'Chọn đơn vị',
                                      onSelected: (value) =>
                                          changed(() => _unit.text = value),
                                      itemBuilder: (_) => [
                                        for (final s in [
                                          'từ',
                                          'trang',
                                          'bài tập',
                                          'bài luyện nghe',
                                          'giờ',
                                          'đề thi',
                                        ])
                                          PopupMenuItem(
                                            value: s,
                                            child: Text(s),
                                          ),
                                      ],
                                    )
                                  : null,
                            ),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Nhập đơn vị.'
                                : null,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_automatic) ...[
                          TextFormField(
                            controller: _minimum,
                            enabled: !_editing,
                            keyboardType: TextInputType.number,
                            decoration: changInput(
                              'Thời lượng tối thiểu mỗi phiên (phút)',
                            ),
                            validator: (v) {
                              final n = int.tryParse(v ?? '');
                              return n == null || n < 1 || n > 1440
                                  ? 'Nhập từ 1 đến 1440 phút.'
                                  : null;
                            },
                          ),
                          const SizedBox(height: 16),
                        ],
                        AdaptiveColumns(
                          minPaneWidth: 160,
                          spacing: 16,
                          primary: ProgressPicker(
                            'Ngày bắt đầu *',
                            studyDateLabel(_start),
                            icon: Icons.calendar_today_outlined,
                            onTap: _editing ? null : () => _date(true),
                          ),
                          secondary: ProgressPicker(
                            'Hạn hoàn thành *',
                            studyDateLabel(_deadline),
                            icon: Icons.event_available,
                            onTap: () => _date(false),
                          ),
                        ),
                        ProgressPicker(
                          'Dự án liên quan',
                          _project == null
                              ? 'Không liên kết dự án'
                              : project?.name ??
                                    widget.goal?.projectName ??
                                    'Dự án đã chọn',
                          icon: Icons.folder_outlined,
                          onTap: projects.hasValue ? _projectChoice : null,
                        ),
                        if (projects.hasError)
                          TextButton(
                            onPressed: () =>
                                ref.invalidate(projectListProvider),
                            child: const Text('Tải lại danh sách dự án'),
                          ),
                        TextFormField(
                          controller: _reason,
                          maxLength: 4000,
                          minLines: 2,
                          maxLines: 4,
                          decoration: changInput('Lý do của bạn'),
                        ),
                        const SizedBox(height: 12),
                        ProgressNotice(
                          _automatic
                              ? 'Đếm các phiên đã kết thúc, đủ thời lượng trong khoảng ngày mục tiêu. Dự án liên quan là liên kết tham khảo.'
                              : 'Bạn tự ghi nhận số lượng mới đã học; ứng dụng không đánh giá kết quả.',
                        ),
                      ],
                    ),
                  ),
                ),
                secondary: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FeatureCard(
                      color: _editing ? const Color(0xFFFFFAEC) : changSoft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _editing ? 'Xem trước thay đổi' : 'Xem trước',
                            style: const TextStyle(
                              color: changInk,
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 20),
                          const Icon(
                            Icons.track_changes,
                            color: changBlue,
                            size: 48,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _title.text.trim().isEmpty
                                ? 'Mục tiêu của bạn'
                                : _title.text.trim(),
                            style: const TextStyle(
                              color: changInk,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 20),
                          ProgressMeter(
                            current: current,
                            target: target,
                            unit: _unit.text,
                          ),
                          const SizedBox(height: 20),
                          Text(
                            '${studyDateLabel(_start)} – ${studyDateLabel(_deadline)}',
                          ),
                          if (_editing) ...[
                            const Divider(height: 28),
                            Text(
                              'Mục tiêu: ${quantityLabel(widget.goal!.target)} → ${quantityLabel(target)} ${_unit.text}',
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Đã ghi nhận: ${quantityLabel(current)} ${_unit.text} · giữ nguyên',
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Tỷ lệ: ${widget.goal!.percent}% → ${goalPercent(current, target)}%',
                            ),
                            const SizedBox(height: 16),
                            const ProgressNotice(
                              'Đổi chỉ tiêu chỉ tính lại tỷ lệ, không ghi thêm tiến độ. Toàn bộ lịch sử được giữ nguyên.',
                              warning: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                    LearningError(writeError),
                    const SizedBox(height: 20),
                    FeatureButton(
                      saving
                          ? 'Đang lưu…'
                          : pending != null
                          ? 'Thử lưu lại'
                          : _editing
                          ? 'Lưu thay đổi'
                          : 'Tạo mục tiêu',
                      key: const ValueKey('save-goal'),
                      onPressed: saving ? null : _save,
                    ),
                    const SizedBox(height: 12),
                    FeatureButton(
                      _editing ? 'Hủy thay đổi' : 'Hủy',
                      secondary: true,
                      onPressed: saving
                          ? null
                          : () => leaveLearning('/progress'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
