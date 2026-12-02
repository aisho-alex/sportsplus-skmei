String twoDigits(int value) => value.toString().padLeft(2, '0');

String formatHourMinute(int hour, int minute) =>
    '${twoDigits(hour)}:${twoDigits(minute)}';

String formatClock(DateTime value) =>
    '${twoDigits(value.hour)}:${twoDigits(value.minute)}:${twoDigits(value.second)}';

String formatDateTime(DateTime value) {
  return '${twoDigits(value.day)}.${twoDigits(value.month)}.${value.year}, '
      '${formatClock(value)}';
}

String formatDistanceKm(double meters) =>
    (meters / 1000).toStringAsFixed(2).replaceAll('.', ',');

String formatInteger(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) {
      buffer.write('\u202F');
    }
    buffer.write(digits[index]);
  }
  return value < 0 ? '−$buffer' : buffer.toString();
}

const List<String> weekdayShortNames = [
  'Пн',
  'Вт',
  'Ср',
  'Чт',
  'Пт',
  'Сб',
  'Вс',
];

String formatWeekdays(Set<int> weekdays) {
  if (weekdays.isEmpty) return 'Без повторения';
  if (weekdays.length == 7) return 'Ежедневно';
  if (weekdays.length == 5 && weekdays.containsAll(const {1, 2, 3, 4, 5})) {
    return 'По будням';
  }
  if (weekdays.length == 2 && weekdays.containsAll(const {6, 7})) {
    return 'По выходным';
  }
  final sorted = weekdays.toList()..sort();
  return sorted.map((day) => weekdayShortNames[day - 1]).join(', ');
}
