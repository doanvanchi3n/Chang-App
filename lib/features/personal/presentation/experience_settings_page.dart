import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/feature_surface.dart';
import '../../../app/widgets/confirmation_dialog.dart';
import '../../notifications/data/notification_repository.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/personal_repository.dart';
import '../domain/personal_settings.dart';
import 'personal_runtime.dart';
import 'widgets/personal_surface.dart';

class ExperienceSettingsPage extends ConsumerStatefulWidget {
  const ExperienceSettingsPage({super.key});
  @override
  ConsumerState<ExperienceSettingsPage> createState() =>
      _ExperienceSettingsPageState();
}

class _ExperienceSettingsPageState
    extends ConsumerState<ExperienceSettingsPage> {
  PersonalSettings? _value;
  ExperienceSettings? _original;
  String? _error, _request, _payload;
  bool _busy = false, _saved = false;
  bool get _dirty =>
      _value != null &&
      jsonEncode(_value!.experience.toJson()) !=
          jsonEncode(_original!.toJson());
  void _change(String key, Object value) => setState(() {
    _value = _value!.copyWith(
      experience: _value!.experience.change(key, value),
    );
    _saved = false;
    _error = null;
  });
  Future<void> _time(String key, int minute) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time != null && mounted) _change(key, time.hour * 60 + time.minute);
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final payload = jsonEncode(_value!.experience.toJson());
    if (payload != _payload) {
      _payload = payload;
      _request = const Uuid().v4();
    }
    try {
      final result = await ref
          .read(personalRepositoryProvider)
          .saveExperience(_request!, _value!);
      if (!mounted) return;
      await ref.read(personalRuntimeProvider.notifier).apply(result);
      if (!mounted) return;
      ref.invalidate(personalSettingsProvider);
      ref.invalidate(notificationListProvider);
      setState(() {
        _value = result;
        _original = result.experience;
        _saved = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = personalError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _switch(
    String title,
    String subtitle,
    IconData icon,
    String key,
    bool value,
  ) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    secondary: Icon(icon, color: changBlue),
    title: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.w700, color: changInk),
    ),
    subtitle: Text(subtitle),
    value: value,
    onChanged: _busy ? null : (v) => _change(key, v),
  );
  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: FeatureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: changInk,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => PersonalSurface(
    title: 'Cài đặt trải nghiệm',
    subtitle: 'Điều chỉnh cách Chặng đồng hành cùng bạn.',
    dirty: _dirty,
    busy: _busy,
    child: ref
        .watch(personalSettingsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Column(
            children: [
              Text(personalError(e)),
              TextButton(
                onPressed: () => ref.invalidate(personalSettingsProvider),
                child: const Text('Thử lại'),
              ),
            ],
          ),
          data: (data) {
            _value ??= data;
            _original ??= data.experience;
            final s = _value!.experience;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _section('Nhắc nhở trong ứng dụng', [
                  const Text(
                    'Các tùy chọn chỉ áp dụng trong Chặng, không thay đổi quyền thông báo trên thiết bị.',
                    style: TextStyle(color: changMuted),
                  ),
                  _switch(
                    'Nhắc lịch học',
                    'Nhắc về các buổi học theo kế hoạch.',
                    Icons.calendar_month_outlined,
                    'schedule_reminders',
                    s.scheduleReminders,
                  ),
                  _switch(
                    'Nhắc hạn công việc',
                    'Nhắc khi sắp đến hạn công việc.',
                    Icons.task_alt,
                    'task_reminders',
                    s.taskReminders,
                  ),
                  _switch(
                    'Gợi ý học tập',
                    'Hiện các gợi ý học tập phù hợp.',
                    Icons.lightbulb_outline,
                    'learning_suggestions',
                    s.learningSuggestions,
                  ),
                ]),
                _section('Giờ yên tĩnh', [
                  _switch(
                    'Tạm ẩn nhắc nhở',
                    'Thông báo nhắc lịch và gợi ý sẽ hiện lại sau khoảng giờ này.',
                    Icons.nightlight_outlined,
                    'quiet_enabled',
                    s.quietEnabled,
                  ),
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy || !s.quietEnabled
                            ? null
                            : () => _time('quiet_start', s.quietStart),
                        icon: const Icon(Icons.schedule),
                        label: Text('Từ ${minuteLabel(s.quietStart)}'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy || !s.quietEnabled
                            ? null
                            : () => _time('quiet_end', s.quietEnd),
                        icon: const Icon(Icons.schedule),
                        label: Text('Đến ${minuteLabel(s.quietEnd)}'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Giờ Việt Nam (UTC+7). Có thể chọn khoảng qua nửa đêm.',
                    style: TextStyle(color: changMuted),
                  ),
                ]),
                _section('Hiển thị và tương tác', [
                  _switch(
                    'Hiển thị bạn đồng hành',
                    'Hiển thị chú chim cánh cụt trong ứng dụng.',
                    Icons.person_outline,
                    'show_companion',
                    s.showCompanion,
                  ),
                  _switch(
                    'Giảm chuyển động',
                    'Dùng chuyển trạng thái nhẹ theo cài đặt trợ năng.',
                    Icons.auto_awesome_outlined,
                    'reduced_motion',
                    s.reducedMotion,
                  ),
                  _switch(
                    'Âm thanh tương tác',
                    'Phát âm thanh nhẹ khi chạm trong ứng dụng.',
                    Icons.volume_up_outlined,
                    'interaction_sounds',
                    s.interactionSounds,
                  ),
                ]),
                const ProgressNotice('Các thay đổi có hiệu lực sau khi lưu.'),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            if (_dirty &&
                                !await showChangConfirmation(
                                  context,
                                  title: 'Tải lại cài đặt?',
                                  message: 'Các chỉnh sửa chưa lưu sẽ bị bỏ.',
                                  confirmLabel: 'Tải lại',
                                )) {
                              return;
                            }
                            if (!mounted) return;
                            setState(() {
                              _value = null;
                              _original = null;
                              _error = null;
                              ref.invalidate(personalSettingsProvider);
                            });
                          },
                    child: const Text('Tải lại cài đặt đã lưu'),
                  ),
                ],
                if (_saved)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      '✓ Cài đặt đã lưu.',
                      style: TextStyle(color: Colors.green),
                    ),
                  ),
                const SizedBox(height: 16),
                FeatureButton(
                  _busy ? 'Đang lưu…' : 'Lưu cài đặt',
                  onPressed: _busy ? null : _save,
                ),
                const SizedBox(height: 10),
                FeatureButton(
                  'Hủy thay đổi',
                  secondary: true,
                  onPressed: _busy || !_dirty
                      ? null
                      : () => setState(() {
                          _value = _value!.copyWith(experience: _original);
                          _saved = false;
                          _error = null;
                        }),
                ),
              ],
            );
          },
        ),
  );
}
