import 'package:chang_app/features/calendar/domain/schedule_event.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime at(int hour, [int minute = 0]) => DateTime(2030, 10, 8, hour, minute);
ScheduleEvent event(
  int from,
  int until, {
  int fromMinute = 0,
  int endMinute = 0,
}) => ScheduleEvent(
  id: '$from',
  title: 'Tiếng Anh',
  start: at(from, fromMinute),
  end: at(until, endMinute),
);

void main() {
  test('Touching boundaries do not overlap; intersection is 25 minutes', () {
    final english = event(19, 20);
    expect(english.overlaps(at(18, 35), at(19)), false);
    expect(english.overlaps(at(20), at(20, 25)), false);
    expect(english.overlapMinutes(at(19, 10), at(19, 35)), 25);
    expect(english.overlapMinutes(at(19, 50), at(20, 15)), 10);
  });
  test('Suggests 20:10–20:35 after English, without mutating events', () {
    final english = event(19, 20);
    expect(nextScheduleSlot(at(19, 10), 25, [english]), at(20, 10));
    expect(english.start, at(19));
    expect(english.end, at(20));
  });
  test('Suggestion skips later conflicts even when input is unordered', () {
    expect(
      nextScheduleSlot(at(19, 10), 25, [event(20, 21), event(19, 20)]),
      at(21, 10),
    );
  });
  test('No suggestion when the rest of the day is full', () {
    expect(nextScheduleSlot(at(23, 10), 25, [event(23, 24)]), isNull);
  });
  test('Free slots merge overlapping events and clip overnight events', () {
    final slots = freeScheduleSlots(
      [event(-1, 9), event(10, 12), event(11, 13), event(23, 25)],
      at(0),
      at(24),
    );
    expect(slots.map((s) => [s.start, s.end]).toList(), [
      [at(9), at(10)],
      [at(13), at(23)],
    ]);
  });
  test('Preview interval detects an event after midnight', () {
    final tomorrow = event(24, 25);
    expect(tomorrow.overlaps(at(23, 50), at(24, 15)), true);
    expect(scheduleRange(at(23, 50), at(24, 15)), '23:50–00:15 (+1 ngày)');
  });
  test(
    'Suggestion records last blocking event and short date across month end',
    () {
      final math = ScheduleEvent(
        id: 'math',
        title: 'Toán',
        start: at(20, 5),
        end: at(20, 45),
      );
      final suggestion = findScheduleSuggestion(at(19, 10), 25, [
        event(19, 20),
        math,
      ]);
      expect(suggestion?.start, at(20, 55));
      expect(suggestion?.afterEvent?.title, 'Toán');
      expect(suggestion?.gapMinutes, 10);
      expect(scheduleShortDate(at(8)), '08/10');
      expect(
        scheduleRange(
          DateTime(2030, 10, 31, 23, 50),
          DateTime(2030, 11, 1, 0, 15),
        ),
        '23:50–00:15 (+1 ngày)',
      );
    },
  );
  test('Suggestion records last blocking event and short date across month end', () {
    final math = ScheduleEvent(
      id: 'math',
      title: 'Toán',
      start: at(20, 5),
      end: at(20, 45),
    );
    final suggestion = findScheduleSuggestion(at(19, 10), 25, [event(19, 20), math]);
    expect(suggestion?.start, at(20, 55));
    expect(suggestion?.afterEvent?.title, 'Toán');
    expect(suggestion?.gapMinutes, 10);
    expect(scheduleShortDate(at(8)), '08/10');
    expect(
      scheduleRange(DateTime(2030, 10, 31, 23, 50), DateTime(2030, 11, 1, 0, 15)),
      '23:50–00:15 (+1 ngày)',
    );
  });
}
