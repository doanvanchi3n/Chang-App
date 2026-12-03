import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/personal_settings.dart';
import '../data/personal_repository.dart';

final personalRuntimeProvider =
    NotifierProvider<PersonalRuntime, PersonalSettings>(PersonalRuntime.new);

class PersonalRuntime extends Notifier<PersonalSettings> {
  bool _alive = true;
  @override
  PersonalSettings build() {
    ref.onDispose(() => _alive = false);
    return const PersonalSettings();
  }

  Future<void> hydrate() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('personal_experience_v1');
    if (raw == null || !_alive) return;
    try {
      final json = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      state = state.copyWith(
        setup: StudySetup.fromJson(
          Map<String, dynamic>.from(json['setup'] as Map? ?? {}),
        ),
        experience: ExperienceSettings.fromJson(
          Map<String, dynamic>.from(json['experience'] as Map? ?? {}),
        ),
      );
    } catch (_) {
      /* A damaged optional cache must not block the app. */
    }
  }

  Future<void> apply(PersonalSettings value) async {
    if (!_alive) return;
    state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'personal_experience_v1',
        jsonEncode({
          'setup': value.setup.toJson(),
          'experience': value.experience.toJson(),
        }),
      );
    } catch (_) {
      /* The server save remains authoritative if this device cannot cache. */
    }
  }
}

class Companion extends ConsumerWidget {
  const Companion({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(
        personalRuntimeProvider.select((s) => s.experience.showCompanion),
      )
      ? child
      : const SizedBox.shrink();
}

class ExperienceRoot extends ConsumerStatefulWidget {
  const ExperienceRoot({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<ExperienceRoot> createState() => _ExperienceRootState();
}

class _ExperienceRootState extends ConsumerState<ExperienceRoot> {
  AudioPlayer? _audio;
  final _presses = <int, (Offset, DateTime)>{};
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      if (!mounted) return;
      await ref.read(personalRuntimeProvider.notifier).hydrate();
      if (!mounted) return;
      try {
        final value = await ref.read(personalSettingsProvider.future);
        if (mounted) {
          await ref.read(personalRuntimeProvider.notifier).apply(value);
        }
      } catch (_) {
        /* Optional sync retries when a settings page opens. */
      }
    });
  }

  @override
  void dispose() {
    unawaited(_audio?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(personalRuntimeProvider).experience;
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || settings.reducedMotion,
      ),
      child: Listener(
        onPointerDown: settings.interactionSounds
            ? (e) => _presses[e.pointer] = (e.position, DateTime.now())
            : null,
        onPointerCancel: (e) => _presses.remove(e.pointer),
        onPointerUp: settings.interactionSounds
            ? (e) {
                final start = _presses.remove(e.pointer);
                if (start == null ||
                    (start.$1 - e.position).distance > 12 ||
                    DateTime.now().difference(start.$2).inMilliseconds > 600) {
                  return;
                }
                _audio ??= AudioPlayer();
                unawaited(
                  _audio!
                      .play(AssetSource('audio/tap.wav'), volume: .15)
                      .catchError((Object _) {}),
                );
              }
            : null,
        child: widget.child,
      ),
    );
  }
}

class PersonalAvatar extends ConsumerWidget {
  const PersonalAvatar({
    super.key,
    this.radius = 22,
    this.onTap,
    this.fallback = 'C',
    this.value,
  });
  final double radius;
  final VoidCallback? onTap;
  final String fallback;
  final PersonalSettings? value;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PersonalSettings settings =
        value ?? ref.watch(personalRuntimeProvider);
    final avatar = settings.avatar;
    final initial = settings.name.trim().isEmpty || settings.name == 'Bạn'
        ? fallback
        : settings.name.trim().characters.first.toUpperCase();
    Widget body = Text(
      initial,
      style: TextStyle(fontSize: radius, fontWeight: FontWeight.w800),
    );
    if (avatar != null) {
      Widget failed(BuildContext c, Object e, StackTrace? s) => Text(initial);
      try {
        body = avatar.startsWith('data:')
            ? Image.memory(
                base64Decode(avatar.split(',').last),
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: failed,
              )
            : Image.network(
                avatar,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: failed,
              );
      } on FormatException {
        body = const Icon(Icons.person_outline);
      }
    }
    return Semantics(
      label: 'Mở hồ sơ cá nhân',
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: CircleAvatar(
          radius: radius,
          backgroundColor: const Color(0xFF0874FF),
          foregroundColor: Colors.white,
          child: ClipOval(child: body),
        ),
      ),
    );
  }
}
