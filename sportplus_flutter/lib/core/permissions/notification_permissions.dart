/// Runtime-разрешения для источников уведомлений calls/SMS и foreground-
/// сервиса связи с часами.
///
/// Отдельные запросы (не одним диалогом), чтобы UI мог включать тумблеры
/// calls/SMS независимо:
/// - [NotificationPermissions.ensureCallPermissions] — группа `phone`
///   (в манифесте READ_PHONE_STATE + READ_CALL_LOG) и `contacts`
///   (READ_CONTACTS для имени контакта). После выдачи перерегистрирует
///   нативный PhoneStateListener через канал notification_access
///   (`refreshCallStateListener`), иначе listener, созданный до выдачи
///   разрешений, остаётся выключенным — это и был баг «UI disabled после
///   выдачи доступа»;
/// - [NotificationPermissions.ensureSmsPermissions] — группа `sms`
///   (RECEIVE_SMS) и `contacts`;
/// - [NotificationPermissions.ensurePostNotificationsPermission] —
///   POST_NOTIFICATIONS (API 33+), нужен, чтобы уведомление
///   `WatchConnectionService` было видно; на старых API permission_handler
///   сразу возвращает granted.
///
/// Не-Android — no-op (разрешения считаются выданными). Интегрирован в
/// `AppController`: запросы выполняются при включении тумблеров звонков/SMS
/// на странице уведомлений.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:permission_handler/permission_handler.dart'
    as ph
    show openAppSettings;

import '../notifications/android_notification_bridge.dart';

export 'package:permission_handler/permission_handler.dart'
    show Permission, PermissionStatus;

/// Итог проверки/запроса разрешений calls/SMS/уведомлений.
enum NotificationPermissionState {
  /// Все нужные разрешения выданы (на не-Android — всегда).
  granted,

  /// Пользователь отказал; запрос можно повторить.
  denied,

  /// Отказ навсегда либо разрешение ограничено системой; выдать его можно
  /// только в настройках приложения.
  permanentlyDenied,
}

/// Типизированный результат запросов [NotificationPermissions].
class NotificationPermissionsResult {
  const NotificationPermissionsResult(
    this.state, {
    this.deniedPermissions = const [],
  });

  final NotificationPermissionState state;

  /// Разрешения, не выданные пользователем; пусто при [isGranted].
  final List<Permission> deniedPermissions;

  bool get isGranted => state == NotificationPermissionState.granted;

  /// `true`, если дальше поможет только экран настроек приложения.
  bool get requiresSettings =>
      state == NotificationPermissionState.permanentlyDenied;

  @override
  String toString() =>
      'NotificationPermissionsResult($state, denied: $deniedPermissions)';
}

/// Точка доступа к permission_handler; интерфейс выделен для подмены в тестах.
abstract interface class NotificationPermissionsGateway {
  /// Приложение работает на Android — единственной платформе, где нужны
  /// эти runtime-разрешения.
  bool get isAndroid;

  Future<PermissionStatus> check(Permission permission);

  /// Запрашивает [permissions] одним системным диалогом и возвращает
  /// статус каждого разрешения.
  Future<Map<Permission, PermissionStatus>> request(
    List<Permission> permissions,
  );

  /// Открывает системные настройки приложения; `true`, если экран открыт.
  Future<bool> openAppSettings();
}

/// Реализация поверх плагина permission_handler.
class PermissionHandlerNotificationGateway
    implements NotificationPermissionsGateway {
  PermissionHandlerNotificationGateway({bool? isAndroid})
    : _isAndroid = isAndroid ?? (!kIsWeb && Platform.isAndroid);

  final bool _isAndroid;

  @override
  bool get isAndroid => _isAndroid;

  @override
  Future<PermissionStatus> check(Permission permission) => permission.status;

  @override
  Future<Map<Permission, PermissionStatus>> request(
    List<Permission> permissions,
  ) => permissions.request();

  @override
  Future<bool> openAppSettings() => ph.openAppSettings();
}

/// Проверка и запрос runtime-разрешений для calls/SMS и foreground-сервиса.
class NotificationPermissions {
  NotificationPermissions({
    NotificationPermissionsGateway? gateway,
    MethodChannel? channel,
  }) : _gateway = gateway ?? PermissionHandlerNotificationGateway(),
       _channel =
           channel ??
           const MethodChannel(AndroidNotificationBridge.kAccessChannelName);

  final NotificationPermissionsGateway _gateway;
  final MethodChannel _channel;

  /// Разрешения входящих звонков: группа `phone` (READ_PHONE_STATE +
  /// READ_CALL_LOG) + `contacts`. При успехе включает нативный
  /// PhoneStateListener через [refreshNativeCallListener].
  Future<NotificationPermissionsResult> ensureCallPermissions() async {
    final result = await _ensure(const [Permission.phone, Permission.contacts]);
    if (result.isGranted) await refreshNativeCallListener();
    return result;
  }

  /// Разрешения входящих SMS: группа `sms` (RECEIVE_SMS) + `contacts`.
  /// Манифестный `SmsReceiver` активен сразу после выдачи — нативной
  /// перерегистрации не требуется.
  Future<NotificationPermissionsResult> ensureSmsPermissions() =>
      _ensure(const [Permission.sms, Permission.contacts]);

  /// POST_NOTIFICATIONS (API 33+): без него уведомление foreground-сервиса
  /// связи с часами не показывается (сам сервис работает и без него).
  Future<NotificationPermissionsResult> ensurePostNotificationsPermission() =>
      _ensure(const [Permission.notification]);

  /// Открывает системные настройки приложения — единственный путь после
  /// [NotificationPermissionState.permanentlyDenied].
  Future<bool> openAppSettings() => _gateway.openAppSettings();

  /// Просит нативную сторону перепроверить разрешения звонков и включить
  /// PhoneStateListener. `true` — прослушка активна. Ошибки канала
  /// (десктоп, старая нативная сторона) трактуются как «не активна».
  Future<bool> refreshNativeCallListener() async {
    if (!_gateway.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('refreshCallStateListener') ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<NotificationPermissionsResult> _ensure(
    List<Permission> permissions,
  ) async {
    // Runtime-разрешения существуют только на Android.
    if (!_gateway.isAndroid) {
      return const NotificationPermissionsResult(
        NotificationPermissionState.granted,
      );
    }

    final statuses = await _gateway.request(permissions);
    final denied = <Permission>[];
    var permanentlyDenied = false;
    for (final permission in permissions) {
      // Плагин обязан вернуть статус каждого запрошенного разрешения;
      // отсутствие трактуем как отказ.
      final status = statuses[permission] ?? PermissionStatus.denied;
      switch (status) {
        case PermissionStatus.granted:
        case PermissionStatus.limited:
        case PermissionStatus.provisional:
          break;
        case PermissionStatus.denied:
          denied.add(permission);
        case PermissionStatus.permanentlyDenied:
        case PermissionStatus.restricted:
          permanentlyDenied = true;
          denied.add(permission);
      }
    }

    if (denied.isEmpty) {
      return const NotificationPermissionsResult(
        NotificationPermissionState.granted,
      );
    }
    return NotificationPermissionsResult(
      permanentlyDenied
          ? NotificationPermissionState.permanentlyDenied
          : NotificationPermissionState.denied,
      deniedPermissions: List.unmodifiable(denied),
    );
  }
}
