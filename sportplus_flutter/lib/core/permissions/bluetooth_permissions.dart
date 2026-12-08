/// Runtime-разрешения Bluetooth для Android.
///
/// Матрица разрешений (см. `android/app/src/main/AndroidManifest.xml`):
/// - Android 12+ (API 31+): `BLUETOOTH_SCAN` / `BLUETOOTH_CONNECT`;
/// - Android 6–11 (API 23–30): `ACCESS_FINE_LOCATION` — BLE-сканирование
///   системой приравнено к геолокации;
/// - остальные платформы: runtime-разрешений нет, модуль — no-op.
///
/// Версию Android SDK определяем без device_info: permission_handler
/// трактует [Permission.bluetooth] как «legacy-группа `BLUETOOTH` есть в
/// манифесте», а наш манифест объявляет `BLUETOOTH`/`BLUETOOTH_ADMIN`
/// с `maxSdkVersion="30"`, поэтому статус `granted` у этой группы возможен
/// только на API ≤ 30. На API 31+ `Permission.location` не запрашивается:
/// её нет в манифесте новых Android, а диалог она бы не показала.
///
/// Контроллер вызывает модуль перед поиском и подключением к часам.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:permission_handler/permission_handler.dart'
    as ph
    show openAppSettings;

export 'package:permission_handler/permission_handler.dart'
    show Permission, PermissionStatus;

/// Итог проверки/запроса Bluetooth-разрешений.
enum BluetoothPermissionState {
  /// Все нужные разрешения выданы (на не-Android — всегда).
  granted,

  /// Пользователь отказал; запрос можно повторить.
  denied,

  /// Отказ навсегда («Не спрашивать снова») либо разрешение ограничено
  /// системой; выдать его можно только в настройках приложения, см.
  /// [BluetoothPermissions.openAppSettings].
  permanentlyDenied,
}

/// Типизированный результат [BluetoothPermissions.ensureScanPermissions] /
/// [BluetoothPermissions.ensureConnectPermissions].
class BluetoothPermissionsResult {
  const BluetoothPermissionsResult(
    this.state, {
    this.deniedPermissions = const [],
  });

  final BluetoothPermissionState state;

  /// Разрешения, не выданные пользователем; пусто при [isGranted].
  final List<Permission> deniedPermissions;

  bool get isGranted => state == BluetoothPermissionState.granted;

  /// `true`, если дальше поможет только экран настроек приложения.
  bool get requiresSettings =>
      state == BluetoothPermissionState.permanentlyDenied;

  /// Бросает [BluetoothPermissionsException], если разрешения не выданы.
  void throwIfNotGranted() {
    if (!isGranted) throw BluetoothPermissionsException(this);
  }

  @override
  String toString() =>
      'BluetoothPermissionsResult($state, denied: $deniedPermissions)';
}

/// Ошибка для вызывающего кода, предпочитающего исключения результату.
class BluetoothPermissionsException implements Exception {
  const BluetoothPermissionsException(this.result);

  final BluetoothPermissionsResult result;

  /// `true`, если пользователю нужно открыть настройки приложения.
  bool get requiresSettings => result.requiresSettings;

  @override
  String toString() =>
      'BluetoothPermissionsException(${result.state}, '
      'denied: ${result.deniedPermissions})';
}

/// Точка доступа к permission_handler; интерфейс выделен для подмены в тестах.
abstract interface class BluetoothPermissionsGateway {
  /// Приложение работает на Android — единственной платформе, где нужны
  /// runtime-разрешения Bluetooth.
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
class PermissionHandlerGateway implements BluetoothPermissionsGateway {
  PermissionHandlerGateway({bool? isAndroid})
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

/// Проверка и запрос runtime-разрешений Bluetooth перед scan/connect.
class BluetoothPermissions {
  BluetoothPermissions({BluetoothPermissionsGateway? gateway})
    : _gateway = gateway ?? PermissionHandlerGateway();

  final BluetoothPermissionsGateway _gateway;

  /// Разрешения для BLE-сканирования: `BLUETOOTH_SCAN` и `BLUETOOTH_CONNECT`
  /// на API 31+, `ACCESS_FINE_LOCATION` на API 23–30. CONNECT нужен даже при
  /// поиске: Android требует его для чтения имени и MAC-адреса устройства.
  Future<BluetoothPermissionsResult> ensureScanPermissions() =>
      _ensure(const [Permission.bluetoothScan, Permission.bluetoothConnect]);

  /// Разрешения для подключения к найденным часам: `BLUETOOTH_CONNECT`
  /// на API 31+, `ACCESS_FINE_LOCATION` на API 23–30.
  Future<BluetoothPermissionsResult> ensureConnectPermissions() =>
      _ensure(const [Permission.bluetoothConnect]);

  /// Открывает системные настройки приложения — единственный путь выдать
  /// разрешение после [BluetoothPermissionState.permanentlyDenied].
  Future<bool> openAppSettings() => _gateway.openAppSettings();

  Future<BluetoothPermissionsResult> _ensure(
    List<Permission> modernPermissions,
  ) async {
    // Runtime-разрешения Bluetooth существуют только на Android.
    if (!_gateway.isAndroid) {
      return const BluetoothPermissionsResult(BluetoothPermissionState.granted);
    }

    final permissions = await _isLegacyAndroid()
        ? const [Permission.location]
        : modernPermissions;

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
      return const BluetoothPermissionsResult(BluetoothPermissionState.granted);
    }
    return BluetoothPermissionsResult(
      permanentlyDenied
          ? BluetoothPermissionState.permanentlyDenied
          : BluetoothPermissionState.denied,
      deniedPermissions: List.unmodifiable(denied),
    );
  }

  /// `true` на Android API ≤ 30, где вместо `BLUETOOTH_SCAN`/`CONNECT`
  /// действует `ACCESS_FINE_LOCATION`. См. комментарий к библиотеке.
  Future<bool> _isLegacyAndroid() async =>
      await _gateway.check(Permission.bluetooth) == PermissionStatus.granted;
}
