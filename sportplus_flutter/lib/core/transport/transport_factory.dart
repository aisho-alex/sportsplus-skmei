import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import '../connection/watch_connection_bridge.dart';
import '../permissions/notification_permissions.dart';
import 'android_ble_transport.dart';
import 'ble_transport.dart';
import 'mock_ble_transport.dart';

/// Выбирает транспорт по платформе: реальный BLE (`flutter_blue_plus`)
/// только на Android; на Linux и остальных платформах — mock, чтобы UI
/// оставался работоспособным для разработки.
///
/// Android-реализации foreground-сервиса (`AndroidWatchConnectionBridge`)
/// и runtime-разрешений (`NotificationPermissions`) создаются только здесь:
/// mock-транспорт и десктоп platform-каналов не касаются.
BleTransport createPlatformTransport() {
  if (!kIsWeb && Platform.isAndroid) {
    return AndroidBleTransport(
      connectionBridge: AndroidWatchConnectionBridge(),
      notificationPermissions: NotificationPermissions(),
    );
  }
  return MockBleTransport();
}
