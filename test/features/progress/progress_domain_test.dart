import 'package:chang_app/core/utils/study_date.dart';
import 'package:chang_app/features/habits/domain/study_habit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Adjusting 100 to 80 changes 40% to 50% without adding quantity', () {
    expect(goalPercent(40, 100), 40);
    expect(goalPercent(40, 80), 50);
    expect(goalPercent(120, 100), 100);
    expect(parseQuantity('10,25'), 10.25);
    for (final value in ['0', '-1', 'NaN', '1.234', '100000000']) {
      expect(parseQuantity(value), isNull);
    }
  });
  test('Vietnam date rolls at UTC 17:00 regardless of device timezone', () {
    expect(studyToday(DateTime.utc(2030, 10, 8, 17)), DateTime(2030, 10, 9));
    expect(
      studyMidnightUtc(DateTime(2030, 10, 9)),
      DateTime.utc(2030, 10, 8, 17),
    );
  });
  StudyHabit habit({
    List<HabitLog> logs = const [],
    List<HabitSchedule> versions = const [],
  }) => StudyHabit(
    id: 'habit',
    title: 'Đọc sách',
    startDate: DateTime(2030, 10, 7),
    days: [1, 3, 5],
    minutes: 10,
    updatedAt: DateTime.utc(2030),
    logs: logs,
    schedules: versions,
  );
  HabitLog log(int day) => HabitLog(
    '$day',
    DateTime(2030, 10, day),
    DateTime.utc(2030, 10, day, 12),
  );
  test('Start date, rest and future are distinct, rest preserves streak', () {
    final item = habit(logs: [log(7), log(9)]);
    final today = DateTime(2030, 10, 10);
    expect(
      item.stateOn(DateTime(2030, 10, 6), today),
      HabitDayState.beforeStart,
    );
    expect(item.stateOn(DateTime(2030, 10, 8), today), HabitDayState.rest);
    expect(item.stateOn(DateTime(2030, 10, 9), today), HabitDayState.completed);
    expect(item.stateOn(DateTime(2030, 10, 11), today), HabitDayState.future);
    expect(item.streaks(today), (current: 2, longest: 2));
  });
  test(
    'A missed scheduled day breaks current streak; undo recomputes longest',
    () {
      final today = DateTime(2030, 10, 14);
      expect(habit(logs: [log(7), log(9)]).streaks(today), (
        current: 0,
        longest: 2,
      ));
      expect(habit(logs: [log(7)]).streaks(today), (current: 0, longest: 1));
    },
  );
  test('Edited weekdays preserve the old schedule and recorded history', () {
    final item = habit(
      logs: [log(7), log(9)],
      versions: [
        HabitSchedule(DateTime(2030, 10, 7), [1, 3, 5]),
        HabitSchedule(DateTime(2030, 10, 10), [2, 4]),
      ],
    );
    expect(item.scheduledOn(DateTime(2030, 10, 9)), true);
    expect(item.scheduledOn(DateTime(2030, 10, 11)), false);
    expect(item.scheduledOn(DateTime(2030, 10, 10)), true);
    expect(item.doneOn(DateTime(2030, 10, 9)), true);
  });
}
