import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:go_router/go_router.dart';

import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/plan_lifecycle_repository.dart';
import '../domain/assistant.dart';
import '../domain/plan_lifecycle.dart';
import 'widgets/assistant_surface.dart';
import 'widgets/plan_widgets.dart';

class PlanEditPage extends ConsumerStatefulWidget {
  const PlanEditPage({super.key, required this.proposal});
  final AssistantDraftProposal proposal;
  @override
  ConsumerState<PlanEditPage> createState() => _PlanEditPageState();
}

class _PlanEditPageState extends ConsumerState<PlanEditPage> {
  late final _ids = [
    for (var i = 0; i < widget.proposal.items.length; i++) 'block-$i',
  ];
  late List<AssistantDraftItem> _items = [...widget.proposal.items];
  final _invalid = <String>{};
  String? _error, _editId, _editPayload;
  bool _busy = false, _leaving = false;
  bool get _dirty =>
      jsonEncode(_items.map((i) => i.toJson()).toList()) !=
          jsonEncode(widget.proposal.items.map((i) => i.toJson()).toList()) ||
      _invalid.isNotEmpty;

  Future<void> _back({String? path}) async {
    if (_busy || _leaving) return;
    if (_dirty &&
        !await showChangConfirmation(
          context,
          title: 'Hủy chỉnh sửa bản nháp?',
          message: 'Các thay đổi chưa lưu sẽ được bỏ. Bản nháp đã lưu và lịch của bạn được giữ nguyên.',
          confirmLabel: 'Hủy chỉnh sửa',
          cancelLabel: 'Tiếp tục sửa',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (path != null) {
        GoRouter.maybeOf(context)?.go(path);
      } else {
        Navigator.pop(context);
      }
    });
  }

  void _move(int old, int next) {
    if (next < 0 || next >= _items.length) return;
    setState(() {
      final first = _items.first.start;
      final item = _items.removeAt(old), id = _ids.removeAt(old);
      _items.insert(next, item);
      _ids.insert(next, id);
      _items = reflowAssistantDraft(_items, first);
      _error = null;
    });
  }

  void _duration(int index, String value) {
    final minutes = int.tryParse(value);
    setState(() {
      if (minutes == null ||
          minutes < 1 ||
          minutes > (_items[index].isBreak ? 120 : 1440)) {
        _invalid.add(_ids[index]);
        return;
      }
      _invalid.remove(_ids[index]);
      final old = _items[index];
      final delta = Duration(minutes: minutes - old.minutes);
      _items[index] = old.copyWith(
        end: old.start.add(Duration(minutes: minutes)),
      );
      for (var i = index + 1; i < _items.length; i++) {
        _items[i] = _items[i].copyWith(
          start: _items[i].start.add(delta),
          end: _items[i].end.add(delta),
        );
      }
      _error = null;
    });
  }

  Future<void> _time(int index, bool end) async {
    final item = _items[index];
    final clock = (end ? item.end : item.start).toUtc().add(
      const Duration(hours: 7),
    );
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: clock.hour, minute: clock.minute),
      helpText: end ? 'Giờ kết thúc khối' : 'Giờ bắt đầu khối',
      builder: (context, child) => Theme(
        data: changPickerTheme(context),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      ),
    );
    if (time == null || !mounted) return;
    final chosen = studyMidnightUtc(widget.proposal.request.day)
        .add(Duration(hours: time.hour, minutes: time.minute));
    if (end) {
      final minutes = chosen.difference(item.start).inMinutes;
      if (minutes < 1 || minutes > (item.isBreak ? 120 : 1440)) {
        setState(
          () => _error =
              'Giờ kết thúc phải sau giờ bắt đầu; khoảng nghỉ tối đa 120 phút.',
        );
        return;
      }
      // A new field key updates the displayed duration after choosing an end time.
      _duration(index, '$minutes');
      setState(() => _ids[index] = const Uuid().v4());
    } else {
      final delta = chosen.difference(item.start);
      setState(() {
        for (var i = index; i < _items.length; i++) {
          _items[i] = _items[i].copyWith(
            start: _items[i].start.add(delta),
            end: _items[i].end.add(delta),
          );
        }
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final error = _invalid.isNotEmpty
        ? 'Nhập số phút nguyên hợp lệ cho từng khối.'
        : validateAssistantDraft(widget.proposal.request, _items);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final payload = jsonEncode(_items.map((i) => i.toJson()).toList());
    if (_editPayload != payload) {
      _editPayload = payload;
      _editId = const Uuid().v4();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(planLifecycleRepositoryProvider)
          .edit(widget.proposal, _items, _editId!);
      if (!mounted) return;
      ref.invalidate(assistantActivitiesProvider);
      setState(() => _leaving = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context, saved);
      });
    } catch (e) {
      if (mounted) {
        ref.invalidate(assistantDraftCalendarProvider(widget.proposal.request));
        setState(() {
          _error = assistantErrorMessage(e);
          _busy = false;
        });
      }
    }
  }

  Future<void> _reload() async {
    if (_busy) return;
    if (_dirty &&
        !await showChangConfirmation(
          context,
          title: 'Tải lại bản nháp đã lưu?',
          message:
              'Bỏ các chỉnh sửa chưa lưu và mở phiên bản mới nhất từ máy chủ.',
          confirmLabel: 'Tải lại',
          cancelLabel: 'Tiếp tục sửa',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final latest = await ref
          .read(planLifecycleRepositoryProvider)
          .proposal(widget.proposal.id);
      if (!mounted) return;
      setState(() => _leaving = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context, latest);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = assistantErrorMessage(e);
        });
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
      title: 'Chỉnh sửa bản nháp',
      onBack: _back,
      onNavigate: (path) => _back(path: path),
      child: PlanPageBody(
        title: 'Chỉnh sửa bản nháp',
        badge: 'Chưa áp dụng',
        onBack: _back,
        subtitle: 'Điều chỉnh thứ tự, giờ và thời lượng trước khi lưu. Các khối phía sau dịch theo thay đổi thời gian.',
        children: [
          PlanColumns(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlanSummary(request: widget.proposal.request, items: _items),
                const SizedBox(height: 16),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: _items.length,
                  onReorderItem: _busy ? (_, _) {} : _move,
                  itemBuilder: (context, index) => Padding(
                    key: ValueKey(_ids[index]),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _block(index),
                  ),
                ),
                if (_items.isEmpty)
                  const ProgressNotice(
                    'Bản nháp cần ít nhất một khối tự học.',
                    warning: true,
                  ),
              ],
            ),
            side: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FeatureCard(
                  color: changSoft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'So sánh với kế hoạch trước',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: changInk,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Thứ tự trước: ${widget.proposal.items.map((i) => i.title).join(' → ')}',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Thứ tự mới: ${_items.map((i) => i.title).join(' → ')}',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                PlanCalendarNotice(proposal: widget.proposal, items: _items),
                const SizedBox(height: 14),
                const ProgressNotice(
                  'Thay đổi chỉ nằm trong bản nháp. Lịch của bạn chưa thay đổi.',
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AssistantError(_error!),
                  ),
                if (_error != null)
                  TextButton(
                    onPressed: _busy ? null : _reload,
                    child: const Text('Tải lại bản nháp đã lưu'),
                  ),
                const SizedBox(height: 20),
                FeatureButton(
                  _busy ? 'Đang lưu…' : 'Lưu bản nháp',
                  key: const ValueKey('plan-save-draft'),
                  onPressed: _busy ? null : _save,
                ),
                const SizedBox(height: 10),
                FeatureButton(
                  'Hủy chỉnh sửa',
                  secondary: true,
                  onPressed: _busy ? null : _back,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _block(int index) {
    final item = _items[index];
    return FeatureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (!_busy)
                ReorderableDragStartListener(
                  index: index,
                  child: const Tooltip(
                    message: 'Kéo để đổi thứ tự',
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(Icons.drag_indicator, color: changMuted),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    color: changInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Tùy chọn khối ${index + 1}',
                enabled: !_busy,
                onSelected: (value) {
                  if (value == 'up') _move(index, index - 1);
                  if (value == 'down') _move(index, index + 1);
                  if (value == 'remove') {
                    setState(() {
                      _invalid.remove(_ids[index]);
                      _ids.removeAt(index);
                      _items.removeAt(index);
                    });
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'up',
                    enabled: index > 0,
                    child: const Text('Chuyển lên'),
                  ),
                  PopupMenuItem(
                    value: 'down',
                    enabled: index < _items.length - 1,
                    child: const Text('Chuyển xuống'),
                  ),
                  const PopupMenuItem(
                    value: 'remove',
                    child: Text('Bỏ khối này'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: _busy ? null : () => _time(index, false),
                child: Text('Từ ${studyClock(item.start)}'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _time(index, true),
                child: Text('Đến ${studyClock(item.end)}'),
              ),
              SizedBox(
                width: 110,
                child: TextFormField(
                  key: ValueKey('duration-${_ids[index]}'),
                  initialValue: '${item.minutes}',
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  decoration: changInput('Phút').copyWith(
                    errorText: _invalid.contains(_ids[index])
                        ? 'Không hợp lệ'
                        : null,
                  ),
                  onChanged: (value) => _duration(index, value),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
