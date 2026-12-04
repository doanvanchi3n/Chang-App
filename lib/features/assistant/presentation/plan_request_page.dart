import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:go_router/go_router.dart';

import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../app/widgets/confirmation_dialog.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/assistant_repository.dart';
import '../data/plan_lifecycle_repository.dart';
import '../domain/assistant.dart';
import 'plan_generation_page.dart';
import 'assistant_activity_page.dart';
import 'widgets/assistant_surface.dart';

class AssistantPlanRouteData {
  const AssistantPlanRouteData({required this.conversationId, this.request});
  final String conversationId;
  final AssistantPlanningRequest? request;
}

class PlanRequestPage extends ConsumerStatefulWidget {
  const PlanRequestPage({
    super.key,
    required this.conversationId,
    this.initialRequest,
  });
  final String conversationId;
  final AssistantPlanningRequest? initialRequest;
  @override
  ConsumerState<PlanRequestPage> createState() => _PlanRequestPageState();
}

class _PlanRequestPageState extends ConsumerState<PlanRequestPage> {
  late AssistantPlanningRequest _request;
  final _invalidDurations = <String>{};
  bool _invalidBreak = false;
  String? _error;
  bool _working = false;
  String? _proposalId, _proposalPayload;
  late String _baseline;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _request =
        widget.initialRequest ??
        AssistantPlanningRequest(
          day: DateTime.now().toUtc().add(const Duration(hours: 7)).hour >= 22
              ? studyNextDay(studyToday())
              : studyToday(),
          startMinute: _initialStart(),
          endMinute: _initialStart() + 60,
          tasks: const [],
        );
    _baseline = jsonEncode(_request.toJson());
  }

  int _initialStart() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    // A whole hour remains available, including when this screen opens late.
    return now.hour >= 22
        ? 18 * 60
        : ((now.hour * 60 + now.minute + 15) ~/ 15) * 15;
  }

  Future<void> _back({String? path}) async {
    if (_working || _leaving) return;
    if (jsonEncode(_request.toJson()) != _baseline ||
        _invalidDurations.isNotEmpty ||
        _invalidBreak) {
      final leave = await showChangConfirmation(
        context,
        title: 'Rời yêu cầu đang chỉnh?',
        message: 'Thông tin vừa chỉnh chưa được lưu thành bản nháp.',
        confirmLabel: 'Rời trang',
        cancelLabel: 'Ở lại',
      );
      if (!leave || !mounted) return;
    }
    if (!mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (path != null) {
        GoRouter.maybeOf(context)?.go(path);
      } else {
        Navigator.of(context).maybePop();
      }
    });
  }

  Future<void> _date() async {
    final day = await showChangDate(
      context,
      initial: _request.day,
      now: studyToday(),
      firstDate: studyToday(),
      lastDate: studyNextDay(studyToday(), 366),
      title: 'Ngày học',
    );
    if (day != null && mounted) {
      setState(() => _request = _request.copyWith(day: day));
    }
  }

  Future<void> _time(bool start) async {
    final current = start ? _request.startMinute : _request.endMinute;
    final chosen = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: (current ~/ 60).clamp(0, 23),
        minute: current == 1440 ? 59 : current % 60,
      ),
      helpText: start ? 'Bắt đầu học' : 'Kết thúc học',
      builder: (context, child) => Theme(
        data: changPickerTheme(context),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        final minutes = chosen.hour * 60 + chosen.minute;
        _request = start
            ? _request.copyWith(startMinute: minutes)
            : _request.copyWith(endMinute: minutes);
      });
    }
  }

  Future<void> _tasks() async {
    final selected = await showModalBottomSheet<List<AssistantPlanningTask>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _AssistantTaskPicker(selected: _request.tasks),
    );
    if (selected != null && mounted) {
      setState(() {
        _request = _request.copyWith(tasks: selected);
        _invalidDurations.removeWhere(
          (id) => !selected.any((task) => task.taskId == id),
        );
      });
    }
  }

  Future<void> _generate() async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final preferences = await ref.read(
        assistantDataPreferencesProvider.future,
      );
      if (!mounted) return;
      if (!preferences.selectedTasks) {
        setState(() {
          _working = false;
          _error = 'Quyền dùng công việc đã tắt. Mở Dữ liệu và hoạt động AI để bật trước khi tạo yêu cầu mới.';
        });
        return;
      }
      if (!preferences.daySchedule) {
        setState(() => _request = _request.copyWith(useDaySchedule: false));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _working = false;
          _error = assistantErrorMessage(e);
        });
      }
      return;
    }
    final error = _invalidDurations.isNotEmpty || _invalidBreak
        ? 'Nhập số phút nguyên hợp lệ cho từng công việc và thời gian nghỉ.'
        : _request.validationError;
    if (error != null) {
      setState(() {
        _working = false;
        _error = error;
      });
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });
    final payload = jsonEncode(_request.toJson());
    if (_proposalPayload != payload) {
      _proposalPayload = payload;
      _proposalId = const Uuid().v4();
    }
    final result = await Navigator.of(context).push<AssistantDraftProposal>(
      MaterialPageRoute(
        builder: (_) => PlanGenerationPage(
          conversationId: widget.conversationId,
          request: _request,
          proposalId: _proposalId,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _working = false);
    if (result != null) {
      _baseline = jsonEncode(_request.toJson());
      final viewed = await Navigator.of(context).push<AssistantDraftProposal>(
        MaterialPageRoute(
          builder: (_) => PlanDraftPreviewPage(proposal: result),
        ),
      );
      if (viewed != null && !viewed.isDraft) {
        _proposalId = null;
        _proposalPayload = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: AssistantSurface(
      title: 'Kiểm tra yêu cầu',
      onBack: _back,
      onNavigate: (path) => _back(path: path),
      child: SingleChildScrollView(
        padding: AppLayout.pagePadding(context),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppLayout.maxDesktopWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (AppLayout.isDesktop(context))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _back,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Về hội thoại'),
                    ),
                  ),
                const Text(
                  'Kiểm tra yêu cầu lập kế hoạch',
                  style: TextStyle(
                    fontSize: 28,
                    color: changInk,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Điều chỉnh thông tin trước khi tạo bản nháp.',
                  style: TextStyle(color: changMuted, fontSize: 16),
                ),
                const SizedBox(height: 24),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 920;
                    return wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 3, child: _form()),
                              const SizedBox(width: 24),
                              Expanded(flex: 2, child: _summary()),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _form(),
                              const SizedBox(height: 20),
                              _summary(),
                            ],
                          );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _form() => FeatureCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProgressPicker(
          'Ngày học',
          studyDateLabel(_request.day),
          icon: Icons.calendar_month_outlined,
          onTap: _date,
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final fields = [
              ProgressPicker(
                'Từ',
                assistantMinuteLabel(_request.startMinute),
                icon: Icons.schedule,
                onTap: () => _time(true),
              ),
              ProgressPicker(
                'Đến',
                assistantMinuteLabel(_request.endMinute),
                icon: Icons.schedule,
                onTap: () => _time(false),
              ),
            ];
            return constraints.maxWidth < 300 ||
                    MediaQuery.textScalerOf(context).scale(1) >= 1.7
                ? Column(children: fields)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: fields[0]),
                      const SizedBox(width: 16),
                      Expanded(child: fields[1]),
                    ],
                  );
          },
        ),
        Text(
          'Công việc được chọn (${_request.tasks.length})',
          style: const TextStyle(
            color: changInk,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 12),
        if (_request.tasks.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Chọn công việc bạn muốn dành thời gian thực hiện.',
              style: TextStyle(color: changMuted),
            ),
          ),
        for (var index = 0; index < _request.tasks.length; index++)
          _taskDuration(index),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('assistant-select-tasks'),
            onPressed: _tasks,
            icon: const Icon(Icons.add),
            label: const Text('Chọn công việc khác'),
          ),
        ),
        const Divider(height: 32, color: changBorder),
        TextFormField(
          key: const ValueKey('assistant-break-minutes'),
          initialValue: '${_request.breakMinutes}',
          keyboardType: TextInputType.number,
          decoration: changInput('Nghỉ giữa hai việc')
              .copyWith(suffixText: 'phút'),
          onChanged: (value) => setState(() {
            final minutes = int.tryParse(value.trim());
            _invalidBreak = minutes == null || minutes < 0 || minutes > 120;
            if (!_invalidBreak) {
              _request = _request.copyWith(breakMinutes: minutes);
            }
          }),
        ),
        const SizedBox(height: 10),
        const Text(
          'Thêm khoảng nghỉ giữa các công việc; không cộng nghỉ sau việc cuối.',
          style: TextStyle(color: changMuted, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _taskDuration(int index) {
    final task = _request.tasks[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: changBorder),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Icon(Icons.menu_book_outlined, color: changBlue),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      task.title,
                      style: const TextStyle(
                        color: changInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Bỏ công việc',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => setState(() {
                    final tasks = [..._request.tasks]..removeAt(index);
                    _request = _request.copyWith(tasks: tasks);
                    _invalidDurations.remove(task.taskId);
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: ValueKey('assistant-duration-${task.taskId}'),
              initialValue: '${task.minutes}',
              keyboardType: TextInputType.number,
              decoration: changInput('Thời lượng').copyWith(
                suffixText: 'phút',
                errorText: _invalidDurations.contains(task.taskId)
                    ? 'Từ 1 đến 1.440 phút'
                    : null,
              ),
              onChanged: (value) => setState(() {
                final minutes = int.tryParse(value.trim());
                if (minutes == null || minutes < 1 || minutes > 1440) {
                  _invalidDurations.add(task.taskId);
                } else {
                  _invalidDurations.remove(task.taskId);
                  final tasks = [..._request.tasks];
                  tasks[index] = task.copyWith(minutes: minutes);
                  _request = _request.copyWith(tasks: tasks);
                }
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summary() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FeatureCard(
        color: const Color(0xFFFFF8E3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Tổng thời gian',
              style: TextStyle(
                color: changInk,
                fontSize: 21,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${_request.studyMinutes} phút học + ${_request.totalMinutes - _request.studyMinutes} phút nghỉ = ${_request.totalMinutes} phút',
              style: const TextStyle(
                color: changInk,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Khung giờ đã chọn: ${_request.windowMinutes} phút',
              style: const TextStyle(color: changMuted),
            ),
            if (_request.totalMinutes > _request.windowMinutes) ...[
              const SizedBox(height: 12),
              AssistantError(_request.validationError!),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      FeatureCard(
        color: changSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Dữ liệu dùng cho đề xuất',
              style: TextStyle(
                color: changInk,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('${_request.tasks.length} công việc đã chọn'),
              value:
                  _request.useSelectedTasks &&
                  ref
                          .watch(assistantDataPreferencesProvider)
                          .asData
                          ?.value
                          .selectedTasks ==
                      true,
              onChanged:
                  _working ||
                      ref
                              .watch(assistantDataPreferencesProvider)
                              .asData
                              ?.value
                              .selectedTasks !=
                          true
                  ? null
                  : (value) => setState(
                      () => _request = _request.copyWith(
                        useSelectedTasks: value ?? false,
                      ),
                    ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('Lịch ngày ${studyDateLabel(_request.day)}'),
              value:
                  _request.useDaySchedule &&
                  ref
                          .watch(assistantDataPreferencesProvider)
                          .asData
                          ?.value
                          .daySchedule ==
                      true,
              onChanged:
                  _working ||
                      ref
                              .watch(assistantDataPreferencesProvider)
                              .asData
                              ?.value
                              .daySchedule !=
                          true
                  ? null
                  : (value) => setState(
                      () => _request = _request.copyWith(
                        useDaySchedule: value ?? false,
                      ),
                    ),
            ),
            const Text(
              'Không dùng ghi chú nhìn lại tuần hoặc hội thoại khác.',
              style: TextStyle(color: changMuted, fontSize: 13),
            ),
            TextButton(
              onPressed: _working
                  ? null
                  : () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AssistantActivityPage(),
                        ),
                      );
                      if (mounted) {
                        ref.invalidate(assistantDataPreferencesProvider);
                      }
                    },
              child: const Text('Dữ liệu và hoạt động AI'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const ProgressNotice(
        'Giữ nguyên lịch đã có. Đây chỉ là bản nháp; chưa có thay đổi nào được thêm vào lịch.',
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AssistantError(_error!),
        ),
      const SizedBox(height: 20),
      FeatureButton(
        'Tạo bản nháp',
        key: const ValueKey('assistant-generate-draft'),
        onPressed: _working ? null : _generate,
      ),
      const SizedBox(height: 10),
      FeatureButton(
        'Quay lại',
        onPressed: _working ? null : _back,
        secondary: true,
      ),
    ],
  );
}

String assistantMinuteLabel(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

class _AssistantTaskPicker extends ConsumerStatefulWidget {
  const _AssistantTaskPicker({required this.selected});
  final List<AssistantPlanningTask> selected;
  @override
  ConsumerState<_AssistantTaskPicker> createState() =>
      _AssistantTaskPickerState();
}

class _AssistantTaskPickerState extends ConsumerState<_AssistantTaskPicker> {
  late final Map<String, AssistantPlanningTask> _selected = {
    for (final task in widget.selected) task.taskId: task,
  };
  String _search = '';
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Chọn công việc',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: changInk,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: changInput('Tìm công việc...'),
              onChanged: (value) =>
                  setState(() => _search = value.trim().toLowerCase()),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ref
                  .watch(assistantTaskChoicesProvider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) => SingleChildScrollView(
                      child: AssistantError(
                        assistantErrorMessage(error),
                        onRetry: () =>
                            ref.invalidate(assistantTaskChoicesProvider),
                      ),
                    ),
                    data: (items) {
                      final visible = items
                          .where(
                            (item) =>
                                item.title.toLowerCase().contains(_search),
                          )
                          .toList();
                      return visible.isEmpty
                          ? const Center(
                              child: Text(
                                'Chưa có công việc phù hợp. Bạn có thể tạo việc ở mục Công việc.',
                                textAlign: TextAlign.center,
                              ),
                            )
                          : ListView.builder(
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final item = visible[index];
                                return CheckboxListTile(
                                  title: Text(item.title),
                                  subtitle: Text(
                                    '${item.projectName ?? 'Không thuộc dự án'} · ${item.minutes} phút',
                                  ),
                                  value: _selected.containsKey(item.id),
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  onChanged: (value) => setState(() {
                                    if (value == true) {
                                      _selected[item.id] =
                                          AssistantPlanningTask(
                                            taskId: item.id,
                                            title: item.title,
                                            minutes: item.minutes,
                                          );
                                    } else {
                                      _selected.remove(item.id);
                                    }
                                  }),
                                );
                              },
                            );
                    },
                  ),
            ),
            const SizedBox(height: 12),
            FeatureButton(
              'Chọn ${_selected.length} công việc',
              onPressed: () =>
                  Navigator.pop(context, _selected.values.toList()),
            ),
          ],
        ),
      ),
    ),
  );
}
