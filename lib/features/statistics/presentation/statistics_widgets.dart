import 'package:flutter/material.dart';

import '../../../app/widgets/deadline_picker.dart';
import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../domain/weekly_statistics.dart';

String statisticsWeekLabel(DateTime week) =>
    '${studyDateLabel(week)} – ${studyDateLabel(studyNextDay(week, 6))}';

class StatisticsWeekPicker extends StatelessWidget {
  const StatisticsWeekPicker({
    super.key,
    required this.week,
    required this.onChanged,
    this.enabled = true,
  });
  final DateTime week;
  final ValueChanged<DateTime> onChanged;
  final bool enabled;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final date = TextButton.icon(
        onPressed: !enabled
            ? null
            : () async {
                final selected = await showChangDate(
                  context,
                  initial: week,
                  now: studyToday(),
                  firstDate: DateTime(2020),
                  lastDate: studyNextDay(studyWeek(studyToday()), 6),
                  title: 'Chọn tuần để xem',
                  confirmLabel: 'Xem tuần',
                );
                if (selected != null) onChanged(studyWeek(selected));
              },
        icon: const Icon(Icons.calendar_today_outlined, size: 21),
        label: Text(statisticsWeekLabel(week), textAlign: TextAlign.start),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 12),
        ),
      );
      final arrows = <Widget>[
        IconButton(
          tooltip: 'Tuần trước',
          onPressed: enabled ? () => onChanged(studyNextDay(week, -7)) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          tooltip: 'Tuần sau',
          onPressed: enabled && week.isBefore(studyWeek(studyToday()))
              ? () => onChanged(studyNextDay(week, 7))
              : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ];
      if (constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(1) >= 1.5) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            date,
            Row(mainAxisAlignment: MainAxisAlignment.end, children: arrows),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: date),
          ...arrows,
        ],
      );
    },
  );
}

class StatisticsTotals extends StatelessWidget {
  const StatisticsTotals(
    this.summary, {
    super.key,
    this.sessionValue,
    this.sessionSubtitle,
  });
  final WeeklyStatistics summary;
  final String? sessionValue, sessionSubtitle;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaled = MediaQuery.textScalerOf(context).scale(14) > 21;
      final columns = scaled && constraints.maxWidth < 600 ? 1 : 3;
      final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
      final values = [
        (
          quantityLabel(summary.focusSeconds / 60),
          'phút tập trung',
          Icons.schedule,
          const Color(0xFFFFF8E7),
        ),
        (
          sessionValue ?? '${summary.qualifyingSessions}',
          sessionSubtitle ?? 'phiên đủ 25 phút',
          Icons.menu_book_outlined,
          changSoft,
        ),
        (
          '${summary.completedTasks}',
          'công việc hoàn thành',
          Icons.task_alt,
          const Color(0xFFEDF9F1),
        ),
      ];
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final item in values)
            SizedBox(
              width: width,
              child: FeatureCard(
                color: item.$4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(item.$3, color: changBlue, size: 30),
                    const SizedBox(height: 12),
                    Text(
                      item.$1,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: changInk,
                      ),
                    ),
                    Text(item.$2, style: const TextStyle(color: changMuted)),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class StatisticsBars extends StatelessWidget {
  const StatisticsBars({
    super.key,
    required this.title,
    required this.subtitle,
    required this.values,
    this.footer,
  });
  final String title, subtitle;
  final List<(String, int)> values;
  final Widget? footer;
  @override
  Widget build(BuildContext context) {
    final max = values.fold<int>(
      0,
      (previous, item) => item.$2 > previous ? item.$2 : previous,
    );
    return FeatureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: changInk,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(color: changMuted)),
          const SizedBox(height: 20),
          if (values.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Chưa có thời gian tập trung được ghi nhận.',
                style: TextStyle(color: changMuted),
              ),
            ),
          for (var i = 0; i < values.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Semantics(
                label: '${values[i].$1}: ${preciseDuration(values[i].$2)}',
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${i + 1}.  ${values[i].$1}',
                            style: const TextStyle(color: changInk),
                          ),
                          Text(
                            preciseDuration(values[i].$2),
                            style: const TextStyle(
                              color: changInk,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: LinearProgressIndicator(
                          minHeight: 11,
                          value: max == 0 ? 0 : values[i].$2 / max,
                          color: changBlue,
                          backgroundColor: const Color(0xFFE7EFF7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ?footer,
        ],
      ),
    );
  }
}

class StatisticsLoadError extends StatelessWidget {
  const StatisticsLoadError({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => FeatureCard(
    child: Column(
      children: [
        const Icon(Icons.cloud_off, color: changMuted, size: 32),
        const SizedBox(height: 10),
        const Text(
          'Chưa tải được dữ liệu. Kiểm tra kết nối rồi thử lại.',
          textAlign: TextAlign.center,
        ),
        TextButton(onPressed: onRetry, child: const Text('Tải lại')),
      ],
    ),
  );
}

String statisticsAsOf(WeeklyStatistics data) => data.futureWeek
    ? 'Tuần này chưa bắt đầu.'
    : '${data.currentWeek ? 'Tuần đang diễn ra' : 'Tuần đã kết thúc'} · Cập nhật đến ${studyDateLabel(studyToday(data.asOf))}, ${studyClock(data.asOf)}';
