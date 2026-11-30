/// Calendar days in Vietnam; habit check-ins never depend on device timezone.
DateTime studyToday([DateTime? now]) {
  final vietnam = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  return DateTime(vietnam.year, vietnam.month, vietnam.day);
}

DateTime studyDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);
DateTime studyWeek(DateTime value) =>
    DateTime(value.year, value.month, value.day - value.weekday + 1);
DateTime studyNextDay(DateTime value, [int count = 1]) =>
    DateTime(value.year, value.month, value.day + count);
String studyDateKey(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
String studyDateLabel(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
DateTime studyMidnightUtc(DateTime value) => DateTime.utc(
  value.year,
  value.month,
  value.day,
).subtract(const Duration(hours: 7));
String studyClock(DateTime value) {
  final date = value.toUtc().add(const Duration(hours: 7));
  return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

String quantityLabel(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
double? parseQuantity(String value) {
  final normalized = value.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(normalized)) return null;
  final result = double.tryParse(normalized);
  return result == null || result <= 0 || result > 99999999.99 ? null : result;
}

int goalPercent(num current, num target) =>
    target <= 0 ? 0 : (current / target * 100).round().clamp(0, 100);
