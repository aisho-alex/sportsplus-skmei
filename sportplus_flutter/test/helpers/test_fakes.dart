import 'dart:async';

import 'package:sportplus/core/app_state_store.dart';
import 'package:sportplus/core/commands/watch_command.dart';
import 'package:sportplus/core/connection/watch_connection_bridge.dart';
import 'package:sportplus/core/models/models.dart';
import 'package:sportplus/core/notifications/android_notification_bridge.dart';
import 'package:sportplus/core/notifications/notification_settings_store.dart';
import 'package:sportplus/core/permissions/bluetooth_permissions.dart';
import 'package:sportplus/core/permissions/notification_permissions.dart';
import 'package:sportplus/core/protocol/push_messages.dart';
import 'package:sportplus/core/transport/ble_event.dart';
import 'package:sportplus/core/transport/ble_transport.dart';

/// Fake-мост уведомлений без platform-каналов.
class FakeNotificationBridge implements NotificationBridge {
  final _controller = StreamController<AndroidNotification>.broadcast();

  bool accessGranted = false;
  Object? accessError;
  int openSettingsCalls = 0;
  final syncedSettings = <NotificationSettings>[];

  /// Ответ [listNotificationApps]; тест может подставить свои приложения.
  List<NotificationAppInfo> notificationApps = const <NotificationAppInfo>[];
  Object? listAppsError;
  Completer<void>? listAppsGate;
  int listAppsCalls = 0;

  void emit(AndroidNotification notification) => _controller.add(notification);

  Future<void> close() => _controller.close();

  @override
  Stream<AndroidNotification> get notifications => _controller.stream;

  @override
  Future<bool> isNotificationAccessEnabled() async {
    final error = accessError;
    if (error != null) throw error;
    return accessGranted;
  }

  @override
  Future<void> openNotificationAccessSettings() async {
    openSettingsCalls++;
  }

  @override
  Future<List<NotificationAppInfo>> listNotificationApps() async {
    listAppsCalls++;
    final gate = listAppsGate;
    if (gate != null) await gate.future;
    final error = listAppsError;
    if (error != null) throw error;
    return List.of(notificationApps);
  }

  @override
  Future<void> syncSettings(NotificationSettings settings) async {
    syncedSettings.add(settings);
  }
}

class FakeWatchConnectionBridge implements WatchConnectionBridge {
  bool ignoringBatteryOptimizations = false;
  bool companionSupported = false;
  bool companionAssociated = false;
  bool associationResult = true;
  var requestIgnoreCalls = 0;
  final associatedDevices = <WatchDevice>[];

  @override
  Future<bool> isIgnoringBatteryOptimizations() async =>
      ignoringBatteryOptimizations;

  @override
  Future<void> requestIgnoreBatteryOptimizations() async {
    requestIgnoreCalls++;
    ignoringBatteryOptimizations = true;
  }

  @override
  Future<bool> isCompanionDeviceSupported() async => companionSupported;

  @override
  Future<bool> isCompanionDeviceAssociated() async => companionAssociated;

  @override
  Future<bool> associateCompanionDevice(WatchDevice device) async {
    associatedDevices.add(device);
    companionAssociated = associationResult;
    return associationResult;
  }
}

/// Fake-транспорт, записывающий отправленные уведомления и команды.
class FakeTransport implements BleTransport {
  final _events = StreamController<BleEvent>.broadcast();
  final sentNotifications = <PushNotification>[];
  final sentCommands = <WatchCommand>[];
  Object? sendError;
  Completer<void>? sendGate;
  Object? connectError;
  Completer<void>? connectGate;
  bool disposed = false;
  var startScanCalls = 0;
  var connectCalls = 0;

  static const device = WatchDevice(id: 'watch-1', name: 'SKMEI 1301');

  void emit(BleEvent event) => _events.add(event);

  @override
  Stream<BleEvent> get events => _events.stream;

  @override
  bool get isMock => true;

  @override
  Future<void> startScan() async {
    startScanCalls++;
  }

  @override
  Future<void> stopScan() async {}

  @override
  Future<void> connect(WatchDevice device) async {
    connectCalls++;
    final gate = connectGate;
    if (gate != null) await gate.future;
    final error = connectError;
    if (error != null) throw error;
    emit(WatchConnected(device));
  }

  @override
  Future<void> disconnect() async {
    emit(const WatchDisconnected());
  }

  @override
  Future<void> send(WatchCommand command) async {
    sentCommands.add(command);
    final gate = sendGate;
    if (gate != null) await gate.future;
    final error = sendError;
    if (error != null) throw error;
  }

  @override
  Future<void> sendNotification(PushNotification notification) async {
    final error = sendError;
    if (error != null) throw error;
    sentNotifications.add(notification);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// Fake-хранилище настроек уведомлений: управляемые задержка/ошибки и
/// запись всех сохранённых состояний.
class FakeNotificationSettingsStore implements NotificationSettingsStore {
  NotificationSettings? saved;
  Object? loadError;
  Object? saveError;
  Completer<void>? loadGate;
  var loadCalls = 0;
  var saveCalls = 0;
  final saves = <NotificationSettings>[];

  @override
  Future<NotificationSettings?> load() async {
    loadCalls++;
    // Снимок на момент запроса: так тест моделирует чтение, которое
    // началось до пользовательской записи и завершилось после неё.
    final snapshot = saved;
    final gate = loadGate;
    if (gate != null) await gate.future;
    final error = loadError;
    if (error != null) throw error;
    return snapshot;
  }

  @override
  Future<void> save(NotificationSettings settings) async {
    saveCalls++;
    final error = saveError;
    if (error != null) throw error;
    saved = settings;
    saves.add(settings);
  }
}

class FakeAppStateStore implements AppStateStore {
  AppStateSnapshot? saved;
  Object? loadError;
  Object? saveError;
  Completer<void>? loadGate;
  var loadCalls = 0;
  var saveCalls = 0;

  @override
  Future<AppStateSnapshot?> load() async {
    loadCalls++;
    final snapshot = saved;
    final gate = loadGate;
    if (gate != null) await gate.future;
    final error = loadError;
    if (error != null) throw error;
    return snapshot;
  }

  @override
  Future<void> save(AppStateSnapshot state) async {
    saveCalls++;
    final error = saveError;
    if (error != null) throw error;
    saved = AppStateSnapshot(
      lastDevice: state.lastDevice,
      log: List.of(state.log),
      activityHistory: List.of(state.activityHistory),
    );
  }
}

AndroidNotification systemNotification({
  int appId = PushAppId.telegram,
  String title = 'Чат',
  String text = 'Привет',
  bool dropped = false,
  String? dropReason,
  String? notificationKey,
  String? contentHash,
  String? dispatchStatus,
  String? error,
  String? filterReason,
}) {
  return AndroidNotification(
    appId: appId,
    title: title,
    text: text,
    packageName: 'org.telegram.messenger',
    postedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    dropped: dropped,
    dropReason: dropReason,
    notificationKey: notificationKey,
    contentHash: contentHash,
    dispatchStatus: dispatchStatus,
    error: error,
    filterReason: filterReason,
  );
}

/// Fake-шлюз разрешений: статусы задаются картой, запросы записываются.
///
/// Современный Android (API 31+) моделируется статусом
/// `Permission.bluetooth == denied`, legacy (API ≤ 30) — `granted`.
class FakePermissionsGateway implements BluetoothPermissionsGateway {
  FakePermissionsGateway({
    this.isAndroid = true,
    bool legacy = false,
    Map<Permission, PermissionStatus> statuses = const {},
  }) : statuses = {
         Permission.bluetooth: legacy
             ? PermissionStatus.granted
             : PermissionStatus.denied,
         ...statuses,
       };

  @override
  final bool isAndroid;
  final Map<Permission, PermissionStatus> statuses;
  final requested = <List<Permission>>[];
  var openSettingsCalls = 0;

  @override
  Future<PermissionStatus> check(Permission permission) async =>
      statuses[permission] ?? PermissionStatus.denied;

  @override
  Future<Map<Permission, PermissionStatus>> request(
    List<Permission> permissions,
  ) async {
    requested.add(List.of(permissions));
    return {
      for (final permission in permissions)
        permission: statuses[permission] ?? PermissionStatus.denied,
    };
  }

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }
}

/// Fake-шлюз разрешений звонков/SMS: статусы задаются картой, запросы
/// записываются. `isAndroid: true` по умолчанию, чтобы запросы реально
/// проходили через карту статусов.
class FakeNotificationPermissionsGateway
    implements NotificationPermissionsGateway {
  FakeNotificationPermissionsGateway({
    this.isAndroid = true,
    this.statuses = const {},
  });

  @override
  final bool isAndroid;
  final Map<Permission, PermissionStatus> statuses;
  final requested = <List<Permission>>[];
  var openSettingsCalls = 0;

  @override
  Future<PermissionStatus> check(Permission permission) async =>
      statuses[permission] ?? PermissionStatus.denied;

  @override
  Future<Map<Permission, PermissionStatus>> request(
    List<Permission> permissions,
  ) async {
    requested.add(List.of(permissions));
    return {
      for (final permission in permissions)
        permission: statuses[permission] ?? PermissionStatus.denied,
    };
  }

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }
}
