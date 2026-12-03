import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../home/data/dashboard_provider.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/personal_repository.dart';
import '../domain/personal_settings.dart';
import 'personal_runtime.dart';
import 'study_setup_page.dart';
import 'widgets/personal_surface.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});
  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  PersonalSettings? _draft, _original;
  String? _baseline, _error, _request, _payload;
  bool _busy = false, _saved = false;
  int _reset = 0;
  bool get _dirty =>
      _draft != null && jsonEncode(_draft!.toJson()) != _baseline;
  Future<void> _navigate(String path) async {
    if (_busy) return;
    if (_dirty &&
        !await showChangConfirmation(
          context,
          title: 'Rời hồ sơ đang chỉnh?',
          message: 'Các thay đổi chưa lưu sẽ bị bỏ.',
          confirmLabel: 'Rời trang',
          cancelLabel: 'Ở lại',
        )) {
      return;
    }
    if (mounted) GoRouter.maybeOf(context)?.go(path);
  }

  Future<void> _editSetup(int step) async {
    final value = await Navigator.push<StudySetup>(
      context,
      MaterialPageRoute(
        builder: (_) => StudySetupPage(
          initial: _draft!.setup,
          initialStep: step,
          editOnly: true,
        ),
      ),
    );
    if (value != null && mounted) {
      setState(() {
        _draft = _draft!.copyWith(setup: value);
        _saved = false;
      });
    }
  }

  Future<void> _avatar() async {
    if (_busy) return;
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'Ảnh',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
          mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      if (await file.length() > 8 * 1024 * 1024) {
        throw ArgumentError('Chọn ảnh tối đa 8 MB.');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        await file.readAsBytes(),
      );
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width * descriptor.height > 40000000) {
          throw ArgumentError(
            'Ảnh quá lớn. Hãy chọn ảnh có độ phân giải nhỏ hơn.',
          );
        }
        final scale = math.min(
          1.0,
          256 / math.max(descriptor.width, descriptor.height),
        );
        final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * scale).round()),
          targetHeight: math.max(1, (descriptor.height * scale).round()),
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final data = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (data == null) throw ArgumentError('Chưa đọc được ảnh này.');
            final avatar =
                'data:image/png;base64,${base64Encode(data.buffer.asUint8List())}';
            if (avatar.length > 400000) {
              throw ArgumentError('Chọn ảnh đơn giản hơn để lưu hồ sơ.');
            }
            if (mounted) {
              setState(() {
                _draft = _draft!.copyWith(avatar: avatar);
                _saved = false;
                _error = null;
              });
            }
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
        buffer.dispose();
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ArgumentError
              ? e.message.toString()
              : 'Không đọc được ảnh. Chọn ảnh PNG, JPEG hoặc WebP khác.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final payload = jsonEncode(_draft!.toJson());
    if (payload != _payload) {
      _payload = payload;
      _request = const Uuid().v4();
    }
    try {
      final saved = await ref
          .read(personalRepositoryProvider)
          .saveProfile(_request!, _draft!);
      if (!mounted) return;
      await ref.read(personalRuntimeProvider.notifier).apply(saved);
      if (!mounted) return;
      ref.invalidate(personalSettingsProvider);
      ref.invalidate(dashboardProvider);
      setState(() {
        _draft = _original = saved;
        _baseline = jsonEncode(saved.toJson());
        _saved = true;
        _reset++;
      });
    } catch (e) {
      if (mounted) setState(() => _error = personalError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PersonalSurface(
    title: 'Hồ sơ học tập',
    root: true,
    dirty: _dirty,
    busy: _busy,
    subtitle: 'Quản lý thông tin, ưu tiên và cài đặt học tập của bạn.',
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
            _draft ??= data;
            _original ??= data;
            _baseline ??= jsonEncode(data.toJson());
            return LayoutBuilder(
              builder: (context, size) {
                final form = _form();
                final side = _space();
                return size.maxWidth > 900
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: form),
                          const SizedBox(width: 24),
                          Expanded(child: side),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [form, const SizedBox(height: 20), side],
                      );
              },
            );
          },
        ),
  );
  Widget _form() => Column(
    key: ValueKey('profile-$_reset'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FeatureCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Thông tin cá nhân',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: changInk,
              ),
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, size) {
                final avatar = Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    children: [
                      PersonalAvatar(value: _draft, radius: 42),
                      TextButton(
                        onPressed: _busy ? null : _avatar,
                        child: const Text('Đổi ảnh'),
                      ),
                      if (_draft!.avatar != null)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(
                                  () => _draft = _draft!.copyWith(
                                    clearAvatar: true,
                                  ),
                                ),
                          child: const Text('Bỏ ảnh'),
                        ),
                    ],
                  ),
                );
                final name = TextFormField(
                  key: const ValueKey('profile-name'),
                  initialValue: _draft!.name,
                  enabled: !_busy,
                  maxLength: 80,
                  decoration: changInput('Tên hiển thị'),
                  onChanged: (v) =>
                      setState(() => _draft = _draft!.copyWith(name: v)),
                );
                final role = DropdownButtonFormField<String>(
                  isExpanded: true,
                  itemHeight: null,
                  initialValue: _draft!.role,
                  decoration: changInput('Vai trò'),
                  items: [
                    for (final r in studyRoles.entries)
                      DropdownMenuItem(value: r.key, child: Text(r.value)),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) =>
                            setState(() => _draft = _draft!.copyWith(role: v)),
                );
                final area = TextFormField(
                  initialValue: _draft!.area,
                  enabled: !_busy,
                  maxLength: 120,
                  decoration: changInput('Lĩnh vực học (tùy chọn)'),
                  onChanged: (v) =>
                      setState(() => _draft = _draft!.copyWith(area: v)),
                );
                if (size.maxWidth >= 700) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 100, child: avatar),
                      const SizedBox(width: 20),
                      Expanded(child: name),
                      const SizedBox(width: 14),
                      Expanded(child: role),
                      const SizedBox(width: 14),
                      Expanded(child: area),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    avatar,
                    const SizedBox(height: 16),
                    name,
                    const SizedBox(height: 14),
                    role,
                    const SizedBox(height: 14),
                    area,
                  ],
                );
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      FeatureCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Ưu tiên học tập',
                style: TextStyle(fontWeight: FontWeight.w800, color: changInk),
              ),
              trailing: IconButton(
                tooltip: 'Chỉnh sửa ưu tiên',
                onPressed: _busy ? null : () => _editSetup(0),
                icon: const Icon(Icons.edit_outlined),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _draft!.setup.priorities)
                  Chip(
                    backgroundColor: changSoft,
                    avatar: const Icon(
                      Icons.check_circle,
                      color: changBlue,
                      size: 18,
                    ),
                    label: Text(
                      studyPriorities[p]!,
                      style: const TextStyle(color: changBlue),
                    ),
                  ),
                if (_draft!.setup.priorities.isEmpty)
                  const Text('Chưa chọn ưu tiên.'),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      FeatureCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Thời gian ưu tiên',
                style: TextStyle(fontWeight: FontWeight.w800, color: changInk),
              ),
              trailing: IconButton(
                tooltip: 'Chỉnh sửa thời gian',
                onPressed: _busy ? null : () => _editSetup(1),
                icon: const Icon(Icons.edit_calendar_outlined),
              ),
            ),
            Text(
              _draft!.setup.weekdays
                  .map((d) => d == 7 ? 'CN' : 'T${d + 1}')
                  .join(', '),
            ),
            const SizedBox(height: 8),
            for (final w in _draft!.setup.windows)
              Text('${minuteLabel(w.start)} – ${minuteLabel(w.end)}'),
            const SizedBox(height: 8),
            Text(
              'Phiên ${_draft!.setup.focusMinutes} phút · Nghỉ ${_draft!.setup.breakMinutes} phút',
            ),
            const SizedBox(height: 14),
            const ProgressNotice('Sở thích này không tự thay đổi lịch đã tạo.'),
          ],
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 16),
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () async {
                  if (_dirty &&
                      !await showChangConfirmation(
                        context,
                        title: 'Tải lại hồ sơ?',
                        message: 'Các chỉnh sửa chưa lưu sẽ bị bỏ.',
                        confirmLabel: 'Tải lại',
                      )) {
                    return;
                  }
                  if (mounted) {
                    setState(() {
                      _draft = _original = null;
                      _baseline = null;
                      _reset++;
                    });
                    ref.invalidate(personalSettingsProvider);
                  }
                },
          child: const Text('Tải lại hồ sơ đã lưu'),
        ),
      ],
      if (_saved)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('✓ Đã lưu hồ sơ.', style: TextStyle(color: Colors.green)),
        ),
      const SizedBox(height: 20),
      FeatureButton(
        _busy ? 'Đang lưu…' : 'Lưu hồ sơ',
        onPressed: _busy ? null : _save,
      ),
      const SizedBox(height: 10),
      FeatureButton(
        'Hủy thay đổi',
        secondary: true,
        onPressed: _busy || !_dirty
            ? null
            : () => setState(() {
                _draft = _original;
                _error = null;
                _saved = false;
                _reset++;
              }),
      ),
    ],
  );
  Widget _space() => FeatureCard(
    color: const Color(0xFFFFF9E9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Không gian cá nhân',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 22,
            color: changInk,
          ),
        ),
        const SizedBox(height: 12),
        for (final item in [
          (Icons.flag_outlined, 'Mục tiêu và thói quen', '/progress'),
          (Icons.bar_chart, 'Thống kê học tập', '/progress?tab=statistics'),
          (Icons.auto_awesome, 'Trợ lý AI', '/assistant'),
          (Icons.settings_outlined, 'Cài đặt trải nghiệm', '/settings'),
          (
            Icons.verified_user_outlined,
            'Dữ liệu và quyền AI',
            '/assistant/activity',
          ),
          (Icons.today_outlined, 'Rà soát cuối ngày', '/day-review'),
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(item.$1, color: changBlue),
            title: Text(item.$2),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : () => _navigate(item.$3),
          ),
      ],
    ),
  );
}
