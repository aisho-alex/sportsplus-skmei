# Sports+ — Skmei Watch App (1301 / XWatch) for Android

**[Русская версия → README.md](README.md) | [中文版 → README.zh.md](README.zh.md)**

Flutter app with a Russian-language UI for **Skmei** smart watches compatible
with the **Sports+** protocol. Verified on **Skmei 1301**, which shows up as
**XWatch** during BLE scanning. An open-source alternative to the proprietary
Sports+ / Wearfit apps: no cloud, no account, no ads — the watch connects to
your phone directly over Bluetooth LE.

Current version: **1.1.9+11**.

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
- adding, editing, enabling and disabling alarms in the three watch slots,
  including one-time alarms on a selected date with automatic cleanup;
- per-category and per-app notification settings, including a selectable list of
  specific "other" apps; on Skmei 1301, Telegram, MAX and other apps use the
  working WeChat channel; calls, SMS and system notifications are supported;
- diagnostic notification frames and a BLE exchange log;
- foreground service keeping the connection alive after the Activity is
  minimized.

For a one-time alarm, the watch receives the weekday of the selected date and
Android schedules slot cleanup with `AlarmManager`. The schedule survives phone
reboots; if the watch is unavailable, cleanup runs at the next connection.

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

## CI/CD and GitHub Releases

The [.github/workflows/android-apk.yml](../.github/workflows/android-apk.yml)
workflow analyzes the code, runs tests and builds `SportsPlus.apk` for pull
requests, changes to `main` and manual runs via **Actions → Android APK**. The
APK is retained as a workflow artifact for 14 days.

Before the first tagged release, add four repository secrets under **Settings →
Secrets and variables → Actions**:

- `ANDROID_KEYSTORE_BASE64` — the keystore encoded in Base64
  (`base64 -w 0 keystore.jks`);
- `ANDROID_KEYSTORE_PASSWORD` — the keystore password;
- `ANDROID_KEY_ALIAS` — the key alias;
- `ANDROID_KEY_PASSWORD` — the key password.

Keep the original keystore and passwords safe: the same signature is required
to update the app on a phone. Builds without a tag use the debug signature;
a tagged release is not published unless all four secrets are configured.

Update `version` in `pubspec.yaml`, then create and push a tag prefixed with `v`:

```bash
git tag v1.1.5
git push origin v1.1.5
```

The workflow will attach `SportsPlus.apk` to the corresponding GitHub Release.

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

`WatchConnectionService` is a native foreground service of type
`connectedDevice` and the sole owner of `BluetoothGatt`. It performs FFF0
discovery, subscribes to FFF7, completes the time-sync/configuration handshake,
serializes every write and reconnects with Android autoConnect. The MAC address
and auto-connect opt-in are stored natively. After process reclaim,
`START_STICKY` recreates the actual GATT client without an Activity or Flutter
engine. An explicit disconnect stops both the service and autoConnect.

Flutter uses the native backend for scanning and commands while the existing
Dart codec parses watch responses. Closing an Activity only detaches the UI;
reopening it restores the current state snapshot without dropping GATT.

Calls, SMS and system notifications are filtered and sent by a native dispatcher
through the same GATT queue. Flutter receives delivery diagnostics only. The
selected "other" apps are stored natively and checked by package name before
BLE delivery, so the filter still works after the UI is minimized or the Flutter
process is restarted. The list is limited to apps with a launcher activity;
previously selected packages are preserved. A link loss cancels the remaining
frames of a message; old notifications are not queued for later delivery.

On Android 12+, "Improve background connection" opens the system Companion
Device association. On Android 13+, the app also observes watch presence so the
system can wake the connection when the watch appears. Saved connections are
restored after reboot and package updates as well. Open the app once after
installing this version to migrate the last device and settings into native
storage.

Force Stop requires a manual launch, as intended by Android. Some skins,
including TECNO Hiber, may additionally require vendor autostart or background
permission; the service cannot override a full user or OEM restriction. The
connection card still offers the battery optimization exemption request.

Right after connection, battery level, the current activity summary and alarms
are requested. While the Flutter UI is running, state refreshes every 5 minutes.
The full 15-day history is refreshed with a button on the "History" screen. A
zeroed battery response from Skmei 1301 is an echo without a measurement and is
logged as "battery not provided" rather than `0 %`.

## Checks

```bash
dart analyze
flutter test
(cd android && ./gradlew :app:testDebugUnitTest)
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
