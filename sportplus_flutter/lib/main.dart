import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/app_controller.dart';
import 'core/app_state_store.dart';
import 'core/connection/watch_connection_bridge.dart';
import 'core/notifications/android_notification_bridge.dart';
import 'core/notifications/notification_settings_store.dart';
import 'core/transport/transport_factory.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // В тестах и на других платформах platform-каналов нет, поэтому мост
  // уведомлений создаётся только на Android.
  final isAndroid = !kIsWeb && Platform.isAndroid;
  final controller = AppController(
    transport: createPlatformTransport(),
    notificationBridge: isAndroid ? AndroidNotificationBridge() : null,
    watchConnectionBridge: isAndroid ? AndroidWatchConnectionBridge() : null,
    notificationSettingsStore: SharedPreferencesNotificationSettingsStore(),
    appStateStore: SharedPreferencesAppStateStore(),
  )..initialize();
  runApp(SportPlusApp(controller: controller));
}
