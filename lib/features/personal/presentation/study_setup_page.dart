import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/personal_repository.dart';
import '../domain/personal_settings.dart';
import 'personal_runtime.dart';

class StudySetupPage extends ConsumerStatefulWidget {
  const StudySetupPage({
    super.key,
    this.initial = const StudySetup(),
    this.initialStep = 0,
    this.editOnly = false,
  });
  final StudySetup initial;
  final int initialStep;
  final bool editOnly;
  @override
  ConsumerState<StudySetupPage> createState() => _StudySetupPageState();
}

class _StudySetupPageState extends ConsumerState<StudySetupPage> {
  late StudySetup _draft = widget.initial;
  late int _step = widget.initialStep;
  bool _busy = false, _leaving = false;
  String? _error, _request, _payload;
  void _exit(Object? result) {
    if (_busy) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, result);
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!widget.editOnly && _step == 0) {
      setState(() {
        if (_draft.priorities.isEmpty) {
          _error = 'Chọn ít nhất một ưu tiên hoặc bỏ qua thiết lập.';
        } else {
          _step = 1;
          _error = null;
        }
      });
      return;
    }
    final error = _draft.validationError;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (widget.editOnly) {
      _exit(_draft);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final account = await ref.read(personalSettingsProvider.future);
      final value = account.copyWith(setup: _draft);
      final payload = jsonEncode(value.toJson());
      if (_payload != payload) {
        _payload = payload;
        _request = const Uuid().v4();
      }
      final saved = await ref
          .read(personalRepositoryProvider)
          .saveProfile(_request!, value, finishSetup: true);
      if (!mounted) return;
      await ref.read(personalRuntimeProvider.notifier).apply(saved);
      if (!mounted) return;
      setState(() => _busy = false);
      _exit(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = personalError(e);
        });
      }
    }
  }

  Future<void> _time(int index, bool start) async {
    final w = _draft.windows[index];
    final m = start ? w.start : w.end;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: (m ~/ 60).clamp(0, 23),
        minute: m == 1440 ? 59 : m % 60,
      ),
      helpText: start ? 'Bắt đầu ưu tiên' : 'Kết thúc ưu tiên',
      builder: (context, child) => Theme(
        data: changPickerTheme(context),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      ),
    );
    if (time != null && mounted) {
      final minutes = time.hour * 60 + time.minute;
      setState(() {
        final windows = [..._draft.windows];
        windows[index] = StudyWindow(
          start ? minutes : w.start,
          start ? w.end : minutes,
        );
        _draft = _draft.copyWith(windows: windows);
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) {
        if (_step == 1 && !widget.editOnly) {
          setState(() => _step = 0);
        } else {
          _exit(null);
        }
      }
    },
    child: Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppLayout.pagePadding(context),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      const Text(
                        'chặng',
                        style: TextStyle(
                          color: changInk,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (!widget.editOnly)
                        TextButton(
                          onPressed: _busy ? null : () => _exit(true),
                          child: const Text('Bỏ qua thiết lập'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.editOnly
                        ? 'Chỉnh sửa sở thích'
                        : 'Bước ${_step + 1}/2',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: changMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: SizedBox(
                      width: 160,
                      child: LinearProgressIndicator(
                        value: _step == 0 ? 0.5 : 1,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  LayoutBuilder(
                    builder: (context, size) => Flex(
                      direction: size.maxWidth > 700
                          ? Axis.horizontal
                          : Axis.vertical,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (size.maxWidth > 700)
                          Companion(
                            child: SvgPicture.asset(
                              'assets/mascot/reading.svg',
                              height: 140,
                            ),
                          ),
                        if (size.maxWidth > 700) const SizedBox(width: 24),
                        if (size.maxWidth > 700)
                          Expanded(child: _heading())
                        else
                          _heading(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_step == 0)
                    _priorities()
                  else
                    LayoutBuilder(
                      builder: (context, size) => size.maxWidth > 850
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 2, child: _times()),
                                const SizedBox(width: 24),
                                Expanded(child: _preview()),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _times(),
                                const SizedBox(height: 16),
                                _preview(),
                              ],
                            ),
                    ),
                  if (_step == 0) ...[
                    const SizedBox(height: 16),
                    const ProgressNotice(
                      'Các lựa chọn giúp gợi ý thiết lập; không tự tạo công việc.',
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () {
                                  if (_step == 1 && !widget.editOnly) {
                                    setState(() => _step = 0);
                                  } else {
                                    _exit(null);
                                  }
                                },
                          icon: const Icon(Icons.arrow_back),
                          label: const Text('Quay lại'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FeatureButton(
                        _busy
                            ? 'Đang lưu…'
                            : widget.editOnly
                            ? 'Dùng lựa chọn này'
                            : _step == 0
                            ? 'Tiếp tục'
                            : 'Lưu và vào Chặng',
                        onPressed: _busy ? null : _save,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Widget _heading() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        _step == 0
            ? 'Bạn muốn Chặng hỗ trợ điều gì?'
            : 'Bạn thường muốn học lúc nào?',
        style: const TextStyle(
          fontSize: 28,
          color: changInk,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        _step == 0
            ? 'Chọn một hoặc nhiều mục. Bạn có thể đổi sau.'
            : 'Đây là thời gian ưu tiên, không phải lịch hẹn cố định.',
        style: const TextStyle(color: changMuted, fontSize: 17),
      ),
    ],
  );
  Widget _priorities() => LayoutBuilder(
    builder: (context, size) {
      final width = size.maxWidth > 700
          ? (size.maxWidth - 16) / 2
          : size.maxWidth;
      const icons = [
        Icons.checklist,
        Icons.calendar_month,
        Icons.school_outlined,
        Icons.bar_chart,
      ];
      const descriptions = [
        'Biết việc nào cần làm trước.',
        'Xây dựng nhịp học phù hợp.',
        'Chia việc ôn tập thành các bước.',
        'Nhìn lại những gì đã thực hiện.',
      ];
      return Wrap(
        spacing: 16,
        runSpacing: 14,
        children: [
          for (var i = 0; i < studyPriorities.length; i++)
            SizedBox(
              width: width,
              child: Builder(
                builder: (context) {
                  final key = studyPriorities.keys.elementAt(i);
                  final selected = _draft.priorities.contains(key);
                  return Semantics(
                    selected: selected,
                    button: true,
                    child: Material(
                      color: selected ? changSoft : Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: selected ? changBlue : changBorder,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: _busy
                            ? null
                            : () => setState(() {
                                final list = [..._draft.priorities];
                                selected ? list.remove(key) : list.add(key);
                                _draft = _draft.copyWith(priorities: list);
                              }),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 25,
                                backgroundColor: const Color(0xFFFFF0CA),
                                child: Icon(icons[i], color: changBlue),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      studyPriorities[key]!,
                                      style: const TextStyle(
                                        color: changInk,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      descriptions[i],
                                      style: const TextStyle(color: changMuted),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                selected
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: selected ? changBlue : changMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      );
    },
  );
  Widget _times() => FeatureCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Ngày ưu tiên',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: changInk,
            fontSize: 20,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(
                label: Text(d == 7 ? 'CN' : 'T${d + 1}'),
                selected: _draft.weekdays.contains(d),
                onSelected: _busy
                    ? null
                    : (v) => setState(() {
                        final days = [..._draft.weekdays];
                        v ? days.add(d) : days.remove(d);
                        days.sort();
                        _draft = _draft.copyWith(weekdays: days);
                      }),
              ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Khung giờ ưu tiên',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: changInk,
            fontSize: 20,
          ),
        ),
        for (var i = 0; i < _draft.windows.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => _time(i, true),
                  child: Text('Từ ${minuteLabel(_draft.windows[i].start)}'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _time(i, false),
                  child: Text('Đến ${minuteLabel(_draft.windows[i].end)}'),
                ),
                if (_draft.windows.length > 1)
                  IconButton(
                    tooltip: 'Bỏ khung giờ ${i + 1}',
                    onPressed: _busy
                        ? null
                        : () => setState(
                            () => _draft = _draft.copyWith(
                              windows: [..._draft.windows]..removeAt(i),
                            ),
                          ),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
        if (_draft.windows.length < 4)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy
                  ? null
                  : () => setState(
                      () => _draft = _draft.copyWith(
                        windows: [
                          ..._draft.windows,
                          const StudyWindow(1080, 1140),
                        ],
                      ),
                    ),
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Thêm khung giờ'),
            ),
          ),
        const SizedBox(height: 16),
        const Text(
          'Thời lượng phiên mặc định',
          style: TextStyle(fontWeight: FontWeight.w800, color: changInk),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final m in [15, 25, 45])
              ChoiceChip(
                label: Text('$m phút'),
                selected: _draft.focusMinutes == m,
                onSelected: _busy
                    ? null
                    : (_) => setState(
                        () => _draft = _draft.copyWith(focusMinutes: m),
                      ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _draft.breakMinutes,
          decoration: changInput('Nghỉ giữa phiên'),
          items: [
            for (final m in [0, 5, 10, 15])
              DropdownMenuItem(value: m, child: Text('$m phút')),
          ],
          onChanged: _busy
              ? null
              : (m) =>
                    setState(() => _draft = _draft.copyWith(breakMinutes: m)),
        ),
        const SizedBox(height: 12),
        const Text('Giờ Việt Nam (UTC+7)', style: TextStyle(color: changMuted)),
      ],
    ),
  );
  Widget _preview() => FeatureCard(
    color: const Color(0xFFFFF9E9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Thiết lập của bạn',
          style: TextStyle(
            fontSize: 22,
            color: changInk,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _draft.weekdays
              .map((d) => d == 7 ? 'Chủ Nhật' : 'Thứ ${d + 1}')
              .join(', '),
        ),
        const Divider(height: 28),
        for (final w in _draft.windows)
          Text('${minuteLabel(w.start)} – ${minuteLabel(w.end)}'),
        const Divider(height: 28),
        Text(
          'Phiên ${_draft.focusMinutes} phút · Nghỉ ${_draft.breakMinutes} phút',
        ),
        const SizedBox(height: 20),
        const ProgressNotice(
          'Chỉ lưu sở thích. Chưa tạo lịch, mục tiêu hay lời nhắc.',
        ),
      ],
    ),
  );
}
