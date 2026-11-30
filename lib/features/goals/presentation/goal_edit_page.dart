import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../progress/data/learning_repository.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import 'goal_form_page.dart';

class GoalEditPage extends ConsumerWidget {
  const GoalEditPage({super.key, required this.goalId});
  final String goalId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(goalDetailProvider(goalId))
      .when(
        data: (detail) => detail == null
            ? ProgressSurface(
                title: 'Không tìm thấy mục tiêu',
                onBack: () => context.go('/progress'),
                child: const Text('Mục tiêu này không còn tồn tại.'),
              )
            : GoalFormPage(goal: detail.goal),
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (_, _) => ProgressSurface(
          title: 'Điều chỉnh mục tiêu',
          onBack: () => context.go('/progress'),
          child: Column(
            children: [
              const Text('Chưa tải được mục tiêu.'),
              TextButton(
                onPressed: () => ref.invalidate(goalDetailProvider(goalId)),
                child: const Text('Tải lại'),
              ),
            ],
          ),
        ),
      );
}
