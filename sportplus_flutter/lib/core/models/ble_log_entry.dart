/// Направление записи в журнале обмена.
enum LogDirection { appToWatch, watchToApp, system }

/// Одна запись журнала BLE с человекочитаемым сообщением и optional-деталями.
class BleLogEntry {
  const BleLogEntry({
    required this.timestamp,
    required this.direction,
    required this.message,
    this.detail,
  });

  final DateTime timestamp;
  final LogDirection direction;
  final String message;
  final String? detail;
}
