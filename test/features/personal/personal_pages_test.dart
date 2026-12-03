import 'dart:convert';

import 'package:chang_app/features/personal/data/personal_repository.dart';
import 'package:chang_app/features/personal/domain/personal_settings.dart';
import 'package:chang_app/features/personal/presentation/profile_page.dart';
import 'package:chang_app/features/personal/presentation/experience_settings_page.dart';
import 'package:chang_app/features/personal/presentation/day_review_page.dart';
import 'package:chang_app/features/personal/presentation/study_setup_page.dart';
import 'package:chang_app/features/personal/presentation/personal_runtime.dart';
import 'package:chang_app/features/notifications/data/notification_repository.dart';
import 'package:chang_app/features/tasks/data/inbox_repository.dart';
import 'package:chang_app/core/utils/study_date.dart';
import 'package:chang_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class Repository extends PersonalRepository {
  Repository(SupabaseClient client) : super(client, InboxRepository(client));
  PersonalSettings settings = const PersonalSettings(
    name: 'Chiến',
    setup: StudySetup(priorities: ['organize', 'routine']),
  );
  bool fail = false;
  int profileWrites = 0, experienceWrites = 0, reviews = 0;
  final requestIds = <String>[];
  Map<String, String>? choices;
  @override
  Future<PersonalSettings> load() async => settings;
  @override
  Future<PersonalSettings> saveProfile(
    String requestId,
    PersonalSettings value, {
    bool finishSetup = false,
  }) async {
    profileWrites++;
    if (value.name.trim().isEmpty) throw ArgumentError('Nhập tên hiển thị.');
    settings = PersonalSettings.fromJson({
      ...value.toJson(),
      'study_revision': value.studyRevision + 1,
    });
    return settings;
  }

  @override
  Future<PersonalSettings> saveExperience(
    String requestId,
    PersonalSettings value,
  ) async {
    experienceWrites++;
    requestIds.add(requestId);
    if (fail) throw StateError('offline');
    settings = PersonalSettings.fromJson({
      ...value.toJson(),
      'experience_revision': value.experienceRevision + 1,
    });
    return settings;
  }

  @override
  Future<void> saveReview(
    String requestId,
    DateTime day,
    List<DayReviewTask> tasks,
    Map<String, String> selected,
  ) async {
    reviews++;
    choices = Map.of(selected);
  }
}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/InterVariable.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  late SupabaseClient client;
  late Repository repository;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    repository = Repository(client);
  });
  tearDown(() async => client.dispose());
  final tasks = [
    DayReviewTask.fromJson({
      'id': 'one',
      'title': 'Đọc chương cơ sở dữ liệu',
      'estimated_minutes': 30,
      'updated_at': '2026-12-03T00:00:00Z',
      'projects': {'name': 'Cơ sở dữ liệu'},
    }),
    DayReviewTask.fromJson({
      'id': 'two',
      'title': 'Chuẩn bị câu hỏi cho buổi review',
      'estimated_minutes': 20,
      'updated_at': '2026-12-03T00:00:00Z',
    }),
  ];
  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double width = 390,
    double scale = 1,
    ProviderContainer? container,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final scope =
        container ??
        ProviderContainer(
          overrides: [
            personalRepositoryProvider.overrideWithValue(repository),
            personalSettingsProvider.overrideWith(
              (ref) async => repository.settings,
            ),
            notificationListProvider.overrideWith((ref) async => []),
            dayReviewTasksProvider.overrideWith((ref, day) async => tasks),
          ],
        );
    if (container == null) addTearDown(scope.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.light,
          locale: const Locale('vi'),
          supportedLocales: const [Locale('vi')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: Size(width, 900),
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(target), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 768.0, 1440.0]) {
    testWidgets('personal pages adapt at $width and preserve controls', (
      tester,
    ) async {
      for (final page in [
        const ProfilePage(),
        const ExperienceSettingsPage(),
        const DayReviewPage(),
        const StudySetupPage(),
        const StudySetupPage(initialStep: 1),
      ]) {
        await pump(tester, page, width: width, scale: width == 320 ? 1.8 : 1);
        expect(
          tester.takeException(),
          isNull,
          reason: '${page.runtimeType} at $width',
        );
        final scroll = find.byType(SingleChildScrollView).last;
        await tester.drag(scroll, const Offset(0, -1800));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
  testWidgets(
    'experience changes apply only after save; retry uses same request',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          personalRepositoryProvider.overrideWithValue(repository),
          personalSettingsProvider.overrideWith(
            (ref) async => repository.settings,
          ),
          notificationListProvider.overrideWith((ref) async => []),
        ],
      );
      addTearDown(container.dispose);
      await pump(tester, const ExperienceSettingsPage(), container: container);
      await tap(tester, find.text('Hiển thị bạn đồng hành'));
      expect(
        container.read(personalRuntimeProvider).experience.showCompanion,
        isTrue,
      );
      repository.fail = true;
      await tap(tester, find.text('Lưu cài đặt'));
      expect(find.textContaining('Chưa lưu hoặc tải được'), findsOneWidget);
      repository.fail = false;
      await tap(tester, find.text('Lưu cài đặt'));
      expect(repository.requestIds.length, 2);
      expect(repository.requestIds.toSet().length, 1);
      expect(
        container.read(personalRuntimeProvider).experience.showCompanion,
        isFalse,
      );
      await tap(tester, find.text('Hiển thị bạn đồng hành'));
      await tap(tester, find.text('Hủy thay đổi'));
      expect(
        container.read(personalRuntimeProvider).experience.showCompanion,
        isFalse,
      );
      expect(repository.experienceWrites, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'profile edits validate empty name and cancel restores saved fields',
    (tester) async {
      await pump(tester, const ProfilePage());
      await tester.enterText(find.byKey(const ValueKey('profile-name')), '');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Lưu hồ sơ'));
      expect(find.text('Nhập tên hiển thị.'), findsOneWidget);
      await tap(tester, find.text('Hủy thay đổi'));
      expect(
        (tester.widget<TextFormField>(
          find.byKey(const ValueKey('profile-name')),
        )).initialValue,
        'Chiến',
      );
      await tester.enterText(find.byKey(const ValueKey('profile-name')), 'An');
      await tap(tester, find.text('Lưu hồ sơ'));
      expect(repository.settings.name, 'An');
      expect(find.text('✓ Đã lưu hồ sơ.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('day review keeps choices as preview until batch save', (
    tester,
  ) async {
    await pump(tester, const DayReviewPage());
    final dropdown = find.byType(DropdownButtonFormField<String>).first;
    await tap(tester, dropdown);
    await tap(tester, find.text('Trả về hộp việc').last);
    expect(repository.reviews, 0);
    expect(find.text('1 việc · 30 phút'), findsOneWidget);
    await tap(tester, find.text('Lưu điều chỉnh'));
    expect(repository.reviews, 1);
    expect(repository.choices, {'one': 'inbox'});
    expect(find.textContaining('Đã lưu điều chỉnh.'), findsOneWidget);
    expect(studyDateKey(studyToday()), isNotEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  if (const bool.fromEnvironment('CAPTURE_PERSONAL_UI')) {
    testWidgets('capture personal previews', (tester) async {
      for (final width in [390.0, 1440.0]) {
        for (final page in [
          const ProfilePage(),
          const ExperienceSettingsPage(),
          const DayReviewPage(),
          const StudySetupPage(initialStep: 1),
        ]) {
          await pump(tester, page, width: width);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              Uri.file('/tmp/chang-${page.runtimeType}-$width.png'),
            ),
          );
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  }
  test('cached preferences exclude profile identity', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container
        .read(personalRuntimeProvider.notifier)
        .apply(repository.settings);
    final raw = (await SharedPreferences.getInstance()).getString(
      'personal_experience_v1',
    )!;
    expect(jsonDecode(raw), isNot(contains('name')));
    expect(raw, isNot(contains('Chiến')));
  });
}
