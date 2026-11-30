import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../goals/domain/study_goal.dart';
import '../../progress/data/learning_repository.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/statistics_repository.dart';
import '../domain/weekly_statistics.dart';
import 'statistics_widgets.dart';

class WeeklyReviewPage extends ConsumerStatefulWidget {
  const WeeklyReviewPage({super.key, this.initialWeek});
  final DateTime? initialWeek;
  @override
  ConsumerState<WeeklyReviewPage> createState() => _WeeklyReviewPageState();
}

class _WeeklyReviewPageState extends ConsumerState<WeeklyReviewPage> {
  late DateTime _week = studyWeek(widget.initialWeek ?? studyToday());
  final _editor = GlobalKey<_ReviewEditorState>();
  bool _leaving = false;

  Future<void> _navigate({DateTime? week, String? path}) async {
    if (!await (_editor.currentState?.mayLeave() ?? Future.value(true)) ||
        !mounted) {
      return;
    }
    if (week != null) {
      setState(() => _week = week);
      return;
    }
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (path != null) {
        GoRouter.maybeOf(context)?.go(path);
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context);
      } else {
        GoRouter.maybeOf(context)?.go('/progress?tab=statistics');
      }
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _navigate();
    },
    child: ProgressSurface(
      title: 'Nhìn lại tuần này',
      onBack: () => _navigate(),
      onNavigate: (path) => _navigate(path: path),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatisticsWeekPicker(
            week: _week,
            onChanged: (value) => _navigate(week: value),
          ),
          const SizedBox(height: 12),
          ref
              .watch(weeklyStatisticsProvider(_week))
              .when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => StatisticsLoadError(
                  onRetry: () =>
                      ref.invalidate(weeklyStatisticsProvider(_week)),
                ),
                data: (data) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      statisticsAsOf(data),
                      style: const TextStyle(color: changMuted),
                    ),
                    const SizedBox(height: 16),
                    StatisticsTotals(
                      data,
                      sessionValue: _weeklyGoal == null
                          ? null
                          : '${quantityLabel(_weeklyGoal!.current)}/${quantityLabel(_weeklyGoal!.target)}',
                      sessionSubtitle: _weeklyGoal == null
                          ? null
                          : 'phiên theo mục tiêu (ít nhất ${_weeklyGoal!.minimumMinutes} phút)',
                    ),
                    const SizedBox(height: 18),
                    if (data.bestStartHour != null) ...[
                      ProgressNotice(
                        'Bạn ghi nhận nhiều thời gian nhất ở các phiên bắt đầu lúc ${data.bestStartHour.toString().padLeft(2, '0')}:00–${((data.bestStartHour! + 1) % 24).toString().padLeft(2, '0')}:00. Có thể thử khung giờ này cho lần học tiếp theo.',
                      ),
                      const SizedBox(height: 18),
                    ],
                  ],
                ),
              ),
          _ReviewEditor(
            key: _editor,
            week: _week,
            onLeave: () => _navigate(),
            onNavigate: (path) => _navigate(path: path),
          ),
        ],
      ),
    ),
  );

  StudyGoal? get _weeklyGoal =>
      (ref.watch(goalListProvider).asData?.value ?? const <StudyGoal>[])
          .where(
            (goal) =>
                goal.automatic &&
                goal.startDate == _week &&
                goal.deadline == studyNextDay(_week, 6),
          )
          .firstOrNull;
}

class _ReviewEditor extends ConsumerStatefulWidget {
  const _ReviewEditor({
    super.key,
    required this.week,
    required this.onLeave,
    required this.onNavigate,
  });
  final DateTime week;
  final VoidCallback onLeave;
  final ValueChanged<String> onNavigate;
  @override
  ConsumerState<_ReviewEditor> createState() => _ReviewEditorState();
}

class _ReviewEditorState extends ConsumerState<_ReviewEditor> {
  final _difficulty = TextEditingController(), _next = TextEditingController();
  final _helped = <String>{};
  bool _initialized = false, _dirty = false, _saving = false, _stale = false;
  int _revision = 0;
  String? _error;
  Map<String, dynamic>? _pending;
  bool get _locked => _saving || _pending != null || _stale;

  @override
  void didUpdateWidget(covariant _ReviewEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.week != widget.week) _reset();
  }

  void _reset() {
    _initialized = false;
    _dirty = false;
    _stale = false;
    _pending = null;
    _helped.clear();
    _difficulty.clear();
    _next.clear();
    _revision = 0;
    _error = null;
  }

  @override
  void dispose() {
    _difficulty.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<bool> mayLeave() async {
    if (_saving) return false;
    if (!_dirty && _pending == null) return true;
    return showChangConfirmation(
      context,
      title: _pending == null
          ? 'Bỏ ghi chú chưa lưu?'
          : 'Rời khi chưa nhận được kết quả?',
      message: _pending == null
          ? 'Thông tin bạn vừa nhập chưa được lưu.'
          : 'Bạn có thể thử lưu lại để kiểm tra kết quả trước khi rời.',
      confirmLabel: 'Rời trang',
      cancelLabel: 'Ở lại',
    );
  }

  Future<void> _save() async {
    if (_saving || _stale) return;
    if (_difficulty.text.length > 2000 || _next.text.length > 2000) {
      setState(() => _error = 'Mỗi ghi chú tối đa 2.000 ký tự.');
      return;
    }
    _pending ??= {
      'p_request': const Uuid().v4(),
      'p_week': studyDateKey(widget.week),
      'p_helped': _helped.toList()..sort(),
      'p_difficulty': _difficulty.text.trim(),
      'p_next_step': _next.text.trim(),
      'p_expected': _revision,
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(statisticsRepositoryProvider)
          .saveReview(_pending!);
      if (!mounted) return;
      setState(() {
        _revision = result.revision;
        _dirty = false;
        _pending = null;
      });
      ref.invalidate(weeklyReviewProvider(widget.week));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã lưu ghi chú nhìn lại tuần.')),
      );
    } catch (error) {
      if (!mounted) return;
      final code = error is PostgrestException ? error.code : null;
      final definite = [
        '22023',
        '42501',
        '40001',
        '23505',
        'PGRST202',
        '42883',
        '42P01',
      ].contains(code);
      setState(() {
        if (definite) _pending = null;
        _stale = code == '40001';
        _error = _stale
            ? 'Ghi chú đã thay đổi ở nơi khác. Tải bản mới trước khi chỉnh sửa tiếp.'
            : ['PGRST202', '42883', '42P01'].contains(code)
            ? 'Chưa thể lưu ghi chú. Vui lòng thử lại sau.'
            : definite
            ? 'Chưa lưu được. Kiểm tra nội dung rồi thử lại.'
            : 'Chưa xác nhận được kết quả. Thử lưu lại sẽ giữ nguyên yêu cầu để tránh lưu hai lần.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ref
      .watch(weeklyReviewProvider(widget.week))
      .when(
        loading: () => const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => StatisticsLoadError(
          onRetry: () => ref.invalidate(weeklyReviewProvider(widget.week)),
        ),
        data: (review) {
          if (!_initialized) {
            _initialized = true;
            _helped.addAll(review?.helped ?? []);
            _difficulty.text = review?.difficulty ?? '';
            _next.text = review?.nextStep ?? '';
            _revision = review?.revision ?? 0;
          }
          final today = ref.watch(learningTodayProvider);
          if (widget.week.isAfter(today)) {
            return const ProgressNotice(
              'Bạn có thể ghi chú khi tuần này bắt đầu.',
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              final form = _form();
              final aside = _aside();
              return constraints.maxWidth >= 850
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 2, child: form),
                        const SizedBox(width: 20),
                        Expanded(child: aside),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [form, const SizedBox(height: 16), aside],
                    );
            },
          );
        },
      );

  Widget _form() => FeatureCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_dirty) ...[
          const ProgressNotice('Có thay đổi chưa lưu.', warning: true),
          const SizedBox(height: 16),
        ],
        const Text(
          'Điều gì đã giúp bạn?',
          style: TextStyle(
            color: changInk,
            fontWeight: FontWeight.w800,
            fontSize: 21,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Chọn một hoặc nhiều yếu tố.',
          style: TextStyle(color: changMuted),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in reviewFactors.entries)
              FilterChip(
                label: Text(item.value),
                selected: _helped.contains(item.key),
                onSelected: _locked
                    ? null
                    : (selected) => setState(() {
                        selected
                            ? _helped.add(item.key)
                            : _helped.remove(item.key);
                        _dirty = true;
                      }),
                selectedColor: changSoft,
                checkmarkColor: changBlue,
              ),
          ],
        ),
        const SizedBox(height: 24),
        TextField(
          key: const ValueKey('review-difficulty'),
          controller: _difficulty,
          enabled: !_locked,
          minLines: 3,
          maxLines: 6,
          maxLength: 2000,
          decoration: changInput(
            'Điều gì làm bạn khó bắt đầu? (không bắt buộc)',
          ),
          onChanged: (_) => setState(() {
            _dirty = true;
            _error = null;
          }),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('review-next-step'),
          controller: _next,
          enabled: !_locked,
          minLines: 3,
          maxLines: 6,
          maxLength: 2000,
          decoration: changInput('Một điều muốn thử tiếp (không bắt buộc)'),
          onChanged: (_) => setState(() {
            _dirty = true;
            _error = null;
          }),
        ),
        const SizedBox(height: 12),
        const ProgressNotice(
          'Bạn có thể bỏ qua các câu hỏi này. Ghi chú chỉ được lưu khi bạn chọn Lưu ghi chú.',
        ),
        LearningError(_error),
        if (_stale)
          TextButton(
            onPressed: () async {
              if (!await mayLeave() || !mounted) return;
              setState(_reset);
              ref.invalidate(weeklyReviewProvider(widget.week));
            },
            child: const Text('Tải bản mới'),
          ),
      ],
    ),
  );

  Widget _aside() {
    final goals =
        ref.watch(goalListProvider).asData?.value ?? const <StudyGoal>[];
    final relevant = goals
        .where(
          (goal) =>
              goal.automatic &&
              !goal.startDate.isAfter(studyNextDay(widget.week, 6)) &&
              (goal.deadline == null || !goal.deadline!.isBefore(widget.week)),
        )
        .toList();
    final goal = relevant.isEmpty ? null : relevant.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LearningMascot('Nhìn lại để hiểu cách học của mình.'),
        const SizedBox(height: 16),
        if (goal != null)
          FeatureCard(
            color: const Color(0xFFFFF9E9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Mục tiêu liên quan:',
                  style: TextStyle(color: changMuted),
                ),
                const SizedBox(height: 8),
                Text(
                  goal.title,
                  style: const TextStyle(
                    color: changInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                ProgressMeter(
                  current: goal.current,
                  target: goal.target,
                  unit: goal.unit,
                ),
                TextButton(
                  onPressed: () => widget.onNavigate('/goals/${goal.id}/edit'),
                  child: const Text('Điều chỉnh mục tiêu →'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        FeatureButton(
          _saving
              ? 'Đang lưu…'
              : _pending != null
              ? 'Thử lưu lại'
              : 'Lưu ghi chú',
          onPressed: _saving || _stale ? null : _save,
        ),
        const SizedBox(height: 10),
        FeatureButton(
          'Để sau',
          secondary: true,
          onPressed: _saving ? null : widget.onLeave,
        ),
      ],
    );
  }
}
