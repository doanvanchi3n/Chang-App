import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../home/data/dashboard_provider.dart';
import '../../tasks/presentation/inbox_provider.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/personal_repository.dart';
import '../domain/personal_settings.dart';
import 'widgets/personal_surface.dart';

class DayReviewPage extends ConsumerStatefulWidget {
  const DayReviewPage({super.key, this.initialDay});
  final DateTime? initialDay;
  @override
  ConsumerState<DayReviewPage> createState() => _DayReviewPageState();
}

class _DayReviewPageState extends ConsumerState<DayReviewPage> {
  late DateTime _day;
  final _choices = <String, String>{};
  List<DayReviewTask>? _snapshot;
  String? _error, _request, _payload;
  bool _busy = false, _saved = false;
  bool get _dirty => _choices.values.any((v) => v != 'keep');
  @override
  void initState() {
    super.initState();
    _day = studyDay(widget.initialDay ?? studyToday());
    if (_day.isAfter(studyToday())) _day = studyToday();
    final firstDay = studyNextDay(studyToday(), -366);
    if (_day.isBefore(firstDay)) _day = firstDay;
  }

  Future<void> _pickDay() async {
    if (_busy) return;
    if (_dirty &&
        !await showChangConfirmation(
          context,
          title: 'Đổi ngày rà soát?',
          message: 'Các lựa chọn chưa lưu sẽ bị bỏ.',
          confirmLabel: 'Đổi ngày',
        )) {
      return;
    }
    if (!mounted) return;
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: studyNextDay(studyToday(), -366),
      lastDate: studyToday(),
    );
    if (day != null && mounted) {
      setState(() {
        _day = studyDay(day);
        _snapshot = null;
        _choices.clear();
        _error = null;
        _saved = false;
      });
    }
  }

  Future<void> _reload() async {
    if (_dirty &&
        !await showChangConfirmation(
          context,
          title: 'Tải lại công việc?',
          message:
              'Các lựa chọn chưa lưu sẽ bị bỏ. Danh sách mới nhất sẽ được tải.',
          confirmLabel: 'Tải lại',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _snapshot = null;
      _choices.clear();
      _error = null;
      _saved = false;
      ref.invalidate(dayReviewTasksProvider(_day));
    });
  }

  Future<void> _save() async {
    if (_busy || _snapshot == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final payload = jsonEncode({
      'day': studyDateKey(_day),
      'tasks': [
        for (final task in _snapshot!)
          {
            'id': task.id,
            'updated_at': task.updatedAt,
            'action': _choices[task.id] ?? 'keep',
          },
      ],
    });
    if (payload != _payload) {
      _payload = payload;
      _request = const Uuid().v4();
    }
    try {
      await ref
          .read(personalRepositoryProvider)
          .saveReview(_request!, _day, _snapshot!, _choices);
      if (!mounted) return;
      ref.invalidate(dashboardProvider);
      ref.invalidate(inboxProvider);
      ref.invalidate(dayReviewTasksProvider(_day));
      setState(() {
        _choices.clear();
        _snapshot = null;
        _saved = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = personalError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _later() async {
    if (_busy) return;
    if (_dirty &&
        !await showChangConfirmation(
          context,
          title: 'Để việc rà soát lại sau?',
          message: 'Các lựa chọn chưa lưu sẽ bị bỏ. Công việc giữ nguyên.',
          confirmLabel: 'Để sau',
          cancelLabel: 'Tiếp tục rà soát',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _choices.clear());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      } else {
        GoRouter.maybeOf(context)?.go('/');
      }
    });
  }

  Widget _summary(List<DayReviewTask> tasks) {
    Widget group(String key, String title) {
      final rows = tasks
          .where((t) => (_choices[t.id] ?? 'keep') == key)
          .toList();
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          key == 'tomorrow'
              ? Icons.calendar_month_outlined
              : Icons.inbox_outlined,
          color: changBlue,
        ),
        title: Text(title),
        subtitle: Text(
          '${rows.length} việc · ${rows.fold<int>(0, (sum, t) => sum + t.minutes)} phút',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: _busy || rows.isEmpty
            ? null
            : () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                useSafeArea: true,
                isScrollControlled: true,
                builder: (context) => ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .7,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        for (final task in rows)
                          ListTile(
                            title: Text(task.title),
                            subtitle: Text('${task.minutes} phút'),
                          ),
                        const Text(
                          'Đây là xem trước. Nhấn Lưu điều chỉnh để cập nhật công việc.',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      );
    }

    return FeatureCard(
      color: const Color(0xFFFFF9E9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Điều chỉnh dự kiến',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 22,
              color: changInk,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sau khi lưu, công việc sẽ được cập nhật theo lựa chọn của bạn.',
          ),
          group(
            'tomorrow',
            'Ngày kế tiếp, ${studyDateLabel(studyNextDay(_day))}',
          ),
          group('inbox', 'Hộp việc chưa lên kế hoạch'),
          const ProgressNotice(
            'Chỉ đổi ngày dự định học. Hạn nộp và lịch đã xếp không thay đổi.',
          ),
          const SizedBox(height: 16),
          FeatureButton(
            _busy ? 'Đang lưu…' : 'Lưu điều chỉnh',
            onPressed: _busy ? null : _save,
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: _busy ? null : _later,
            child: const Text('Để sau'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PersonalSurface(
    title: _day == studyToday()
        ? 'Khép lại hôm nay'
        : 'Rà soát ngày ${studyDateLabel(_day)}',
    subtitle: 'Rà soát các việc chưa hoàn thành và chọn bước tiếp theo.',
    dirty: _dirty,
    busy: _busy,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _pickDay,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(studyDateLabel(_day)),
          ),
        ),
        const SizedBox(height: 16),
        if (_error != null) ...[
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton(
            onPressed: _busy ? null : _reload,
            child: const Text('Tải lại công việc mới nhất'),
          ),
        ],
        if (_saved)
          const ProgressNotice(
            'Đã lưu điều chỉnh. Hạn nộp và lịch đã xếp được giữ nguyên.',
          ),
        ref
            .watch(dayReviewTasksProvider(_day))
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Column(
                children: [
                  Text(personalError(e)),
                  TextButton(onPressed: _reload, child: const Text('Thử lại')),
                ],
              ),
              data: (data) {
                _snapshot ??= data;
                final tasks = _snapshot!;
                if (tasks.isEmpty) {
                  return FeatureCard(
                    child: Column(
                      children: [
                        const Icon(
                          Icons.check_circle_outline,
                          size: 48,
                          color: Colors.green,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Không còn công việc chưa hoàn thành trong ngày này.',
                        ),
                        TextButton(
                          onPressed: () => GoRouter.maybeOf(context)?.go('/'),
                          child: const Text('Về hôm nay'),
                        ),
                      ],
                    ),
                  );
                }
                final list = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Các việc chưa hoàn thành (${tasks.length})',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: changInk,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final task in tasks)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: FeatureCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (task.project != null)
                                Text(
                                  task.project!,
                                  style: const TextStyle(color: changBlue),
                                ),
                              const SizedBox(height: 6),
                              Text(
                                task.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                  color: changInk,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${task.minutes} phút · Chưa hoàn thành',
                                style: const TextStyle(color: changMuted),
                              ),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<String>(
                                key: ValueKey(
                                  '${task.id}-${_choices[task.id]}',
                                ),
                                initialValue: _choices[task.id] ?? 'keep',
                                isExpanded: true,
                                decoration: changInput('Cách xử lý'),
                                items: [
                                  const DropdownMenuItem(
                                    value: 'keep',
                                    child: Text('Giữ trong ngày này'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'tomorrow',
                                    child: Text(
                                      'Chuyển sang ${studyDateLabel(studyNextDay(_day))}',
                                    ),
                                  ),
                                  const DropdownMenuItem(
                                    value: 'inbox',
                                    child: Text('Trả về hộp việc'),
                                  ),
                                ],
                                onChanged: _busy
                                    ? null
                                    : (v) => setState(() {
                                        _choices[task.id] = v!;
                                        _saved = false;
                                      }),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const ProgressNotice(
                      'Bạn có thể giữ việc trong ngày đang rà soát.',
                    ),
                  ],
                );
                return LayoutBuilder(
                  builder: (context, size) => size.maxWidth >= 900
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 2, child: list),
                            const SizedBox(width: 24),
                            Expanded(child: _summary(tasks)),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            list,
                            const SizedBox(height: 20),
                            _summary(tasks),
                          ],
                        ),
                );
              },
            ),
      ],
    ),
  );
}
