# Sports+ — Skmei Watch App (1301 / XWatch) for Android

**[Русская версия → README.md](README.md) | [中文版 → README.zh.md](README.zh.md)**

Flutter app with a Russian-language UI for **Skmei** smart watches compatible
with the **Sports+** protocol. Verified on **Skmei 1301**, which shows up as
**XWatch** during BLE scanning. An open-source alternative to the proprietary
Sports+ / Wearfit apps: no cloud, no account, no ads — the watch connects to
your phone directly over Bluetooth LE.

Current version: **1.1.4+6**.

## Supported watches

- **Skmei 1301 / XWatch** — full support, verified on a real device;
- other Skmei models and similar Sports+ protocol watches with the `FFF0` BLE
  service (write to `FFF6`, notify on `FFF7`) — core features should work,
  please report your results in issues.

## Features

- BLE scanning, watch selection, connect and disconnect;
- automatic connection to saved watches on startup and reconnection after
  unexpected link loss;
- time synchronization;
- current steps, calories, distance and heart rate when the watch reports
  them; metrics are requested after connection and every 5 minutes;
- 15 days of steps and calories history with 7/15-day charts and exact daily
  values;
- adding, editing, enabling and disabling alarms in the three watch slots;
- notification settings and forwarding of calls, SMS and system notifications;
- diagnostic notification frames and a BLE exchange log;
- foreground service keeping the connection alive after the Activity is
  minimized.

The last loaded history, notification settings, last watch and up to 300 log
entries are stored locally via `SharedPreferences`. A burst of log events is
coalesced into a single deferred save; connection, history and log clearing
are saved immediately.

## Requirements

- Flutter stable with Dart 3.12 support;
- Android SDK 37 and JDK 17 for building;
- a phone with Android 7.0 (API 24) or newer;
- a watch with BLE service `FFF0`, write to `FFF6` and notify on `FFF7`.

The real BLE transport is used on Android only. `MockBleTransport` remains in
the project for unit and widget tests without a watch.

## Run and build

```bash
cd sportplus_flutter
flutter pub get
flutter run -d <android-device>
```

Builds:

```bash
flutter build apk --debug
flutter build apk --release
```

Outputs are placed in `build/app/outputs/flutter-apk/`.

## Android permissions

The app requests permissions only for the corresponding actions:

- "Nearby devices" — finding and connecting to the watch on Android 12+;
- location — BLE scanning on older Android versions;
- notification access — forwarding system notifications;
- phone, call log and contacts — incoming calls and contact names;
- SMS — forwarding incoming messages;
- notifications on Android 13+ — foreground service status;
- battery optimization exemption — via the "Allow background work" button when
  Android or a vendor skin suspends the BLE process.

If a permission is permanently denied, the app shows a shortcut to system
settings. With `messagePush=true`, event `0x4D` and text frames are sent.
Skmei 1301 returns a zeroed echo to the configuration query that does not
describe firmware capabilities, so a proven text compatibility mode is used
for it. With a reliable `messagePush=false` or no response, only the
sound/vibration event `0x4D` is sent.

## Background operation

After connection, `WatchConnectionService` starts with the `connectedDevice`
type, and the Flutter engine is kept in `FlutterEngineCache`. On link loss,
reconnection attempts run at 1, 2, 4, 8, 16 and then every 30 seconds. An
explicit disconnect stops the cycle and the foreground service.

Force-stopping the process ends the active BLE connection, but the saved
history, settings and last device are restored on the next launch. Connection
is re-established automatically without a new scan; temporary errors use the
same retry schedule. An explicit disconnect stops the automatic cycle.

A temporary link loss is shown as a "Reconnecting…" status and written to the
log, but does not queue SnackBars: no user action is needed. If the system
restricts background work, the connection card offers to open the system
battery optimization exemption request. On some skins, including TECNO Hiber,
a vendor-specific autostart or power-saving setting may also be required; a
foreground service alone does not override such freezing.

Right after connection, battery level, the current activity summary and alarms
are requested. While connected, state refreshes every 5 minutes. The full
15-day history is refreshed with a button on the "History" screen. The Android
write error `GATT_ERROR 133` is treated as link loss and triggers the regular
reconnection flow. A zeroed battery response from Skmei 1301 is an echo
without a measurement and is logged as "battery not provided" rather than
`0 %`.

## Checks

```bash
dart analyze
flutter test
```

The suite covers the protocol, the controller, permissions, history, charts,
notifications, state persistence, background operation and auto-reconnection.

## Structure

```text
lib/
  core/
    models/         # activity, devices, alarms, settings
    protocol/       # Sports+ frames, commands, parser, history assembly
    transport/      # Android BLE and a mock for tests
    notifications/  # Android system notifications
    permissions/    # runtime permissions
    app_controller.dart
  ui/
    pages/          # Overview, History, Alarms, Notifications, Log
    widgets/        # cards, charts, metrics and dialogs
android/            # native services, calls, SMS and the manifest
test/               # unit and widget tests
```

For BLE diagnostics from a computer, use
[`pc_ble`](../pc_ble/README.en.md).

## FAQ

**How do I connect a Skmei watch to my phone?**
Turn on Bluetooth, open the app, grant the "Nearby devices" permission and
pick your watch (usually shown as XWatch) in the scan list. The app then
connects to it automatically.

**Can it replace Wearfit / Sports+?**
Yes, for supported models it replaces the proprietary app: time sync, steps,
calories and 15-day history, alarms, call and message notifications — with no
registration and no data sent to the cloud.

**Which watches are known to work?**
Verified on Skmei 1301 (XWatch). Other Skmei watches with the `FFF0` BLE
service use the same Sports+ protocol and should work with the core features.

Keywords: Skmei watch app, Skmei 1301, XWatch, Wearfit, Sports+, connect Skmei
smart watch to phone, Skmei smart watch app for Android.
