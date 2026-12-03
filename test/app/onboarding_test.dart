import 'dart:async';

import 'package:chang_app/app/app.dart';
import 'package:chang_app/data/remote/supabase_client_provider.dart';
import 'package:chang_app/features/home/presentation/pages/home_page.dart';
import 'package:chang_app/features/onboarding/data/onboarding_store.dart';
import 'package:chang_app/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:chang_app/features/personal/presentation/study_setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late SupabaseClient client;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (r) async => http.Response(
          '{"message":"offline"}',
          503,
          request: r,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
  });
  tearDown(() async => client.dispose());
  Future<void> app(WidgetTester tester, {OnboardingStore? store}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          if (store != null) onboardingStoreProvider.overrideWithValue(store),
        ],
        child: const ChangApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'intro opens M03; skip completes setup once and reopening shows Home',
    (tester) async {
      await app(tester);
      expect(find.byType(StudySetupPage), findsOneWidget);
      expect(await OnboardingStore().isCompleted(), isFalse);
      await tester.tap(find.text('Bỏ qua thiết lập'));
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
      expect(await OnboardingStore().isCompleted(), isTrue);
      await tester.pumpWidget(const SizedBox());
      await app(tester);
      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('M03 requires a priority; M04 back keeps selections', (
    tester,
  ) async {
    await app(tester);
    await tester.ensureVisible(find.text('Tiếp tục'));
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chọn ít nhất một ưu tiên'), findsOneWidget);
    await tester.ensureVisible(find.text('Sắp xếp bài tập'));
    await tester.tap(find.text('Sắp xếp bài tập'));
    await tester.ensureVisible(find.text('Tiếp tục'));
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    expect(find.text('Bước 2/2'), findsOneWidget);
    await tester.ensureVisible(find.text('Quay lại'));
    await tester.tap(find.text('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('Bước 1/2'), findsOneWidget);
    expect(await OnboardingStore().isCompleted(), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('local save failure keeps a retry without repeating setup', (
    tester,
  ) async {
    final store = _FailOnceStore();
    await app(tester, store: store);
    await tester.tap(find.text('Bỏ qua thiết lập'));
    await tester.pumpAndSettle();
    expect(
      find.text('Chưa lưu được thiết lập. Vui lòng thử lại.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Thử lại'));
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    expect(await store.isCompleted(), isTrue);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('animation and taps cannot write completion twice', (
    tester,
  ) async {
    final store = _ControlledStore();
    await app(tester, store: store);
    expect(store.calls, 0);
    await tester.tap(find.text('Bỏ qua thiết lập'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(store.calls, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(store.calls, 1);
    store.pending.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('replaying intro returns without changing onboarding', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const OnboardingPage(autoForward: false),
                  ),
                ),
                child: const Text('Xem lại'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Xem lại'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Bắt đầu'));
    await tester.tap(find.text('Bắt đầu'));
    await tester.pumpAndSettle();
    expect(find.text('Xem lại'), findsOneWidget);
    expect(await OnboardingStore().isCompleted(), isFalse);
  });
  testWidgets('intro supports 320px and double text size', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: OnboardingPage(autoForward: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Bắt đầu'));
    expect(tester.takeException(), isNull);
  });
}

class _ControlledStore extends OnboardingStore {
  final pending = Completer<void>();
  int calls = 0;
  @override
  Future<void> complete() {
    calls++;
    return pending.future;
  }
}

class _FailOnceStore extends OnboardingStore {
  bool fail = true;
  @override
  Future<void> complete() async {
    if (fail) {
      fail = false;
      throw StateError('Disk unavailable');
    }
    return super.complete();
  }
}
