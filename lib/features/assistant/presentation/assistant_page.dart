import '../../personal/presentation/personal_runtime.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../app/widgets/app_layout.dart';
import '../../../app/widgets/confirmation_dialog.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../data/assistant_repository.dart';
import '../domain/assistant.dart';
import 'plan_request_page.dart';
import 'assistant_activity_page.dart';
import 'widgets/assistant_surface.dart';

class AssistantPage extends ConsumerStatefulWidget {
  const AssistantPage({super.key, this.conversationId});
  final String? conversationId;

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  String? _conversationId, _error, _pendingId, _pendingText;
  String? _creatingId;
  String? _lastShownMessageId;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _conversationId = widget.conversationId;
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<String> _ensureConversation() async {
    if (_conversationId != null) return _conversationId!;
    final id = _creatingId ??= const Uuid().v4();
    final title = _input.text.trim();
    final conversation = await ref
        .read(assistantRepositoryProvider)
        .createConversation(
          id: id,
          title: title.isEmpty
              ? 'Cuộc trò chuyện mới'
              : String.fromCharCodes(title.runes.take(70)),
        );
    if (!mounted) return conversation.id;
    if (mounted) setState(() => _conversationId = conversation.id);
    ref.invalidate(assistantConversationsProvider);
    return conversation.id;
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (_sending || text.isEmpty) return;
    if (_pendingText != text) _pendingId = const Uuid().v4();
    _pendingText = text;
    _pendingId ??= const Uuid().v4();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final id = await _ensureConversation();
      if (!mounted) return;
      await ref
          .read(assistantRepositoryProvider)
          .send(conversationId: id, messageId: _pendingId!, text: text);
      ref.invalidate(assistantThreadProvider(id));
      ref.invalidate(assistantConversationsProvider);
      if (mounted) {
        _input.clear();
        setState(() {
          _pendingId = null;
          _pendingText = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = assistantErrorMessage(error));
      if (mounted && _conversationId != null) {
        ref.invalidate(assistantThreadProvider(_conversationId!));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _select(String? id) {
    if (_sending) return;
    setState(() {
      _conversationId = id;
      _pendingId = null;
      _pendingText = null;
      _error = null;
      _creatingId = null;
      _lastShownMessageId = null;
      _input.clear();
    });
  }

  Future<void> _delete(AssistantConversation conversation) async {
    final remove = await showChangConfirmation(
      context,
      title: 'Xóa cuộc trò chuyện?',
      message:
          'Tin nhắn của “${conversation.title}” sẽ được xóa. Bản nháp, lịch đã áp dụng và lịch sử hoàn tác được giữ trong Dữ liệu và hoạt động AI.',
      confirmLabel: 'Xóa cuộc trò chuyện',
      destructive: true,
    );
    if (!remove || !mounted) return;
    try {
      await ref
          .read(assistantRepositoryProvider)
          .deleteConversation(conversation.id);
      ref.invalidate(assistantConversationsProvider);
      ref.invalidate(assistantThreadProvider(conversation.id));
      if (mounted && _conversationId == conversation.id) _select(null);
    } catch (error) {
      if (mounted) setState(() => _error = assistantErrorMessage(error));
    }
  }

  Future<void> _plan([AssistantPlanningRequest? request]) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final id = await _ensureConversation();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              PlanRequestPage(conversationId: id, initialRequest: request),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = assistantErrorMessage(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _history() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: _ConversationHistory(
        selectedId: _conversationId,
        enabled: !_sending,
        onSelect: (id) {
          Navigator.pop(sheetContext);
          _select(id);
        },
        onDelete: (conversation) {
          Navigator.pop(sheetContext);
          _delete(conversation);
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final thread = _conversationId == null
        ? null
        : ref.watch(assistantThreadProvider(_conversationId!));
    final desktop = AppLayout.isDesktop(context);
    return AssistantSurface(
      onBack: () => GoRouter.maybeOf(context)?.go('/progress'),
      actions: [
        IconButton(
          tooltip: 'Dữ liệu và hoạt động AI',
          onPressed: _sending
              ? null
              : () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const AssistantActivityPage(),
                  ),
                ),
          icon: const Icon(Icons.verified_user_outlined),
        ),
        IconButton(
          tooltip: 'Lịch sử trò chuyện',
          onPressed: _sending ? null : _history,
          icon: const Icon(Icons.history),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, bounds) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (desktop) ...[
              SizedBox(
                width: 280,
                child: _ConversationHistory(
                  selectedId: _conversationId,
                  enabled: !_sending,
                  onSelect: _select,
                  onDelete: _delete,
                ),
              ),
              const VerticalDivider(width: 1, color: changBorder),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (thread?.asData?.value != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              thread!.asData!.value.conversation.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: changInk,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Lập kế hoạch từ công việc',
                            onPressed: _sending ? null : () => _plan(),
                            icon: const Icon(Icons.playlist_add),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: thread == null
                        ? _starter()
                        : thread.when(
                            loading: () => const Center(
                              child: CircularProgressIndicator(),
                            ),
                            error: (error, _) => SingleChildScrollView(
                              padding: const EdgeInsets.all(20),
                              child: AssistantError(
                                assistantErrorMessage(error),
                                onRetry: () => ref.invalidate(
                                  assistantThreadProvider(_conversationId!),
                                ),
                              ),
                            ),
                            data: (value) => value.messages.isEmpty
                                ? _starter()
                                : _messages(value),
                          ),
                  ),
                  _composer(bounds.maxHeight * .55),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _starter() => SingleChildScrollView(
    controller: _scroll,
    padding: const EdgeInsets.all(20),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: Column(
          children: [
            Companion(
              child: SvgPicture.asset(
                'assets/mascot/reading.svg',
                width: 132,
                height: 132,
                semanticsLabel: 'Linh vật Chặng cùng bạn học',
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Trợ lý AI của Chặng',
              style: TextStyle(color: changMuted, fontSize: 16),
            ),
            const SizedBox(height: 8),
            const Text(
              'Bạn muốn bắt đầu từ đâu?',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: changInk,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Gợi ý để bạn xem và quyết định.',
              textAlign: TextAlign.center,
              style: TextStyle(color: changMuted),
            ),
            const SizedBox(height: 24),
            LayoutBuilder(
              builder: (context, constraints) {
                final horizontal =
                    constraints.maxWidth >= 760 &&
                    MediaQuery.textScalerOf(context).scale(1) < 1.5;
                final cards = [
                  _StarterCard(
                    title: 'Chia nhỏ bài tập',
                    description: 'Tìm bước tiếp theo cho một công việc.',
                    icon: Icons.list_alt,
                    color: const Color(0xFFFFF8E3),
                    onTap: () => _prompt(
                      'Giúp mình chia nhỏ một bài tập thành các bước dễ bắt đầu.',
                    ),
                  ),
                  _StarterCard(
                    title: 'Lập kế hoạch học',
                    description: 'Sắp xếp việc học theo quỹ thời gian.',
                    icon: Icons.event_available_outlined,
                    color: changSoft,
                    onTap: _sending
                        ? null
                        : () => _prompt(
                            'Giúp mình lập kế hoạch học. Hỏi mình những thông tin còn thiếu nhé.',
                          ),
                  ),
                  _StarterCard(
                    title: 'Điều chỉnh kế hoạch',
                    description: 'Xem lại khi lịch hoặc ưu tiên thay đổi.',
                    icon: Icons.sync,
                    color: const Color(0xFFEDFBF1),
                    onTap: () => _prompt(
                      'Lịch hoặc ưu tiên của mình đã thay đổi. Giúp mình xem lại kế hoạch học.',
                    ),
                  ),
                ];
                return horizontal
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < cards.length; i++) ...[
                            if (i > 0) const SizedBox(width: 12),
                            Expanded(child: cards[i]),
                          ],
                        ],
                      )
                    : Column(
                        children: [
                          for (final card in cards)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: card,
                            ),
                        ],
                      );
              },
            ),
            TextButton.icon(
              onPressed: _sending ? null : () => _plan(),
              icon: const Icon(Icons.edit_calendar_outlined),
              label: const Text('Tự lập kế hoạch'),
            ),
          ],
        ),
      ),
    ),
  );

  void _prompt(String text) {
    if (!_sending) {
      _input.text = text;
      setState(() {});
    }
  }

  Widget _messages(AssistantThread thread) {
    if (_lastShownMessageId != thread.messages.last.id) {
      _lastShownMessageId = thread.messages.last.id;
      final id = _conversationId;
      // Schedule from the data build, after the loading view has been replaced.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        for (var pass = 0; pass < 2; pass++) {
          if (!mounted || _conversationId != id || !_scroll.hasClients) return;
          await _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      itemCount: thread.messages.length,
      itemBuilder: (context, index) => _MessageBubble(
        message: thread.messages[index],
        onPlan: _sending ? null : _plan,
      ),
    );
  }

  Widget _composer(double maxHeight) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: maxHeight),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            AssistantError(_error!, onRetry: _sending ? null : _send),
            const SizedBox(height: 8),
          ],
          TextField(
            key: const ValueKey('assistant-message-input'),
            controller: _input,
            minLines: 1,
            maxLines: 3,
            maxLength: 6000,
            enabled: !_sending,
            textInputAction: TextInputAction.newline,
            onChanged: (_) => setState(() {}),
            decoration: changInput('Mô tả điều bạn cần hỗ trợ...')
                .copyWith(counterText: ''),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('assistant-send'),
            onPressed: _sending || _input.text.trim().isEmpty ? null : _send,
            icon: _sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_outlined),
            label: Text(_sending ? 'Đang xử lý...' : 'Gửi'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => const AssistantActivityPage(),
                ),
              ),
              icon: const Icon(Icons.verified_user_outlined, size: 20),
              label: const Text('Dữ liệu và quyền truy cập'),
            ),
          ),
          const Text(
            'Trợ lý chưa thay đổi công việc hoặc lịch của bạn.',
            style: TextStyle(fontSize: 12, color: changMuted),
          ),
        ],
      ),
    ),
  );
}

class _StarterCard extends StatelessWidget {
  const _StarterCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    this.onTap,
  });
  final String title, description;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 32, color: changBlue),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: changInk,
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: const TextStyle(color: changMuted, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ConversationHistory extends ConsumerWidget {
  const _ConversationHistory({
    required this.selectedId,
    required this.onSelect,
    required this.onDelete,
    required this.enabled,
  });
  final String? selectedId;
  final bool enabled;
  final ValueChanged<String?> onSelect;
  final ValueChanged<AssistantConversation> onDelete;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Padding(
        padding: EdgeInsets.all(20),
        child: Text(
          'Cuộc trò chuyện',
          style: TextStyle(
            fontSize: 20,
            color: changInk,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: OutlinedButton.icon(
          onPressed: enabled ? () => onSelect(null) : null,
          icon: const Icon(Icons.add),
          label: const Text('Cuộc trò chuyện mới'),
        ),
      ),
      const SizedBox(height: 12),
      Expanded(
        child: ref
            .watch(assistantConversationsProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: AssistantError(
                  assistantErrorMessage(error),
                  onRetry: () => ref.invalidate(assistantConversationsProvider),
                ),
              ),
              data: (items) => items.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'Chưa có cuộc trò chuyện.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: changMuted),
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return ListTile(
                          selected: item.id == selectedId,
                          selectedTileColor: changSoft,
                          leading: const Icon(
                            Icons.chat_bubble_outline,
                            color: changBlue,
                          ),
                          title: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            studyDateLabel(studyToday(item.updatedAt)),
                          ),
                          onTap: enabled ? () => onSelect(item.id) : null,
                          trailing: IconButton(
                            tooltip: 'Xóa cuộc trò chuyện',
                            onPressed: enabled ? () => onDelete(item) : null,
                            icon: const Icon(Icons.delete_outline, size: 20),
                          ),
                        );
                      },
                    ),
            ),
      ),
    ],
  );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, this.onPlan});
  final AssistantMessage message;
  final Future<void> Function([AssistantPlanningRequest? request])? onPlan;
  @override
  Widget build(BuildContext context) {
    final own = message.role == 'user';
    AssistantPlanningRequest? captured;
    if (message.planningIntent != null) {
      try {
        captured = AssistantPlanningRequest.fromJson(message.planningIntent!);
      } catch (_) {
        /* Incomplete suggestions are filled in on the request form. */
      }
    }
    return Align(
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            crossAxisAlignment: own
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Text(
                own ? 'Bạn' : 'Chặng AI',
                style: const TextStyle(
                  color: changBlue,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: own ? changSoft : const Color(0xFFF0F4F9),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SelectableText(
                  message.text,
                  style: const TextStyle(color: changInk, height: 1.5),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                studyClock(message.createdAt),
                style: const TextStyle(color: changMuted, fontSize: 12),
              ),
              if (message.planningIntent != null) ...[
                const SizedBox(height: 10),
                FeatureCard(
                  color: const Color(0xFFFFF9E9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'THÔNG TIN ĐÃ GHI NHẬN',
                        style: TextStyle(
                          color: changInk,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (captured != null) ...[
                        Text(
                          '${studyDateLabel(captured.day)} · ${studyClock(captured.start)} – ${studyClock(captured.end)}',
                          style: const TextStyle(
                            color: changInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        for (final task in captured.tasks)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('${task.title} · ${task.minutes} phút'),
                          ),
                        if (captured.tasks.length > 1 &&
                            captured.breakMinutes > 0)
                          Text(
                            'Nghỉ giữa hai việc · ${captured.breakMinutes} phút',
                          ),
                        Text(
                          'Tổng ${captured.totalMinutes} phút / khung ${captured.windowMinutes} phút',
                        ),
                        if (captured.totalMinutes > captured.windowMinutes)
                          AssistantError(captured.validationError!),
                      ],
                      const SizedBox(height: 8),
                      const Text(
                        'Chưa tạo kế hoạch. Kiểm tra ngày, giờ và công việc trước khi tạo bản nháp.',
                        style: TextStyle(color: changMuted),
                      ),
                      const SizedBox(height: 12),
                      FeatureButton(
                        'Kiểm tra yêu cầu',
                        onPressed: onPlan == null
                            ? null
                            : () {
                                AssistantPlanningRequest? request;
                                try {
                                  request = AssistantPlanningRequest.fromJson(
                                    message.planningIntent!,
                                  );
                                } catch (_) {
                                  /* The form asks for any missing fields. */
                                }
                                onPlan!(request);
                              },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
