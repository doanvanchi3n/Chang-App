import 'package:flutter/material.dart';

import '../../../app/widgets/adaptive_content.dart';
import '../../../app/widgets/feature_surface.dart';
import '../domain/schedule_event.dart';
import 'widgets/schedule_widgets.dart';

enum ConflictAction { suggestion, custom, force }

class ConflictChoice {
  const ConflictChoice(this.action, [this.start]);
  final ConflictAction action;
  final DateTime? start;
}

class ScheduleConflictPage extends StatefulWidget {
  const ScheduleConflictPage({
    super.key,
    required this.proposed,
    required this.taskTitle,
    required this.events,
  });

  final ScheduleEvent proposed;
  final String taskTitle;
  final List<ScheduleEvent> events;

  @override
  State<ScheduleConflictPage> createState() => _ScheduleConflictPageState();
}

class _ScheduleConflictPageState extends State<ScheduleConflictPage> {
  bool _custom = false;

  @override
  Widget build(BuildContext context) {
    final proposed = widget.proposed;
    final minutes = proposed.end.difference(proposed.start).inMinutes;
    final conflicts = widget.events
        .where((e) => e.overlaps(proposed.start, proposed.end))
        .toList();
    final suggestionResult = conflicts.isEmpty
        ? null
        : findScheduleSuggestion(proposed.start, minutes, widget.events);
    final suggestion = suggestionResult?.start;
    final range = suggestion == null
        ? null
        : scheduleRange(suggestion, suggestion.add(Duration(minutes: minutes)));
    void close(ConflictChoice? value) => Navigator.pop(context, value);

    Widget existingCard(ScheduleEvent event) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF3FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFC5DDFC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.event_available_outlined, size: 16, color: changBlue),
              SizedBox(width: 6),
              Text(
                'LỊCH ĐÃ CÓ',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: changBlue,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            event.title,
            style: const TextStyle(
              color: changInk,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 15,
                color: changMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${scheduleDate(event.start)} · ${scheduleRange(event.start, event.end)}',
                  style: const TextStyle(
                    color: changInk,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    Widget detailRow(String label, String value) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(color: changMuted, fontSize: 13),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: changInk,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );

    Widget proposedCard() => DashedBox(
      borderColor: const Color(0xFFF2B84B),
      backgroundColor: const Color(0xFFFFF8E1),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.edit_outlined, size: 16, color: Color(0xFFB45309)),
              SizedBox(width: 6),
              Text(
                'ĐANG ĐỀ XUẤT',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFB45309),
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            proposed.title,
            style: const TextStyle(
              color: changInk,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 15,
                color: changMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${scheduleDate(proposed.start)} · ${scheduleRange(proposed.start, proposed.end)}',
                  style: const TextStyle(
                    color: changInk,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 20, color: Color(0xFFF1DCA7)),
          detailRow('Thuộc công việc', widget.taskTitle),
          const SizedBox(height: 6),
          detailRow('Thời lượng', '$minutes phút'),
        ],
      ),
    );

    Widget optionCard({
      Key? key,
      required bool selected,
      required VoidCallback onTap,
      required String title,
      required List<Widget> details,
    }) => Material(
      key: key,
      color: selected ? const Color(0xFFEFF6FF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? changBlue : changBorder,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: selected ? changBlue : changMuted,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: changInk,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: details,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Widget detailLine(IconData icon, Color iconColor, String text) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 15, color: iconColor),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: changInk,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );

    final subtitleText = conflicts.length == 1
        ? 'Chọn giờ mới để xem trước; lịch ${conflicts.first.title} được giữ nguyên.'
        : 'Chọn giờ mới để xem trước; các lịch đã có được giữ nguyên.';

    final useCustom = _custom || suggestion == null;

    return CalendarSurface(
      title: 'Trùng lịch',
      desktopBackLabel: 'Về xếp lịch',
      onBack: () => close(null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Khung giờ này đang trùng lịch',
            style: TextStyle(
              color: changInk,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 14),
          ScheduleNotice(
            conflicts.isEmpty
                ? 'Lịch đã thay đổi. Hãy chọn lại giờ.'
                : conflicts
                      .map(
                        (e) =>
                            'Trùng ${e.overlapMinutes(proposed.start, proposed.end)} phút với ${e.title}.',
                      )
                      .join('\n'),
            warning: true,
          ),
          const SizedBox(height: 10),
          const Text(
            'Chọn cách xử lý để tiếp tục. Chưa có thay đổi nào được lưu.',
            style: TextStyle(color: changMuted, fontSize: 14.5),
          ),
          const SizedBox(height: 20),
          AdaptiveColumns(
            primary: FeatureCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Các lịch liên quan',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: changInk,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final event in conflicts) ...[
                    existingCard(event),
                    const SizedBox(height: 12),
                  ],
                  proposedCard(),
                ],
              ),
            ),
            secondary: FeatureCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Chọn cách xử lý',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: changInk,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitleText,
                    style: const TextStyle(color: changMuted, fontSize: 13.5),
                  ),
                  const SizedBox(height: 14),
                  if (suggestion != null)
                    optionCard(
                      key: const ValueKey('choose-suggested-slot'),
                      selected: !_custom,
                      onTap: () => setState(() => _custom = false),
                      title: 'Dùng giờ $range',
                      details: [
                        detailLine(
                          Icons.schedule_outlined,
                          changMuted,
                          '$range  ($minutes phút)',
                        ),
                        detailLine(
                          Icons.check_circle_rounded,
                          const Color(0xFF12805C),
                          'Chưa có lịch được ghi nhận trong khoảng này.',
                        ),
                        detailLine(
                          Icons.info_outline_rounded,
                          changMuted,
                          suggestionResult?.afterEvent != null
                              ? 'Cách lịch ${suggestionResult!.afterEvent!.title} ${suggestionResult.gapMinutes} phút.'
                              : 'Giữ khoảng nghỉ 10 phút sau lịch bị trùng.',
                        ),
                      ],
                    )
                  else
                    const ScheduleNotice(
                      'Chưa tìm thấy khoảng trống đủ dài trong ngày. Hãy chọn ngày hoặc giờ khác.',
                      warning: true,
                    ),
                  const SizedBox(height: 12),
                  optionCard(
                    selected: useCustom,
                    onTap: () => setState(() => _custom = true),
                    title: 'Tự chọn giờ khác',
                    details: [
                      detailLine(
                        Icons.calendar_today_outlined,
                        changMuted,
                        'Chọn ngày và giờ phù hợp với lịch của bạn.',
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  FeatureButton(
                    useCustom ? 'Tự chọn giờ khác' : 'Dùng giờ $range',
                    key: const ValueKey('confirm-conflict-choice'),
                    onPressed: () => close(
                      ConflictChoice(
                        useCustom
                            ? ConflictAction.custom
                            : ConflictAction.suggestion,
                        suggestion,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FeatureButton(
                    'Quay lại',
                    secondary: true,
                    onPressed: () => close(null),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton.icon(
                      onPressed: () =>
                          close(const ConflictChoice(ConflictAction.force)),
                      style: TextButton.styleFrom(
                        foregroundColor: changBlue,
                        textStyle: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      icon: const Icon(Icons.more_time, size: 18),
                      label: const Text('Vẫn thêm vào giờ trùng'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
