import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/widgets/adaptive_navigation_frame.dart';
import '../../../../app/widgets/app_layout.dart';
import '../../../../app/widgets/confirmation_dialog.dart';
import '../../../../app/widgets/desktop_top_bar.dart';
import '../../../../app/widgets/feature_surface.dart';
import '../../../../app/widgets/main_navigation.dart';
import '../../../notifications/presentation/notification_bell.dart';

class PersonalSurface extends StatefulWidget {
  const PersonalSurface({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.root = false,
    this.dirty = false,
    this.busy = false,
  });
  final String title;
  final String? subtitle;
  final Widget child;
  final bool root, dirty, busy;
  @override
  State<PersonalSurface> createState() => _PersonalSurfaceState();
}

class _PersonalSurfaceState extends State<PersonalSurface> {
  bool _leaving = false;
  Future<void> _leave([String? path]) async {
    if (widget.busy || _leaving) return;
    if (widget.dirty &&
        !await showChangConfirmation(
          context,
          title: 'Rời trang đang chỉnh?',
          message: 'Các thay đổi chưa lưu sẽ bị bỏ.',
          confirmLabel: 'Rời trang',
          cancelLabel: 'Ở lại',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (path != null) {
        GoRouter.maybeOf(context)?.go(path);
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context);
      } else {
        GoRouter.maybeOf(context)?.go(widget.root ? '/' : '/profile');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final desktop = AppLayout.isDesktop(context);
    return PopScope(
      canPop: _leaving || (!widget.dirty && !widget.busy),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: desktop
            ? null
            : AppBar(
                title: Text(widget.title),
                leading: widget.root
                    ? null
                    : IconButton(
                        tooltip: 'Quay lại',
                        onPressed: () => _leave(),
                        icon: const Icon(Icons.arrow_back),
                      ),
                actions: [
                  NotificationBell(onPressed: () => _leave('/notifications')),
                ],
              ),
        bottomNavigationBar: widget.root && AppLayout.isMobile(context)
            ? MainNavigation(
                inboxActive: false,
                personalActive: true,
                onHome: () => _leave('/'),
                onInbox: () => _leave('/tasks'),
                onCalendar: () => _leave('/calendar'),
                onPersonal: () => _leave('/profile'),
                onAssistant: () => _leave('/assistant'),
              )
            : null,
        body: AdaptiveNavigationFrame(
          workSelected: false,
          personalSelected: true,
          onHome: () => _leave('/'),
          onWork: () => _leave('/tasks'),
          onCalendar: () => _leave('/calendar'),
          onProgress: () => _leave('/progress'),
          onAssistant: () => _leave('/assistant'),
          onPersonal: () => _leave('/profile'),
          child: Column(
            children: [
              if (desktop)
                DesktopTopBar(
                  activeTab: DesktopNavTab.personal,
                  onTapHome: () => _leave('/'),
                  onTapTasks: () => _leave('/tasks'),
                  onTapCalendar: () => _leave('/calendar'),
                  onTapProgress: () => _leave('/progress'),
                  onTapAssistant: () => _leave('/assistant'),
                  onTapProfile: () => _leave('/profile'),
                  onTapSettings: () => _leave('/settings'),
                  notificationAction: NotificationBell(
                    onPressed: () => _leave('/notifications'),
                  ),
                ),
              Expanded(
                child: SafeArea(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: AppLayout.pagePadding(context),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppLayout.maxDesktopWidth,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (desktop && !widget.root)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () => _leave(),
                                  icon: const Icon(Icons.arrow_back),
                                  label: const Text('Về cá nhân'),
                                ),
                              ),
                            Text(
                              widget.title,
                              style: const TextStyle(
                                color: changInk,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (widget.subtitle != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  widget.subtitle!,
                                  style: const TextStyle(
                                    color: changMuted,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 24),
                            widget.child,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
