import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import '../permissions/notification_permissions.dart';
import 'android_ble_transport.dart';
import 'ble_transport.dart';
import 'mock_ble_transport.dart';

BleTransport createPlatformTransport() {
  if (!kIsWeb && Platform.isAndroid) {
    return AndroidBleTransport(
      notificationPermissions: NotificationPermissions(),
    );
  }
  return MockBleTransport();
}
