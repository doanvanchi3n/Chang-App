import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/navigation.dart';
import '../../milestones/data/milestone_repository.dart';
import '../../milestones/presentation/goal_milestone_page.dart';
import '../../home/data/dashboard_provider.dart';
import '../../notifications/data/notification_repository.dart';
import '../data/learning_repository.dart';

/// Keep an uncertain write frozen so retrying a delta never adds it twice.
mixin LearningWriteState<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool saving = false, dirty = false, leaving = false;
  String? writeError;
  Map<String, dynamic>? pending;
  bool get locked => saving || pending != null;
  void changed([VoidCallback? action]) => setState(() {
    action?.call();
    dirty = true;
    writeError = null;
  });
  void refreshLearning() {
    ref.invalidate(goalListProvider);
    ref.invalidate(goalDetailProvider);
    ref.invalidate(habitListProvider);
    ref.invalidate(notificationListProvider);
    ref.invalidate(dashboardProvider);
  }

  Future<bool> changeLearning(
    String action,
    String id,
    Map<String, dynamic> fields, {
    DateTime? expected,
  }) {
    pending ??= {
      'p_request': const Uuid().v4(),
      'p_action': action,
      'p_id': id,
      'p_fields': fields,
      'p_expected': expected?.toUtc().toIso8601String(),
    };
    return retryLearning();
  }

  Future<bool> retryLearning() async {
    if (saving || pending == null) return false;
    setState(() {
      saving = true;
      writeError = null;
    });
    try {
      final action = pending!['p_action'];
      final id = pending!['p_id'] as String;
      await ref.read(learningRepositoryProvider).change(pending!);
      if (!mounted) return false;
      setState(() {
        pending = null;
        dirty = false;
      });
      refreshLearning();
      if (rootNavigatorKey.currentState != null &&
          ['goal_save', 'goal_log', 'goal_log_edit'].contains(action)) {
        final repository = ref.read(milestoneRepositoryProvider);
        ref.invalidate(goalMilestoneProvider(id));
        unawaited(celebrateReachedGoals(repository, goalId: id));
      }
      return true;
    } catch (error) {
      if (!mounted) return false;
      setState(() {
        final code = error is PostgrestException ? error.code : null;
        final definite = [
          '22023',
          '22003',
          '22007',
          '22P02',
          '23505',
          '23514',
          '42501',
          '40001',
          'PGRST202',
          '42883',
          '42703',
          '42P01',
        ].contains(code);
        if (definite) pending = null;
        writeError = ['PGRST202', '42883', '42703', '42P01'].contains(code)
            ? 'Cần chạy file SQL FEAT-21–26 trên Supabase trước khi dùng phần này.'
            : code == '40001'
            ? 'Dữ liệu đã thay đổi ở nơi khác. Quay lại chi tiết rồi mở form để chỉnh sửa lại.'
            : definite
            ? 'Chưa lưu. Kiểm tra thông tin, ngày và quyền truy cập rồi thử lại.'
            : 'Chưa xác nhận được kết quả. Thử lưu lại sẽ dùng cùng yêu cầu để tránh ghi nhận hai lần.';
      });
      if (error is PostgrestException && error.code == '40001') {
        refreshLearning();
      }
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> leaveLearning(
    String fallback, {
    bool saved = false,
    Object? result,
    String? path,
  }) async {
    if (saving || leaving) return;
    if (!saved && (dirty || pending != null)) {
      final yes = await showChangConfirmation(
        context,
        title: pending != null
            ? 'Rời khi chưa nhận được kết quả?'
            : 'Bỏ thay đổi chưa lưu?',
        message: pending != null
            ? 'Bạn có thể ở lại và thử lưu lại để kiểm tra kết quả, hoặc rời form và kiểm tra danh sách trước khi nhập lại.'
            : 'Thông tin chưa lưu sẽ bị bỏ.',
        confirmLabel: 'Rời form',
        cancelLabel: 'Ở lại',
      );
      if (!mounted || !yes) return;
    }
    if (!mounted) return;
    if (pending != null) refreshLearning();
    setState(() => leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (path != null) {
        GoRouter.maybeOf(context)?.go(path);
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context, result);
      } else {
        GoRouter.maybeOf(context)?.go(fallback);
      }
    });
  }
}
