import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../theme/app_theme.dart';
import '../features/focus/presentation/focus_host.dart';
import 'router/app_router.dart';
import '../features/personal/presentation/personal_runtime.dart';

class ChangApp extends ConsumerWidget {
  const ChangApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduced = ref.watch(
      personalRuntimeProvider.select((s) => s.experience.reducedMotion),
    );
    return MaterialApp.router(
      title: AppConstants.name,
      debugShowCheckedModeBanner: false,
      theme: reduced
          ? AppTheme.light.copyWith(
              pageTransitionsTheme: PageTransitionsTheme(
                builders: {
                  for (final platform in TargetPlatform.values)
                    platform: const _StillTransitions(),
                },
              ),
            )
          : AppTheme.light,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(appRouterProvider),
      builder: (context, child) =>
          ExperienceRoot(child: FocusHost(child: child!)),
    );
  }
}

class _StillTransitions extends PageTransitionsBuilder {
  const _StillTransitions();
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
