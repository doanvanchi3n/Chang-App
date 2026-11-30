import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/widgets/feature_surface.dart';
import '../../../core/utils/study_date.dart';
import '../../progress/presentation/widgets/progress_widgets.dart';
import '../data/statistics_repository.dart';
import '../domain/weekly_statistics.dart';
import 'statistics_widgets.dart';
import 'weekly_review_page.dart';

class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({super.key, this.initialWeek});
  final DateTime? initialWeek;
  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  late DateTime _week = studyWeek(widget.initialWeek ?? studyToday());
  @override
  Widget build(BuildContext context) => ProgressSurface(
    title: 'Tiến độ học tập',
    navigation: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton(
              onPressed: () =>
                  GoRouter.maybeOf(context)?.go('/progress?tab=goals'),
              child: const Text('Mục tiêu'),
            ),
            TextButton(
              onPressed: () =>
                  GoRouter.maybeOf(context)?.go('/progress?tab=habits'),
              child: const Text('Thói quen'),
            ),
            const Chip(label: Text('Thống kê'), backgroundColor: changSoft),
          ],
        ),
        const SizedBox(height: 12),
        StatisticsWeekPicker(
          week: _week,
          onChanged: (value) => setState(() => _week = value),
        ),
        const SizedBox(height: 12),
        ref
            .watch(weeklyStatisticsProvider(_week))
            .when(
              loading: () => const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, _) => StatisticsLoadError(
                onRetry: () => ref.invalidate(weeklyStatisticsProvider(_week)),
              ),
              data: (summary) => _content(summary),
            ),
      ],
    ),
  );

  Widget _content(WeeklyStatistics data) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(statisticsAsOf(data), style: const TextStyle(color: changMuted)),
      const SizedBox(height: 20),
      StatisticsTotals(data),
      const SizedBox(height: 20),
      if (data.empty) ...[
        const ProgressNotice(
          'Chưa có dữ liệu trong tuần này. Hoàn thành phiên tập trung hoặc công việc để xem tiến độ.',
        ),
        const SizedBox(height: 16),
      ],
      LayoutBuilder(
        builder: (context, constraints) {
          final daily = StatisticsBars(
            title: 'Thời gian theo ngày',
            subtitle: 'Thời gian tập trung trong tuần này.',
            values: data.daily
                .map(
                  (item) => (
                    '${item.day.day.toString().padLeft(2, '0')}/${item.day.month.toString().padLeft(2, '0')}',
                    item.seconds,
                  ),
                )
                .toList(),
            footer: data.currentWeek && data.daily.length < 7
                ? const ProgressNotice(
                    'Các ngày chưa đến chưa được tính vào thống kê.',
                  )
                : null,
          );
          final projects = StatisticsBars(
            title: 'Theo dự án',
            subtitle: 'Thời gian tập trung theo dự án trong tuần.',
            values: data.projects
                .map((item) => (item.name, item.seconds))
                .toList(),
            footer: FeatureButton(
              'Nhìn lại tuần này →',
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WeeklyReviewPage(initialWeek: _week),
                  ),
                );
                if (mounted) ref.invalidate(weeklyStatisticsProvider(_week));
              },
              secondary: true,
            ),
          );
          return constraints.maxWidth >= 850
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: daily),
                    const SizedBox(width: 20),
                    Expanded(child: projects),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [daily, const SizedBox(height: 16), projects],
                );
        },
      ),
      const SizedBox(height: 18),
      const ProgressNotice(
        'Thời gian lấy từ phiên tập trung đã kết thúc, không tính lúc tạm dừng. Công việc hoàn thành được tính độc lập với phiên học.',
      ),
      const SizedBox(height: 14),
      const LearningMascot('Xem lại để chọn bước tiếp theo.'),
    ],
  );
}
