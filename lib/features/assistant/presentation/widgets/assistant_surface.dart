import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/widgets/app_layout.dart';
import '../../../../app/widgets/adaptive_navigation_frame.dart';
import '../../../../app/widgets/desktop_top_bar.dart';
import '../../../../app/widgets/feature_surface.dart';
import '../../../tasks/presentation/create_task_page.dart';
import '../../domain/assistant.dart';

String assistantErrorMessage(Object error) {
  if (error is AssistantException) return error.message;
  if (error is PostgrestException) {
    if (error.code == '40001') {
      return 'Công việc hoặc lịch đã thay đổi. Kiểm tra lại yêu cầu trước khi thử tiếp.';
    }
    if (error.code == '22023') {
      return 'Thông tin chưa phù hợp. Kiểm tra ngày, giờ, thời lượng và công việc đã chọn.';
    }
    if (error.code == '42501') {
      return 'Bạn không còn quyền truy cập nội dung này.';
    }
  }
  return 'Chưa thể kết nối. Thông tin của bạn vẫn được giữ; hãy thử lại.';
}

/// The chat keeps its composer visible while the transcript scrolls separately.
class AssistantSurface extends StatelessWidget {
  const AssistantSurface({
    super.key,
    required this.child,
    this.title = 'Trợ lý AI',
    this.onBack,
    this.actions = const [],
    this.onNavigate,
  });

  final Widget child;
  final String title;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final ValueChanged<String>? onNavigate;

  @override
  Widget build(BuildContext context) {
    void go(String path) {
      if (onNavigate != null) {
        onNavigate!(path);
      } else {
        GoRouter.maybeOf(context)?.go(path);
      }
    }

    final desktop = AppLayout.isDesktop(context);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: desktop
          ? null
          : AppBar(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              foregroundColor: changInk,
              leading: IconButton(
                tooltip: 'Quay lại',
                onPressed: onBack ?? () => go('/'),
                icon: const Icon(Icons.arrow_back),
              ),
              title: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              actions: actions,
            ),
      body: AdaptiveNavigationFrame(
        workSelected: false,
        assistantSelected: true,
        onHome: () => go('/'),
        onWork: () => go('/tasks'),
        onCalendar: () => go('/calendar'),
        onProgress: () => go('/progress'),
        onAssistant: () => go('/assistant'),
        child: Column(
          children: [
            if (desktop)
              DesktopTopBar(
                activeTab: DesktopNavTab.assistant,
                onTapHome: () => go('/'),
                onTapTasks: () => go('/tasks'),
                onTapCalendar: () => go('/calendar'),
                onTapProgress: () => go('/progress'),
                onTapAssistant: () => go('/assistant'),
                onTapAddTask: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CreateTaskPage(),
                  ),
                ),
              ),
            Expanded(
              child: SafeArea(
                top: !desktop,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: child,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AssistantError extends StatelessWidget {
  const AssistantError(this.message, {super.key, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF5DE),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: const TextStyle(color: changInk)),
          if (onRetry != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Thử lại'),
              ),
            ),
        ],
      ),
    ),
  );
}

Future<void> showAssistantDataInfo(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.verified_user_outlined,
                size: 36,
                color: changBlue,
              ),
              const SizedBox(height: 12),
              const Text(
                'Dữ liệu và quyền truy cập',
                style: TextStyle(
                  fontSize: 22,
                  color: changInk,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Tin nhắn trong cuộc trò chuyện hiện tại được gửi đến dịch vụ AI đã cấu hình để tạo phản hồi. '
                'Khi lập kế hoạch, bạn chọn riêng công việc và quyền dùng lịch trong ngày. '
                'Ghi chú nhìn lại tuần và các cuộc trò chuyện khác không được gửi kèm.\n\n'
                'Trợ lý chỉ tạo gợi ý và bản nháp. Công việc, lịch đã có và phiên tập trung không tự thay đổi. '
                'Bạn có thể xóa cuộc trò chuyện trong lịch sử.',
                style: TextStyle(color: changMuted, height: 1.55),
              ),
              const SizedBox(height: 20),
              FeatureButton('Đã hiểu', onPressed: () => Navigator.pop(context)),
            ],
          ),
        ),
      ),
    );
