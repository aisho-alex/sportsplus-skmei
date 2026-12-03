import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import '../connection/watch_connection_bridge.dart';
import '../permissions/notification_permissions.dart';
import 'android_ble_transport.dart';
import 'ble_transport.dart';
import 'mock_ble_transport.dart';

/// Выбирает реальный BLE-транспорт на Android и mock-транспорт для тестов
/// на других платформах. Android-реализации foreground-сервиса и runtime-
/// разрешений создаются только здесь, поэтому mock platform-каналов не касается.
BleTransport createPlatformTransport() {
  if (!kIsWeb && Platform.isAndroid) {
    return AndroidBleTransport(
      connectionBridge: AndroidWatchConnectionBridge(),
      notificationPermissions: NotificationPermissions(),
    );
  }
  return MockBleTransport();
}
