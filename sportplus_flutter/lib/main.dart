import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/app_controller.dart';
import 'core/app_state_store.dart';
import 'core/notifications/android_notification_bridge.dart';
import 'core/notifications/notification_settings_store.dart';
import 'core/transport/transport_factory.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Android-мост уведомлений подключаем только на Android: на Linux и в
  // тестах platform-каналов нет, и создание моста привело бы к
  // MissingPluginException.
  final isAndroid = !kIsWeb && Platform.isAndroid;
  final controller = AppController(
    transport: createPlatformTransport(),
    notificationBridge: isAndroid ? AndroidNotificationBridge() : null,
    notificationSettingsStore: SharedPreferencesNotificationSettingsStore(),
    appStateStore: SharedPreferencesAppStateStore(),
  )..initialize();
  runApp(SportPlusApp(controller: controller));
}
