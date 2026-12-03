import '../commands/watch_command.dart';
import '../models/activity_day.dart';
import '../models/ble_log_entry.dart';
import '../models/watch_alarm.dart';
import '../models/watch_data.dart';
import '../models/watch_device.dart';

/// События транспорта. Реальная BLE-реализация должна порождать те же
/// события, чтобы UI и контроллер не зависели от источника данных.
sealed class BleEvent {
  const BleEvent();
}

final class ScanStateChanged extends BleEvent {
  const ScanStateChanged(this.isScanning);

  final bool isScanning;
}

final class DeviceFound extends BleEvent {
  const DeviceFound(this.device);

  final WatchDevice device;
}

final class WatchConnected extends BleEvent {
  const WatchConnected(this.device);

  final WatchDevice device;
}

final class WatchDisconnected extends BleEvent {
  const WatchDisconnected({this.reason, this.reconnectScheduled = false});

  final String? reason;
  final bool reconnectScheduled;
}

final class WatchDataUpdated extends BleEvent {
  const WatchDataUpdated(this.data);

  final WatchData data;
}

final class ActivityHistoryReceived extends BleEvent {
  const ActivityHistoryReceived(this.days);

  final List<ActivityDay> days;
}

final class WatchAlarmsReceived extends BleEvent {
  const WatchAlarmsReceived(this.alarms);

  final List<WatchAlarm> alarms;
}

final class CommandCompleted extends BleEvent {
  const CommandCompleted(this.command, {required this.success, this.message});

  final WatchCommand command;
  final bool success;
  final String? message;
}

final class LogEntryAdded extends BleEvent {
  const LogEntryAdded(this.entry);

  final BleLogEntry entry;
}

final class TransportError extends BleEvent {
  const TransportError(this.message);

  final String message;
}
