import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/adaptive_content.dart';
import '../../../app/widgets/choice_sheet.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/data/learning_repository.dart';
import '../../progress/presentation/learning_write_state.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../domain/study_habit.dart';

class HabitFormPage extends ConsumerStatefulWidget {
  const HabitFormPage({super.key, this.habit});
  final StudyHabit? habit;
  @override
  ConsumerState<HabitFormPage> createState() => _HabitFormPageState();
}

class _HabitFormPageState extends ConsumerState<HabitFormPage>
    with LearningWriteState {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title, _minutes;
  late final String _id;
  late DateTime _start;
  late List<int> _days;
  late bool _remind;
  late TimeOfDay _time;
  String? _goal;
  bool get _editing => widget.habit != null;
  String get _clock =>
      '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}';
  @override
  void initState() {
    super.initState();
    final h = widget.habit;
    _id = h?.id ?? const Uuid().v4();
    _title = TextEditingController(text: h?.title ?? '');
    _minutes = TextEditingController(text: '${h?.minutes ?? 15}');
    _start = h?.startDate ?? studyToday();
    _days = [...?h?.days];
    if (h == null) _days = [1, 2, 3, 4, 5, 6, 7];
    _goal = h?.goalId;
    _remind = h == null || h.reminder != null;
    _time = TimeOfDay(
      hour: int.tryParse(h?.reminder?.split(':').first ?? '') ?? 20,
      minute: int.tryParse(h?.reminder?.split(':').last ?? '') ?? 30,
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _chooseStart() async {
    final value = await showChangDate(
      context,
      now: studyToday(),
      initial: _start,
      title: 'Bắt đầu thói quen',
    );
    if (value != null && mounted) changed(() => _start = value);
  }

  Future<void> _chooseTime() async {
    final value = await showTimePicker(
      context: context,
      initialTime: _time,
      helpText: 'Giờ nhắc (Việt Nam)',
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
    if (value != null && mounted) changed(() => _time = value);
  }

  Future<void> _chooseGoal() async {
    final goals = ref.read(goalListProvider).asData?.value;
    if (goals == null) return;
    final value = await showChangChoices(
      context,
      title: 'Mục tiêu liên quan',
      subtitle: 'Liên kết để nhắc bạn về mục đích của thói quen.',
      selected: _goal ?? '',
      choices: [
        const ChangChoice('', 'Không liên kết mục tiêu'),
        for (final g in goals)
          ChangChoice(g.id, g.title, icon: Icons.track_changes),
      ],
    );
    if (value != null && mounted) {
      changed(() => _goal = value.isEmpty ? null : value);
    }
  }

  Future<void> _save() async {
    if (saving) return;
    if (pending == null) {
      if (!_form.currentState!.validate()) return;
      if (_days.isEmpty) {
        setState(() => writeError = 'Chọn ít nhất một ngày thực hiện.');
        return;
      }
    }
    final ok = await changeLearning('habit_save', _id, {
      'title': _title.text.trim(),
      'duration_minutes': int.tryParse(_minutes.text),
      'repeat_days': _days,
      'start_date': studyDateKey(_start),
      'reminder_time': _remind ? _clock : null,
      'linked_goal_id': _goal,
    }, expected: widget.habit?.updatedAt);
    if (!mounted || !ok) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _editing
              ? 'Đã lưu thay đổi thói quen.'
              : 'Đã tạo thói quen từ ${studyDateLabel(_start)}.',
        ),
      ),
    );
    await leaveLearning('/progress?tab=habits', saved: true, result: _start);
  }

  @override
  Widget build(BuildContext context) {
    final goals = ref.watch(goalListProvider);
    final linked = goals.asData?.value.where((g) => g.id == _goal).firstOrNull;
    return PopScope(
      canPop: leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leaveLearning('/progress?tab=habits');
      },
      child: ProgressSurface(
        title: _editing ? 'Chỉnh sửa thói quen' : 'Tạo thói quen',
        onBack: () => leaveLearning('/progress?tab=habits'),
        onNavigate: (path) => leaveLearning('/progress?tab=habits', path: path),
        child: Form(
          key: _form,
          onChanged: () => changed(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Chọn một hành động nhỏ có thể lặp lại.',
                style: TextStyle(color: changMuted),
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
                          key: const ValueKey('habit-title'),
                          controller: _title,
                          maxLength: 200,
                          decoration: changInput('Tên thói quen *').copyWith(
                            suffixIcon: IconButton(
                              tooltip: 'Xóa tên thói quen',
                              onPressed: () => changed(_title.clear),
                              icon: const Icon(Icons.close),
                            ),
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Nhập tên thói quen.'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          key: const ValueKey('habit-minutes'),
                          controller: _minutes,
                          keyboardType: TextInputType.number,
                          decoration: changInput('Thời lượng mỗi lần')
                              .copyWith(suffixText: 'phút'),
                          validator: (v) {
                            final n = int.tryParse(v ?? '');
                            return n == null || n < 1 || n > 1440
                                ? 'Nhập từ 1 đến 1440 phút.'
                                : null;
                          },
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Lịch thực hiện *',
                          style: TextStyle(
                            color: changInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        WeekdaySelector(
                          days: _days,
                          onChanged: (value) => changed(() => _days = value),
                        ),
                        const SizedBox(height: 20),
                        ProgressPicker(
                          'Bắt đầu từ *',
                          studyDateLabel(_start),
                          icon: Icons.calendar_today_outlined,
                          onTap: _editing ? null : _chooseStart,
                        ),
                        if (_editing)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 16),
                            child: ProgressNotice(
                              'Ngày bắt đầu được giữ nguyên. Đổi ngày lặp chỉ áp dụng từ hôm nay và không xóa lịch sử.',
                            ),
                          ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Nhắc tôi'),
                          subtitle: const Text(
                            'Nhắc trong ứng dụng khi đến giờ',
                          ),
                          value: _remind,
                          onChanged: (value) => changed(() => _remind = value),
                        ),
                        ProgressPicker(
                          'Giờ nhắc',
                          _remind ? _clock : 'Đã tắt nhắc',
                          icon: Icons.schedule,
                          onTap: _remind ? _chooseTime : null,
                        ),
                        ProgressPicker(
                          'Mục tiêu liên quan (tùy chọn)',
                          _goal == null
                              ? 'Không liên kết mục tiêu'
                              : linked?.title ?? 'Mục tiêu đã chọn',
                          icon: Icons.track_changes,
                          onTap: goals.hasValue ? _chooseGoal : null,
                        ),
                        if (goals.hasError)
                          TextButton(
                            onPressed: () => ref.invalidate(goalListProvider),
                            child: const Text('Tải lại mục tiêu liên quan'),
                          ),
                        const ProgressNotice(
                          'Đánh dấu thói quen không tự cộng số lượng vào mục tiêu liên quan.',
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Giờ Việt Nam (UTC+7)',
                          style: TextStyle(color: changMuted),
                        ),
                      ],
                    ),
                  ),
                ),
                secondary: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FeatureCard(
                      color: changSoft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Lịch của bạn',
                            style: TextStyle(
                              color: changInk,
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            _title.text.trim().isEmpty
                                ? 'Thói quen của bạn'
                                : _title.text.trim(),
                            style: const TextStyle(
                              color: changInk,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Divider(height: 32),
                          Text(
                            _days.isEmpty
                                ? 'Chưa chọn ngày thực hiện'
                                : weekdaysLabel(_days),
                          ),
                          const Divider(height: 32),
                          Text('${_minutes.text} phút mỗi lần'),
                          const Divider(height: 32),
                          Text(_remind ? 'Nhắc lúc $_clock' : 'Không nhắc'),
                          const Divider(height: 32),
                          Text('Bắt đầu ${studyDateLabel(_start)}'),
                          const SizedBox(height: 22),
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
                          : 'Tạo thói quen',
                      key: const ValueKey('save-habit'),
                      onPressed: saving ? null : _save,
                    ),
                    const SizedBox(height: 12),
                    FeatureButton(
                      'Hủy',
                      secondary: true,
                      onPressed: saving
                          ? null
                          : () => leaveLearning('/progress?tab=habits'),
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
