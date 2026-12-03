/// Мост к foreground-сервису связи с часами.
///
/// Android-сторона — `WatchConnectionService`
/// (`android/app/src/main/kotlin/com/sportplus/sportplus/WatchConnectionService.kt`):
/// foregroundServiceType `connectedDevice` с постоянным уведомлением,
/// `stopWithTask=false` + `START_STICKY`, поэтому процесс (и вместе с ним
/// BLE-соединение flutter_blue_plus и буфер уведомлений) переживает
/// сворачивание и свайп из recents — исправляет разрыв BLE при сворачивании.
///
/// Сервис не владеет BLE: соединение по-прежнему принадлежит
/// `AndroidBleTransport` в Flutter-движке, сервис лишь удерживает процесс.
/// Видимость уведомления на API 33+ зависит от POST_NOTIFICATIONS — см.
/// `NotificationPermissions.ensurePostNotificationsPermission`
/// (`lib/core/permissions/notification_permissions.dart`).
///
/// На не-Android канала нет: вызовы бросят [MissingPluginException] —
/// вызывающий код (интеграция в контроллер — следующий этап) должен
/// обращаться к мосту только на Android.
library;

import 'package:flutter/services.dart';

/// Typed-контракт foreground-сервиса для контроллера.
///
/// Позволяет подставлять fake-реализацию в тестах и не создавать
/// platform-каналы на десктопе, где их нет.
abstract interface class WatchConnectionBridge {
  /// Запускает foreground-сервис; [deviceName] попадает в текст уведомления.
  ///
  /// `true`, если запрос передан нативной стороне (сам старт асинхронный).
  Future<bool> start({String? deviceName});

  /// Останавливает сервис и снимает его уведомление.
  Future<void> stop();

  /// Активен ли сервис сейчас (по флагу нативной стороны).
  Future<bool> isRunning();

  /// Исключено ли приложение из оптимизации батареи.
  Future<bool> isIgnoringBatteryOptimizations();

  /// Открывает системный запрос исключения или общие настройки оптимизации.
  Future<void> requestIgnoreBatteryOptimizations();
}

/// Канал к `WatchConnectionService` через MainActivity.
class AndroidWatchConnectionBridge implements WatchConnectionBridge {
  AndroidWatchConnectionBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kChannelName);

  static const String kChannelName = 'com.sportplus.sportplus/watch_connection';

  final MethodChannel _channel;

  /// Запускает foreground-сервис; [deviceName] попадает в текст уведомления.
  @override
  Future<bool> start({String? deviceName}) async =>
      await _channel.invokeMethod<bool>('start', <String, Object?>{
        'deviceName': deviceName,
      }) ??
      false;

  /// Останавливает сервис и снимает его уведомление.
  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');

  /// Активен ли сервис сейчас (по флагу нативной стороны).
  @override
  Future<bool> isRunning() async =>
      await _channel.invokeMethod<bool>('isRunning') ?? false;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async =>
      await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
      true;

  @override
  Future<void> requestIgnoreBatteryOptimizations() =>
      _channel.invokeMethod<void>('requestIgnoreBatteryOptimizations');
}
