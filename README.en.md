# Skmei Smart Watch App — Sports+ (XWatch, Skmei 1301) for Android and PC

**[Русская версия → README.md](README.md) | [中文版 → README.zh.md](README.zh.md)**

**An open-source alternative to the proprietary Sports+ / Wearfit app for Skmei
smart watches.** A Flutter-based Android app (Russian UI) and a diagnostic
Linux CLI that talk directly over Bluetooth LE (BLE) to **Skmei 1301 (XWatch)**
and other Skmei watches using the Sports+ protocol (BLE service `FFF0`).

If you are looking for a Skmei watch app — how to connect a Skmei watch to your
phone, sync steps and calories, set an alarm on the watch, or get notifications
on your Skmei — this project does it all without third-party clouds or account
registration.

The project contains two standalone tools:

- **`sportplus_flutter/`** — Android app with a Russian-language UI;
- **`pc_ble/`** — diagnostic CLI utility for Linux written in Python.

## Supported watches

- **Skmei 1301 / XWatch** — verified on a real device;
- other Skmei smart watches and clones compatible with the **Sports+** protocol
  (Wearfit / Sports+ apps): devices exposing the `FFF0` BLE service with write
  characteristic `FFF6` and notify characteristic `FFF7`, often advertising as
  **XWatch** when scanned.

## Android app

Key features:

- scanning, connecting and automatic reconnection to the watch;
- time sync and current activity readout;
- 15 days of steps and calories history, 7/15-day charts;
- management of three alarm slots, including one-time alarms on a selected date;
- forwarding calls, SMS and system notifications to the watch with per-app
  selection, including specific apps in "Other"; Telegram, MAX and other apps
  use the WeChat compatibility channel on Skmei 1301;
- local persistence of history, settings, last device and BLE log;
- foreground service keeping the connection alive when the app is minimized.

Requires Flutter stable, Android SDK and JDK 17. Minimum phone version is
Android 7.0 (API 24).

```bash
cd sportplus_flutter
flutter pub get
flutter run
```

Release build:

```bash
flutter build apk --release
```

The output file appears at
`sportplus_flutter/build/app/outputs/flutter-apk/app-release.apk`. The `build/`
directory and APK files are not committed to Git.

Checks:

```bash
dart analyze
flutter test
```

Details: [Android app README](sportplus_flutter/README.en.md).

## PC diagnostic utility

The utility runs on Linux with BlueZ and Python 3.10+. It can scan BLE, read
GATT, subscribe to notifications, send Sports+ commands and save reports in
JSON, TXT and JSONL formats.

```bash
cd pc_ble
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
chmod +x sportsplus-ble

# Find devices
./sportsplus-ble scan --duration 15

# Read GATT of the selected device
./sportsplus-ble inspect --name XWatch

# Verify a frame without connecting or sending
./sportsplus-ble send battery --address AA:BB:CC:DD:EE:FF --dry-run
```

The `send` and `write` commands can change the watch state. Use them only with
your own device and verify the frame with `--dry-run` first.

Details: [PC utility README](pc_ble/README.en.md).

## Repository layout

```text
sportplus_flutter/   Android app, Sports+ protocol codec and tests
pc_ble/              Python CLI, protocol module and documentation
```

## Common use cases

This section is for visitors arriving from search engines. The project covers
typical tasks of Skmei watch owners:

- an app for **Skmei 1301** watches replacing Wearfit / Sports+;
- connecting a Skmei watch to a phone over Bluetooth without an account;
- syncing steps, calories, distance and heart rate with Android;
- alarms and notifications (calls, SMS) on Skmei watches;
- reverse engineering the Sports+ BLE protocol (service `FFF0`, commands
  `FFF6`/`FFF7`).
