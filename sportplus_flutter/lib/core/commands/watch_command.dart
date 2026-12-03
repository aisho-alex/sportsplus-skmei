import '../models/notification_settings.dart';
import '../models/watch_alarm.dart';
import '../formatting.dart';

/// Семантическая команда часам. Транспорт отвечает за её кодирование
/// в байты конкретного протокола; UUID и форматы пакетов здесь не заданы.
sealed class WatchCommand {
  const WatchCommand();

  String get description;
}

final class SyncTimeCommand extends WatchCommand {
  const SyncTimeCommand(this.time);

  final DateTime time;

  @override
  String get description =>
      'Синхронизация времени (${formatHourMinute(time.hour, time.minute)})';
}

final class SetAlarmCommand extends WatchCommand {
  const SetAlarmCommand(this.alarm);

  final WatchAlarm alarm;

  @override
  String get description {
    final time = formatHourMinute(alarm.hour, alarm.minute);
    return alarm.enabled
        ? 'Установка будильника $time'
        : 'Отключение будильника $time';
  }
}

/// Отключение будильника на часах.
///
/// Отдельной команды удаления слота в протоколе нет: транспорт перезаписывает
/// слот со снятым битом включения, сохраняя время и дни недели. Команда
/// адресует слот по [alarmId].
final class DeleteAlarmCommand extends WatchCommand {
  const DeleteAlarmCommand(this.alarmId);

  final String alarmId;

  @override
  String get description => 'Отключение будильника';
}

final class SetNotificationSettingsCommand extends WatchCommand {
  const SetNotificationSettingsCommand(this.settings);

  final NotificationSettings settings;

  @override
  String get description => 'Применение настроек уведомлений';
}

final class RequestWatchStatusCommand extends WatchCommand {
  const RequestWatchStatusCommand();

  @override
  String get description => 'Запрос состояния часов';
}

final class RequestActivityHistoryCommand extends WatchCommand {
  const RequestActivityHistoryCommand();

  static const int dayCount = 15;

  @override
  String get description => 'Запрос истории активности за $dayCount дней';
}
