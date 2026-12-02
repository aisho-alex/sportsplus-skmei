/// Обнаруженные BLE-часы. [id] — идентификатор устройства на уровне транспорта.
class WatchDevice {
  const WatchDevice({required this.id, required this.name, this.rssi});

  final String id;
  final String name;
  final int? rssi;

  @override
  bool operator ==(Object other) => other is WatchDevice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
