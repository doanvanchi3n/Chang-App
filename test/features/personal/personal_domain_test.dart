import 'package:chang_app/features/personal/domain/personal_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Study windows must be ordered, nonoverlapping and usable with selected days', () {
    expect(const StudySetup().validationError, isNull);
    expect(const StudySetup(weekdays: []).validationError, isNotNull);
    expect(
      const StudySetup(
        windows: [StudyWindow(1200, 1260), StudyWindow(1230, 1290)],
      ).validationError,
      isNotNull,
    );
    expect(
      const StudySetup(windows: [StudyWindow(1200, 1200)]).validationError,
      isNotNull,
    );
    expect(
      const StudySetup(
        windows: [StudyWindow(1200, 1260), StudyWindow(1260, 1320)],
      ).validationError,
      isNull,
    );
  });
  test(
    'Quiet hours cross midnight and use Vietnam time, with an exclusive end',
    () {
      const settings = ExperienceSettings(
        quietEnabled: true,
        quietStart: 1320,
        quietEnd: 420,
      );
      expect(settings.isQuietAt(DateTime.utc(2030, 1, 1, 15)), isTrue);
      expect(settings.isQuietAt(DateTime.utc(2030, 1, 1, 23)), isTrue);
      expect(settings.isQuietAt(DateTime.utc(2030, 1, 2, 0)), isFalse);
      expect(
        const ExperienceSettings(quietEnabled: false)
            .isQuietAt(DateTime.utc(2030, 1, 1, 16)),
        isFalse,
      );
    },
  );
  test('Settings round trip without turning preferences into tasks or calendar events', () {
    final account = PersonalSettings(
      name: 'Chiến',
      setup: const StudySetup(priorities: ['organize', 'routine']),
    );
    final restored = PersonalSettings.fromJson(account.toJson());
    expect(restored.setup.toJson(), account.setup.toJson());
    expect(restored.name, 'Chiến');
    expect(restored.toJson().containsKey('tasks'), isFalse);
    expect(restored.toJson().containsKey('schedule_events'), isFalse);
  });
}
