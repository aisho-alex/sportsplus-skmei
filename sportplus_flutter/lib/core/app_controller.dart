import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_state_store.dart';
import 'commands/watch_command.dart';
import 'connection/watch_connection_bridge.dart';
import 'models/models.dart';
import 'notifications/android_notification_bridge.dart';
import 'notifications/notification_settings_store.dart';
import 'permissions/bluetooth_permissions.dart';
import 'permissions/notification_permissions.dart';
import 'protocol/push_messages.dart';
import 'transport/ble_event.dart';
import 'transport/ble_transport.dart';

enum WatchLinkState {
  disconnected,
  scanning,
  connecting,
  reconnecting,
  connected,
}

typedef ReconnectTimerFactory =
    Timer Function(Duration delay, void Function() callback);

/// Поля [NotificationSettings], которые пользователь менял в текущем сеансе.
/// Нужны, чтобы завершившаяся позже загрузка не затёрла его изменения, но
/// при этом восстановила остальные сохранённые значения.
enum _NotificationField {
  enabled,
  incomingCalls,
  sms,
  messengers,
  otherApps,
  vibration,
  enabledAppIds,
  enabledOtherPackages,
}

/// Состояние приложения и единственная точка отправки команд в транспорт.
/// UI не обращается к BLE напрямую и не зависит от конкретной реализации.
class AppController extends ChangeNotifier {
  factory AppController({
    required BleTransport transport,
    DateTime Function()? clock,
    NotificationBridge? notificationBridge,
    BluetoothPermissions? bluetoothPermissions,
    NotificationPermissions? notificationPermissions,
    WatchConnectionBridge? watchConnectionBridge,
    NotificationSettingsStore? notificationSettingsStore,
    AppStateStore? appStateStore,
    Duration appStateSaveDelay = const Duration(milliseconds: 250),
    Duration statusRefreshInterval = const Duration(minutes: 5),
    ReconnectTimerFactory? statusRefreshTimerFactory,
  }) => AppController._(
    transport,
    clock ?? DateTime.now,
    notificationBridge,
    bluetoothPermissions ?? BluetoothPermissions(),
    notificationPermissions ?? NotificationPermissions(),
    watchConnectionBridge,
    notificationSettingsStore,
    appStateStore,
    appStateSaveDelay,
    statusRefreshInterval,
    statusRefreshTimerFactory,
  );

  AppController._(
    this._transport,
    this._clock,
    this._notificationBridge,
    this._permissions,
    this._notificationPermissions,
    this._watchConnectionBridge,
    this._settingsStore,
    this._appStateStore,
    this._appStateSaveDelay,
    this._statusRefreshInterval,
    ReconnectTimerFactory? statusRefreshTimerFactory,
  ) : _statusRefreshTimerFactory =
          statusRefreshTimerFactory ??
          ((delay, callback) => Timer(delay, callback));

  static const int _maxLogEntries = 300;

  final BleTransport _transport;
  final DateTime Function() _clock;
  final NotificationBridge? _notificationBridge;
  final BluetoothPermissions _permissions;
  final NotificationPermissions _notificationPermissions;
  final WatchConnectionBridge? _watchConnectionBridge;
  final NotificationSettingsStore? _settingsStore;
  final AppStateStore? _appStateStore;
  final Duration _appStateSaveDelay;
  final Duration _statusRefreshInterval;
  final ReconnectTimerFactory _statusRefreshTimerFactory;

  StreamSubscription<BleEvent>? _subscription;
  StreamSubscription<AndroidNotification>? _notificationSubscription;
  final List<WatchDevice> _devices = <WatchDevice>[];
  final List<WatchAlarm> _alarms = <WatchAlarm>[];
  final List<BleLogEntry> _log = <BleLogEntry>[];
  final List<ActivityDay> _activityHistory = <ActivityDay>[];

  WatchLinkState _linkState = WatchLinkState.disconnected;
  WatchDevice? _connectedDevice;
  WatchDevice? _lastDevice;
  WatchData? _data;
  DateTime? _lastTimeSync;
  NotificationSettings _notificationSettings =
      // Звонки/SMS по умолчанию выключены (см. NotificationSettings.initial):
      // до выдачи телефонных разрешений UI и маска часов не должны обещать
      // неработающее.
      const NotificationSettings.initial();
  String? _lastError;
  bool _initialized = false;
  bool _disposed = false;
  Future<void>? _initializationFuture;
  Future<void>? _settingsLoadFuture;
  Future<void>? _appStateLoadFuture;
  Future<void> _settingsWrite = Future<void>.value();
  Future<void> _nativeSettingsSync = Future<void>.value();
  Future<void> _appStateWrite = Future<void>.value();
  int _appStateSaveGeneration = 0;
  Timer? _appStateSaveTimer;
  Timer? _statusRefreshTimer;
  int _statusRefreshGeneration = 0;
  bool _statusRequestInFlight = false;
  bool _connectionChanged = false;
  bool _logClearedBeforeRestore = false;
  bool _historyChanged = false;
  bool _historyLoading = false;
  final Set<_NotificationField> _userChangedFields = <_NotificationField>{};
  bool? _notificationAccessGranted;
  bool _bluetoothSettingsRequired = false;
  bool _notificationPermissionsSettingsRequired = false;
  bool _batteryOptimizationRequired = false;
  bool _companionDeviceSupported = false;
  bool _companionDeviceAssociated = false;

  WatchLinkState get linkState => _linkState;
  WatchDevice? get connectedDevice => _connectedDevice;
  WatchDevice? get lastDevice => _lastDevice;
  List<WatchDevice> get discoveredDevices => List.unmodifiable(_devices);
  WatchData? get data => _data;
  DateTime? get lastTimeSync => _lastTimeSync;
  List<WatchAlarm> get alarms => List.unmodifiable(_alarms);
  List<ActivityDay> get activityHistory => List.unmodifiable(_activityHistory);
  bool get isActivityHistoryLoading => _historyLoading;
  NotificationSettings get notificationSettings => _notificationSettings;
  List<BleLogEntry> get log => List.unmodifiable(_log);
  String? get lastError => _lastError;
  bool get isConnected => _linkState == WatchLinkState.connected;
  bool get isScanning => _linkState == WatchLinkState.scanning;
  bool get isConnecting =>
      _linkState == WatchLinkState.connecting ||
      _linkState == WatchLinkState.reconnecting;
  bool get isMockTransport => _transport.isMock;

  /// Подключён ли источник системных уведомлений (Android-мост).
  bool get hasNotificationSource => _notificationBridge != null;

  /// Статус доступа к уведомлениям: `null` — ещё не проверялся.
  bool? get notificationAccessGranted => _notificationAccessGranted;

  /// `true`, если последний отказ в Bluetooth-разрешении можно исправить
  /// только в настройках приложения, см. [openBluetoothPermissionsSettings].
  bool get bluetoothSettingsRequired => _bluetoothSettingsRequired;

  /// `true`, если последний отказ в разрешениях звонков/SMS можно исправить
  /// только в настройках приложения, см. [openNotificationPermissionsSettings].
  bool get notificationPermissionsSettingsRequired =>
      _notificationPermissionsSettingsRequired;

  bool get batteryOptimizationRequired => _batteryOptimizationRequired;
  bool get companionDeviceSupported => _companionDeviceSupported;
  bool get companionDeviceAssociated => _companionDeviceAssociated;

  /// Запускает подписки, восстанавливает состояние и автоматически
  /// подключается к сохранённым часам.
  Future<void> initialize() {
    if (_initialized) return _initializationFuture ?? Future<void>.value();
    _initialized = true;
    _appStateLoadFuture = _restoreAppState();
    _settingsLoadFuture = _restoreNotificationSettings();
    _initializationFuture = Future.wait<void>(<Future<void>>[
      _appStateLoadFuture!,
      _settingsLoadFuture!,
    ]);
    _subscription = _transport.events.listen(_onEvent);
    unawaited(_appStateLoadFuture!.then((_) => _autoConnectLastDevice()));
    unawaited(
      _settingsLoadFuture!.then((_) => _queueNativeNotificationSettingsSync()),
    );
    final bridge = _notificationBridge;
    if (bridge != null) {
      _notificationSubscription = bridge.notifications.listen(
        (event) => unawaited(_onSystemNotification(event)),
        onError: (Object error) {
          _lastError = 'Ошибка источника уведомлений: $error';
          notifyListeners();
        },
      );
      unawaited(refreshNotificationAccess());
    }
    _appendLog(
      BleLogEntry(
        timestamp: _clock(),
        direction: LogDirection.system,
        message: _transport.isMock
            ? 'Демо-режим: используется mock-транспорт, '
                  'реальные часы не опрашиваются'
            : 'BLE-транспорт инициализирован',
        detail: _transport.isMock ? 'mock' : null,
      ),
    );
    unawaited(refreshBatteryOptimization());
    unawaited(refreshCompanionDevice());
    return _initializationFuture!;
  }

  Future<void> startScan() async {
    if (_linkState == WatchLinkState.connected ||
        _linkState == WatchLinkState.connecting) {
      return;
    }
    if (!await _ensurePermissions(
      _permissions.ensureScanPermissions,
      'поиск часов',
    )) {
      return;
    }
    _devices.clear();
    _lastError = null;
    _linkState = WatchLinkState.scanning;
    notifyListeners();
    try {
      await _transport.startScan();
    } catch (error) {
      _linkState = WatchLinkState.disconnected;
      _lastError = 'Не удалось запустить поиск: $error';
      notifyListeners();
    }
  }

  Future<void> stopScan() async {
    try {
      await _transport.stopScan();
    } catch (error) {
      _lastError = 'Не удалось остановить поиск: $error';
      notifyListeners();
    }
    if (_linkState == WatchLinkState.scanning) {
      _linkState = WatchLinkState.disconnected;
      notifyListeners();
    }
  }

  Future<void> connect(WatchDevice device) => _connect(device);

  Future<void> _connect(WatchDevice device) async {
    if (_linkState == WatchLinkState.connected) return;
    _connectionChanged = true;
    if (!await _ensurePermissions(
      _permissions.ensureConnectPermissions,
      'подключение к часам',
    )) {
      return;
    }
    _lastError = null;
    _linkState = WatchLinkState.connecting;
    _connectedDevice = device;
    notifyListeners();
    try {
      await _transport.connect(device);
    } catch (error) {
      _linkState = WatchLinkState.disconnected;
      _connectedDevice = null;
      _lastError = 'Не удалось подключиться: $error';
      notifyListeners();
    }
  }

  Future<void> _autoConnectLastDevice() async {
    final device = _lastDevice;
    if (device == null || _disposed || isConnected || isConnecting) return;
    await _connect(device);
  }

  Future<void> disconnect() async {
    _cancelStatusRefresh();
    _connectionChanged = true;
    if (_lastDevice != null) {
      _lastDevice = null;
      _queueAppStateSave(immediate: true);
    }
    if (_linkState == WatchLinkState.disconnected) {
      notifyListeners();
      return;
    }
    try {
      await _transport.disconnect();
      _connectedDevice = null;
      _data = null;
      _linkState = WatchLinkState.disconnected;
      notifyListeners();
    } catch (error) {
      _lastError = 'Не удалось отключиться: $error';
      notifyListeners();
    }
  }

  Future<bool> syncTime() async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    return _send(SyncTimeCommand(_clock()));
  }

  Future<bool> requestWatchStatus() async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    if (_statusRequestInFlight) return true;
    _statusRequestInFlight = true;
    try {
      return await _send(const RequestWatchStatusCommand());
    } finally {
      _statusRequestInFlight = false;
    }
  }

  void _scheduleStatusRefresh() {
    _cancelStatusRefresh();
    if (_disposed || !isConnected) return;
    final generation = _statusRefreshGeneration;
    _statusRefreshTimer = _statusRefreshTimerFactory(
      _statusRefreshInterval,
      () {
        if (_disposed ||
            !isConnected ||
            generation != _statusRefreshGeneration) {
          return;
        }
        _statusRefreshTimer = null;
        unawaited(_runScheduledStatusRefresh(generation));
      },
    );
  }

  Future<void> _runScheduledStatusRefresh(int generation) async {
    await requestWatchStatus();
    if (_disposed || !isConnected || generation != _statusRefreshGeneration) {
      return;
    }
    _scheduleStatusRefresh();
  }

  void _cancelStatusRefresh() {
    _statusRefreshGeneration++;
    _statusRefreshTimer?.cancel();
    _statusRefreshTimer = null;
  }

  Future<bool> requestActivityHistory() async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    if (_historyLoading) return false;
    _historyLoading = true;
    notifyListeners();
    try {
      return await _send(const RequestActivityHistoryCommand());
    } finally {
      _historyLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Добавляет будильник или обновляет существующий с тем же id
  /// (редактирование не создаёт дубликат в списке).
  Future<bool> saveAlarm(WatchAlarm alarm) async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    if (alarm.enabled && alarm.oneTimeAt?.isAfter(_clock()) == false) {
      _fail('Для однократного будильника выберите время в будущем');
      return false;
    }
    _upsertAlarm(alarm);
    _sortAlarms();
    notifyListeners();
    return _send(SetAlarmCommand(alarm));
  }

  Future<bool> setAlarmEnabled(WatchAlarm alarm, bool enabled) async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    final updated = alarm.copyWith(enabled: enabled);
    if (updated.enabled && updated.oneTimeAt?.isAfter(_clock()) == false) {
      _fail('Дата однократного будильника прошла — измените её');
      return false;
    }
    _upsertAlarm(updated);
    _sortAlarms();
    notifyListeners();
    return _send(SetAlarmCommand(updated));
  }

  /// Отключает будильник на часах. Протокол Sports+ не имеет команды
  /// удаления слота, поэтому будильник остаётся в списке выключенным —
  /// время и дни недели сохраняются, а слот может быть переиспользован
  /// при добавлении нового будильника.
  Future<bool> disableAlarm(WatchAlarm alarm) async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    _upsertAlarm(alarm.copyWith(enabled: false));
    _sortAlarms();
    notifyListeners();
    return _send(DeleteAlarmCommand(alarm.id));
  }

  /// Применяет настройки локально и отправляет их на часы.
  ///
  /// Изменение сохраняется сразу после локального применения, даже если
  /// транспорт не подтвердил команду: иначе выбор пользователя терялся бы
  /// при перезапуске. Ошибка записи не влияет на BLE — она попадает в
  /// [lastError] и журнал.
  Future<bool> updateNotificationSettings(NotificationSettings settings) async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    final changed = _changedFields(_notificationSettings, settings);
    if (changed.isNotEmpty) {
      _userChangedFields.addAll(changed);
      _notificationSettings = settings;
      notifyListeners();
      _queueSettingsSave();
      _queueNativeNotificationSettingsSync();
    }
    final sent = await _send(SetNotificationSettingsCommand(settings));
    // Дожидаемся записи, запущенной этим изменением (и предыдущих): так
    // последовательные переключения не могут завершиться в обратном порядке.
    await _settingsWrite;
    return sent;
  }

  /// Включает/выключает пересылку входящих звонков на часы.
  ///
  /// При включении сначала запрашиваются телефонные разрешения (phone +
  /// contacts); при отказе настройка не меняется, а [lastError] объясняет,
  /// что делать. При [NotificationPermissionsResult.requiresSettings] флаг
  /// [notificationPermissionsSettingsRequired] подсказывает UI путь в
  /// настройки приложения.
  Future<bool> setIncomingCallsEnabled(bool enabled) async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    if (enabled &&
        !await _ensureNotificationPermissions(
          _notificationPermissions.ensureCallPermissions,
          'входящих звонков',
        )) {
      return false;
    }
    return updateNotificationSettings(
      _notificationSettings.copyWith(incomingCalls: enabled),
    );
  }

  /// Включает/выключает пересылку входящих SMS на часы. Разрешения и
  /// обработка отказа — как в [setIncomingCallsEnabled].
  Future<bool> setSmsEnabled(bool enabled) async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    if (enabled &&
        !await _ensureNotificationPermissions(
          _notificationPermissions.ensureSmsPermissions,
          'входящих SMS',
        )) {
      return false;
    }
    return updateNotificationSettings(
      _notificationSettings.copyWith(sms: enabled),
    );
  }

  Future<bool> setNotificationAppEnabled(int appId, bool enabled) async {
    if (appId < 2 || appId > 16) {
      _fail('Некорректное приложение для уведомлений: $appId');
      return false;
    }
    final current = _notificationSettings;
    final selected = current.enabledAppIds == null
        ? <int>{
            for (var id = 2; id <= 16; id++)
              if (current.isAppEnabled(id)) id,
          }
        : Set<int>.of(current.enabledAppIds!);
    if (enabled) {
      selected.add(appId);
    } else {
      selected.remove(appId);
    }
    return updateNotificationSettings(
      current.copyWith(enabledAppIds: selected),
    );
  }

  /// Включает/выключает категорию «прочие приложения» (appId 16).
  ///
  /// Выбранные пакеты не стираются: повторное включение вернёт прежний
  /// allowlist и не потребует выбирать приложения заново. Если включён
  /// явный список приложений, appId 16 синхронизируется с ним.
  Future<bool> setOtherAppsEnabled(bool enabled) async {
    final current = _notificationSettings;
    final selected = current.enabledAppIds;
    final updatedAppIds = selected == null ? null : Set<int>.of(selected);
    if (updatedAppIds != null) {
      if (enabled) {
        updatedAppIds.add(16);
      } else {
        updatedAppIds.remove(16);
      }
    }
    return updateNotificationSettings(
      current.copyWith(otherApps: enabled, enabledAppIds: updatedAppIds),
    );
  }

  /// Включает/выключает одно «прочее» приложение по Android package name.
  ///
  /// Если сейчас действует старый режим «все прочие» (`null`), из
  /// [availablePackages] сначала материализуется явный набор, и изменение
  /// применяется к нему — иначе выключение одного пакета не имело бы
  /// эффекта. Категория appId 16 при этом включается.
  Future<bool> setOtherPackageEnabled(
    String packageName,
    bool enabled, {
    required Set<String> availablePackages,
  }) async {
    final current = _notificationSettings;
    final selected = current.enabledOtherPackages == null
        ? Set<String>.of(availablePackages)
        : Set<String>.of(current.enabledOtherPackages!);
    if (enabled) {
      selected.add(packageName);
    } else {
      selected.remove(packageName);
    }
    final appIds = current.enabledAppIds;
    return updateNotificationSettings(
      current.copyWith(
        otherApps: true,
        enabledAppIds: appIds == null ? null : ({...appIds}..add(16)),
        enabledOtherPackages: selected,
      ),
    );
  }

  /// Задаёт выбор всех (`null`) или ни одного (`{}`) «прочего» приложения.
  ///
  /// Категория appId 16 не меняется: родительский переключатель остаётся
  /// единственным способом полностью запретить доставку.
  Future<bool> setOtherPackagesSelection(Set<String>? selection) async {
    final current = _notificationSettings;
    return updateNotificationSettings(
      current.copyWith(
        enabledOtherPackages: selection,
        clearEnabledOtherPackages: selection == null,
      ),
    );
  }

  /// Диагностическая отправка уведомления с явно заданным [appId].
  ///
  /// В отличие от пути через Android NotificationListener
  /// (`_onSystemNotification`) этот метод не применяет фильтры категорий:
  /// ни мастер-выключатель, ни переключатели звонков/SMS/мессенджеров не
  /// проверяются. Это осознанный обходной путь для проверки, на какой
  /// appId часы реагируют. Кадр `0x4D` отправляется всегда, текстовые кадры —
  /// по режиму push из handshake; результат виден в журнале транспорта.
  ///
  /// Возвращает `false` без отправки, если часы не подключены или [appId]
  /// вне диапазона 0..16; причина попадает в [lastError].
  Future<bool> sendTestNotification(int appId) async {
    if (!isConnected) {
      _fail('Сначала подключите часы');
      return false;
    }
    if (appId < kPushMinAppId || appId > kPushMaxAppId) {
      _fail(
        'Некорректный appId: $appId '
        '(допустимо $kPushMinAppId..$kPushMaxAppId)',
      );
      return false;
    }
    try {
      await _transport.sendNotification(
        PushNotification(appId: appId, title: 'Sports+', body: 'Test'),
      );
      return true;
    } catch (error) {
      _fail('Тестовое уведомление (appId $appId) не доставлено: $error');
      return false;
    }
  }

  /// Перепроверяет, выдан ли приложению доступ к системным уведомлениям.
  Future<void> refreshNotificationAccess() async {
    final bridge = _notificationBridge;
    if (bridge == null) return;
    try {
      final granted = await bridge.isNotificationAccessEnabled();
      if (granted == _notificationAccessGranted) return;
      _notificationAccessGranted = granted;
      notifyListeners();
    } catch (error) {
      _fail('Не удалось проверить доступ к уведомлениям: $error');
    }
  }

  /// Открывает системный экран «Доступ к уведомлениям».
  Future<void> openNotificationAccessSettings() async {
    final bridge = _notificationBridge;
    if (bridge == null) return;
    try {
      await bridge.openNotificationAccessSettings();
    } catch (error) {
      _fail('Не удалось открыть настройки доступа к уведомлениям: $error');
    }
  }

  /// Приложения с launcher-активностью для выбора в «Прочих».
  ///
  /// Без Android-моста (десктоп и тесты) возвращается пустой список.
  /// Ошибки моста не перехватываются: UI показывает их вместе с действием
  /// повторной загрузки.
  Future<List<NotificationAppInfo>> listNotificationApps() async {
    final bridge = _notificationBridge;
    if (bridge == null) return const <NotificationAppInfo>[];
    return bridge.listNotificationApps();
  }

  /// Открывает системные настройки приложения — единственный путь выдать
  /// Bluetooth-разрешение после отказа «не спрашивать снова».
  Future<void> openBluetoothPermissionsSettings() async {
    try {
      await _permissions.openAppSettings();
    } catch (error) {
      _fail('Не удалось открыть настройки приложения: $error');
    }
  }

  /// Открывает системные настройки приложения — единственный путь выдать
  /// разрешения звонков/SMS после отказа «не спрашивать снова».
  Future<void> openNotificationPermissionsSettings() async {
    try {
      await _notificationPermissions.openAppSettings();
    } catch (error) {
      _fail('Не удалось открыть настройки приложения: $error');
    }
  }

  Future<void> refreshBatteryOptimization() async {
    final bridge = _watchConnectionBridge;
    if (bridge == null) return;
    try {
      final ignored = await bridge.isIgnoringBatteryOptimizations();
      if (_disposed) return;
      _batteryOptimizationRequired = !ignored;
      notifyListeners();
    } catch (error) {
      debugPrint('Не удалось проверить оптимизацию батареи: $error');
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    final bridge = _watchConnectionBridge;
    if (bridge == null) return;
    try {
      await bridge.requestIgnoreBatteryOptimizations();
      await refreshBatteryOptimization();
    } catch (error) {
      _fail('Не удалось открыть настройки работы в фоне: $error');
    }
  }

  Future<void> refreshCompanionDevice() async {
    final bridge = _watchConnectionBridge;
    if (bridge == null) return;
    try {
      final supported = await bridge.isCompanionDeviceSupported();
      final associated =
          supported && await bridge.isCompanionDeviceAssociated();
      if (_disposed) return;
      _companionDeviceSupported = supported;
      _companionDeviceAssociated = associated;
      notifyListeners();
    } catch (error) {
      debugPrint('Не удалось проверить системное сопровождение: $error');
    }
  }

  Future<void> associateCompanionDevice() async {
    final bridge = _watchConnectionBridge;
    final device = _connectedDevice ?? _lastDevice;
    if (bridge == null || device == null) return;
    try {
      final associated = await bridge.associateCompanionDevice(device);
      if (_disposed) return;
      _companionDeviceAssociated = associated;
      notifyListeners();
    } catch (error) {
      _fail('Не удалось включить системное сопровождение: $error');
    }
  }

  /// Проверяет/запрашивает Bluetooth-разрешения до смены состояния.
  ///
  /// При отказе состояние не меняется и транспорт не вызывается: ошибка
  /// попадает в [lastError], а [bluetoothSettingsRequired] подсказывает UI,
  /// что поможет только экран настроек. Повторных запросов при уже выданных
  /// разрешениях нет — система возвращает granted без диалога.
  Future<bool> _ensurePermissions(
    Future<BluetoothPermissionsResult> Function() ensure,
    String action,
  ) async {
    final result = await ensure();
    if (result.isGranted) {
      _bluetoothSettingsRequired = false;
      return true;
    }
    _bluetoothSettingsRequired = result.requiresSettings;
    _fail(
      result.requiresSettings
          ? 'Нет разрешения Bluetooth: $action невозможен. '
                'Выдайте разрешение в настройках приложения.'
          : 'Нет разрешения Bluetooth: $action невозможен. '
                'Разрешите доступ и повторите.',
    );
    return false;
  }

  /// Проверяет/запрашивает разрешения источника уведомлений (звонки/SMS)
  /// до включения тумблера.
  ///
  /// При отказе настройка не меняется и на часы ничего не уходит: ошибка
  /// попадает в [lastError], а [notificationPermissionsSettingsRequired]
  /// подсказывает UI, что поможет только экран настроек приложения.
  Future<bool> _ensureNotificationPermissions(
    Future<NotificationPermissionsResult> Function() ensure,
    String source,
  ) async {
    final result = await ensure();
    if (result.isGranted) {
      _notificationPermissionsSettingsRequired = false;
      return true;
    }
    _notificationPermissionsSettingsRequired = result.requiresSettings;
    _fail(
      result.requiresSettings
          ? 'Нет разрешений для $source. Выдайте их в настройках приложения.'
          : 'Нет разрешений для $source. Разрешите доступ и повторите.',
    );
    return false;
  }

  void _queueNativeNotificationSettingsSync() {
    final bridge = _notificationBridge;
    if (bridge == null) return;
    final settings = _notificationSettings;
    _nativeSettingsSync = _nativeSettingsSync.then((_) async {
      try {
        await bridge.syncSettings(settings);
      } catch (error) {
        debugPrint('Не удалось синхронизировать настройки уведомлений: $error');
      }
    });
  }

  Future<void> _onSystemNotification(AndroidNotification event) async {
    if (event.dropped) {
      _appendLog(
        BleLogEntry(
          timestamp: _clock(),
          direction: LogDirection.system,
          message:
              'Уведомление ${event.packageName} отброшено мостом '
              '(${event.dropReason ?? 'без причины'})',
          detail: _notificationDiagnostic(event),
        ),
      );
      notifyListeners();
      return;
    }
    switch (event.dispatchStatus) {
      case 'filtered':
        _appendLog(
          BleLogEntry(
            timestamp: _clock(),
            direction: LogDirection.system,
            message:
                'Уведомление ${event.packageName} пропущено: '
                '${_filterReasonText(event.filterReason)}',
            detail: _notificationDiagnostic(event),
          ),
        );
        notifyListeners();
      case 'sent':
        _appendLog(
          BleLogEntry(
            timestamp: _clock(),
            direction: LogDirection.system,
            message: 'Уведомление ${event.packageName} отправлено на часы',
            detail: _notificationDiagnostic(event),
          ),
        );
        notifyListeners();
      case 'error':
        _fail(
          'Уведомление ${event.packageName} не доставлено: '
          '${event.error ?? 'неизвестная ошибка'}',
        );
    }
  }

  String _filterReasonText(String? reason) => switch (reason) {
    'category' => 'категория выключена',
    'package' => 'приложение не выбрано',
    // Старые нативные события не передавали причину: не приписываем им
    // конкретную категорию или пакет.
    _ => 'доставка запрещена настройками',
  };

  String _notificationDiagnostic(AndroidNotification event) => <String>[
    'appId ${event.appId}',
    if (event.notificationKey != null) 'key ${event.notificationKey}',
    if (event.contentHash != null) 'hash ${event.contentHash}',
    if (event.dispatchStatus != null) 'status ${event.dispatchStatus}',
    if (event.filterReason != null) 'filterReason ${event.filterReason}',
    if (event.error != null) 'error ${event.error}',
    'posted ${event.postedAt.toIso8601String()}',
  ].join('; ');

  /// Восстанавливает настройки из хранилища, не затирая изменения, которые
  /// пользователь успел сделать за время загрузки.
  Future<void> _restoreNotificationSettings() async {
    final store = _settingsStore;
    if (store == null) return;
    try {
      final loaded = await store.load();
      if (_disposed || loaded == null) return;

      if (_userChangedFields.isEmpty) {
        if (loaded == _notificationSettings) return;
        _notificationSettings = loaded;
        notifyListeners();
        return;
      }

      // Пользователь уже что-то переключил: его поля оставляем, остальные
      // берём из сохранённой записи. Результат отличается от того, что
      // успело записаться при переключении, поэтому сохраняем его — иначе
      // при следующем запуске потерялись бы поля, которых пользователь не
      // касался.
      final merged = _mergeLoadedSettings(loaded);
      if (merged == _notificationSettings) return;
      _notificationSettings = merged;
      notifyListeners();
      _queueSettingsSave();
      await _settingsWrite;
    } catch (error) {
      if (_disposed) return;
      // Загрузка не должна мешать работе: остаёмся на стартовых значениях,
      // но ничего не пишем поверх повреждённых/недоступных данных.
      debugPrint('Не удалось загрузить настройки уведомлений: $error');
    }
  }

  NotificationSettings _mergeLoadedSettings(NotificationSettings loaded) {
    final current = _notificationSettings;
    final keepAppIds = _userChangedFields.contains(
      _NotificationField.enabledAppIds,
    );
    final keepOtherPackages = _userChangedFields.contains(
      _NotificationField.enabledOtherPackages,
    );
    return loaded.copyWith(
      enabled: _userChangedFields.contains(_NotificationField.enabled)
          ? current.enabled
          : null,
      incomingCalls:
          _userChangedFields.contains(_NotificationField.incomingCalls)
          ? current.incomingCalls
          : null,
      sms: _userChangedFields.contains(_NotificationField.sms)
          ? current.sms
          : null,
      messengers: _userChangedFields.contains(_NotificationField.messengers)
          ? current.messengers
          : null,
      otherApps: _userChangedFields.contains(_NotificationField.otherApps)
          ? current.otherApps
          : null,
      vibration: _userChangedFields.contains(_NotificationField.vibration)
          ? current.vibration
          : null,
      enabledAppIds: keepAppIds ? current.enabledAppIds : null,
      clearEnabledAppIds: keepAppIds && current.enabledAppIds == null,
      enabledOtherPackages: keepOtherPackages
          ? current.enabledOtherPackages
          : null,
      clearEnabledOtherPackages:
          keepOtherPackages && current.enabledOtherPackages == null,
    );
  }

  static Set<_NotificationField> _changedFields(
    NotificationSettings before,
    NotificationSettings after,
  ) {
    return <_NotificationField>{
      if (before.enabled != after.enabled) _NotificationField.enabled,
      if (before.incomingCalls != after.incomingCalls)
        _NotificationField.incomingCalls,
      if (before.sms != after.sms) _NotificationField.sms,
      if (before.messengers != after.messengers) _NotificationField.messengers,
      if (before.otherApps != after.otherApps) _NotificationField.otherApps,
      if (before.vibration != after.vibration) _NotificationField.vibration,
      if (!setEquals(before.enabledAppIds, after.enabledAppIds))
        _NotificationField.enabledAppIds,
      if (!setEquals(before.enabledOtherPackages, after.enabledOtherPackages))
        _NotificationField.enabledOtherPackages,
    };
  }

  /// Ставит запись в очередь. Очередь читает актуальное состояние в момент
  /// выполнения, поэтому два быстрых переключения не перезапишут друг друга
  /// в обратном порядке.
  void _queueSettingsSave() {
    final store = _settingsStore;
    if (store == null) return;
    _settingsWrite = _settingsWrite.then((_) => _saveSettings(store));
  }

  Future<void> _saveSettings(NotificationSettingsStore store) async {
    try {
      await store.save(_notificationSettings);
    } catch (error) {
      debugPrint('Не удалось сохранить настройки уведомлений: $error');
      if (_disposed) return;
      const message =
          'Настройки уведомлений не сохранены — после перезапуска они '
          'сбросятся. ';
      final previous = _lastError;
      _lastError = previous == null
          ? '$message$error'
          : '$previous $message$error';
      notifyListeners();
    }
  }

  Future<void> _restoreAppState() async {
    final store = _appStateStore;
    if (store == null) return;
    try {
      final loaded = await store.load();
      if (_disposed || loaded == null) return;
      if (!_connectionChanged) {
        _lastDevice = loaded.lastDevice;
      }
      if (!_logClearedBeforeRestore && loaded.log.isNotEmpty) {
        _log.addAll(loaded.log);
        _trimLog();
      }
      if (!_historyChanged) {
        _activityHistory
          ..clear()
          ..addAll(loaded.activityHistory);
      }
      notifyListeners();
    } catch (error) {
      if (_disposed) return;
      debugPrint('Не удалось восстановить состояние приложения: $error');
    }
  }

  void _queueAppStateSave({bool immediate = false}) {
    final store = _appStateStore;
    if (store == null) return;
    final generation = ++_appStateSaveGeneration;
    _appStateSaveTimer?.cancel();
    _appStateSaveTimer = null;
    if (immediate) {
      _scheduleAppStateSave(store);
      return;
    }
    _appStateSaveTimer = Timer(_appStateSaveDelay, () {
      _appStateSaveTimer = null;
      if (generation == _appStateSaveGeneration) {
        _scheduleAppStateSave(store);
      }
    });
  }

  void _scheduleAppStateSave(AppStateStore store) {
    _appStateWrite = _appStateWrite.then((_) async {
      await _appStateLoadFuture;
      await _saveAppState(store);
    });
  }

  Future<void> _saveAppState(AppStateStore store) async {
    try {
      await store.save(
        AppStateSnapshot(
          lastDevice: _lastDevice,
          log: List.of(_log),
          activityHistory: List.of(_activityHistory),
        ),
      );
    } catch (error) {
      debugPrint('Не удалось сохранить состояние приложения: $error');
      if (_disposed) return;
      const message =
          'Подключение и журнал не сохранены — после перезапуска последние '
          'изменения могут быть потеряны. ';
      final previous = _lastError;
      _lastError = previous == null
          ? '$message$error'
          : '$previous $message$error';
      notifyListeners();
    }
  }

  void clearLog() {
    _logClearedBeforeRestore = true;
    _log.clear();
    _queueAppStateSave(immediate: true);
    notifyListeners();
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    _bluetoothSettingsRequired = false;
    _notificationPermissionsSettingsRequired = false;
    notifyListeners();
  }

  Future<bool> _send(WatchCommand command) async {
    try {
      await _transport.send(command);
      return true;
    } catch (error) {
      _fail('Не удалось отправить команду: $error');
      return false;
    }
  }

  void _fail(String message) {
    debugPrint(message);
    _lastError = message;
    notifyListeners();
  }

  void _onEvent(BleEvent event) {
    switch (event) {
      case ScanStateChanged(:final isScanning):
        if (!isScanning && _linkState == WatchLinkState.scanning) {
          _linkState = WatchLinkState.disconnected;
        }
        notifyListeners();
      case DeviceFound(:final device):
        final index = _devices.indexWhere((item) => item.id == device.id);
        if (index >= 0) {
          _devices[index] = device;
        } else {
          _devices.add(device);
        }
        notifyListeners();
      case WatchConnected(:final device):
        _connectionChanged = true;
        _connectedDevice = device;
        _lastDevice = device;
        _linkState = WatchLinkState.connected;
        _lastError = null;
        _queueAppStateSave(immediate: true);
        _scheduleStatusRefresh();
        unawaited(refreshCompanionDevice());
        notifyListeners();
      case WatchDisconnected(:final reconnectScheduled, :final reason):
        _cancelStatusRefresh();
        _connectedDevice = null;
        _data = null;
        _linkState = reconnectScheduled
            ? WatchLinkState.reconnecting
            : WatchLinkState.disconnected;
        _appendLog(
          BleLogEntry(
            timestamp: _clock(),
            direction: LogDirection.system,
            message: reconnectScheduled
                ? 'Связь с часами разорвана; выполняется переподключение'
                : 'Часы отключены',
            detail: reason,
          ),
        );
        notifyListeners();
      case WatchDataUpdated(:final data):
        _data = data;
        notifyListeners();
      case ActivityHistoryReceived(:final days):
        _historyChanged = true;
        _activityHistory
          ..clear()
          ..addAll(days)
          ..sort((a, b) => a.date.compareTo(b.date));
        _queueAppStateSave(immediate: true);
        notifyListeners();
      case WatchAlarmsReceived(:final alarms):
        _alarms
          ..clear()
          ..addAll(alarms);
        _sortAlarms();
        notifyListeners();
      case CommandCompleted(:final command, :final success, :final message):
        if (success && command is SyncTimeCommand) {
          _lastTimeSync = command.time;
        }
        if (!success) {
          _lastError = message ?? 'Часы не подтвердили команду';
        }
        notifyListeners();
      case LogEntryAdded(:final entry):
        _appendLog(entry);
        notifyListeners();
      case TransportError(:final message):
        _lastError = message;
        notifyListeners();
    }
  }

  void _appendLog(BleLogEntry entry) {
    _log.insert(0, entry);
    _trimLog();
    _queueAppStateSave();
  }

  void _trimLog() {
    if (_log.length > _maxLogEntries) {
      _log.removeRange(_maxLogEntries, _log.length);
    }
  }

  void _upsertAlarm(WatchAlarm alarm) {
    final index = _alarms.indexWhere((item) => item.id == alarm.id);
    if (index >= 0) {
      _alarms[index] = alarm;
    } else {
      _alarms.add(alarm);
    }
  }

  void _sortAlarms() {
    _alarms.sort((a, b) {
      final byHour = a.hour.compareTo(b.hour);
      return byHour != 0 ? byHour : a.minute.compareTo(b.minute);
    });
  }

  @override
  void dispose() {
    _queueAppStateSave(immediate: true);
    _disposed = true;
    _cancelStatusRefresh();
    _subscription?.cancel();
    _notificationSubscription?.cancel();
    unawaited(_transport.dispose());
    super.dispose();
  }
}
