/// Направление записи в журнале обмена.
enum LogDirection { appToWatch, watchToApp, system }

/// Одна запись журнала BLE. Полезная нагрузка намеренно не описана,
/// пока протокол не подтверждён реверс-инжинирингом.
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
