/// Координатор foreground-сервиса связи с часами: связывает жизненный цикл
/// BLE-соединения (`AndroidBleTransport`) с `WatchConnectionService` через
/// [WatchConnectionBridge].
///
/// Последовательность:
/// - [onWatchConnected] вызывается после успешного handshake (когда часы
///   уже отвечают): сначала запрашивается POST_NOTIFICATIONS через
///   [NotificationPermissions.ensurePostNotificationsPermission] (без него
///   на API 33+ уведомление сервиса не видно, но сам сервис работает),
///   затем запускается сервис с именем устройства в уведомлении. При
///   автопереподключении вызывается снова — повторный старт идемпотентен;
/// - [onWatchDisconnected] вызывается при явном отключении и dispose
///   транспорта. При непреднамеренном разрыве сервис НЕ останавливается:
///   транспорт сначала пытается переподключиться, удерживая процесс и
///   BLE-стек; остановка произойдёт только при явной отмене.
///
/// Ничто здесь не является фатальным для BLE: отказ в разрешении, ошибка
/// платформенного канала или отсутствие нативной стороны логируются и
/// проглатываются — соединение с часами важнее видимости уведомления.
library;

import '../permissions/notification_permissions.dart';
import 'watch_connection_bridge.dart';

/// Управляет запуском/остановом `WatchConnectionService` по событиям
/// BLE-подключения. Создаётся только в Android-транспорте; в тестах
/// подставляются fake-мост и fake-шлюз разрешений.
class WatchConnectionServiceCoordinator {
  factory WatchConnectionServiceCoordinator({
    required WatchConnectionBridge bridge,
    NotificationPermissions? permissions,
    void Function(String message)? log,
  }) => WatchConnectionServiceCoordinator._(
    bridge,
    permissions ?? NotificationPermissions(),
    log,
  );

  WatchConnectionServiceCoordinator._(
    this._bridge,
    this._permissions,
    this._log,
  );

  final WatchConnectionBridge _bridge;
  final NotificationPermissions _permissions;
  final void Function(String message)? _log;

  /// Успешный handshake: запрашивает POST_NOTIFICATIONS (отказ не мешает
  /// запуску — уведомление сервиса будет скрыто системой, но процесс
  /// сервис всё равно удержит) и запускает foreground-сервис.
  Future<void> onWatchConnected(String deviceName) async {
    try {
      final permission = await _permissions.ensurePostNotificationsPermission();
      if (!permission.isGranted) {
        _log?.call(
          'Разрешение на уведомления не выдано — уведомление сервиса '
          'связи может быть скрыто системой',
        );
      }
    } catch (error) {
      _log?.call('Не удалось запросить разрешение на уведомления: $error');
    }
    try {
      final started = await _bridge.start(deviceName: deviceName);
      if (!started) {
        _log?.call(
          'Foreground-сервис связи не подтвердил запуск — при сворачивании '
          'связь с часами может оборваться',
        );
      }
    } catch (error) {
      _log?.call('Не удалось запустить foreground-сервис связи: $error');
    }
  }

  /// Явное отключение или dispose транспорта: останавливает сервис.
  /// Непреднамеренный разрыв сюда не относится — на время
  /// автопереподключения сервис остаётся активным. Ошибки платформенного
  /// канала не пробрасываются.
  Future<void> onWatchDisconnected() async {
    try {
      await _bridge.stop();
    } catch (error) {
      _log?.call('Не удалось остановить foreground-сервис связи: $error');
    }
  }
}
