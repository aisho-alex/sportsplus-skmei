# Приложение для часов Skmei — Sports+ (XWatch, Skmei 1301) для Android и ПК

**[English version → README.en.md](README.en.md) | [中文版 → README.zh.md](README.zh.md)**

**Открытая альтернатива фирменному приложению Sports+ / Wearfit для умных часов
Skmei.** Android-приложение с русским интерфейсом и диагностическая утилита для
Linux, работающие напрямую по Bluetooth LE (BLE) с часами **Skmei 1301
(XWatch)** и другими моделями Skmei на протоколе Sports+ (BLE service `FFF0`).

Если вы ищете приложение для часов Skmei — как подключить Skmei к телефону,
как синхронизировать шаги и калории, поставить будильник на часы или получать
уведомления на Skmei — этот проект решает эти задачи без сторонних облаков и
регистрации.

Проект содержит два самостоятельных инструмента:

- **`sportplus_flutter/`** — Android-приложение с русскоязычным интерфейсом;
- **`pc_ble/`** — диагностическая CLI-утилита для Linux на Python.

## Какие часы поддерживаются

- **Skmei 1301 / XWatch** — проверено на реальном устройстве;
- другие умные часы Skmei и клоны, совместимые с протоколом **Sports+**
  (приложения Wearfit, Sports+): устройства с BLE-сервисом `FFF0`, характеристикой
  записи `FFF6` и notify `FFF7`, при сканировании часто видны под именем
  **XWatch**.

## Android-приложение

Основные возможности:

- поиск, подключение и автоматическое переподключение к часам;
- синхронизация времени и чтение текущей активности;
- история шагов и калорий за 15 дней, графики за 7/15 дней;
- управление тремя слотами будильников, включая однократные на выбранную дату;
- передача звонков, SMS и системных уведомлений на часы с выбором отдельных
  приложений, включая конкретные приложения в «Прочих»; Telegram, MAX и прочие
  приложения на Skmei 1301 передаются через канал WeChat;
- сохранение истории, настроек, последнего устройства и BLE-журнала;
- foreground-сервис для работы соединения после сворачивания приложения.

Требуются Flutter stable, Android SDK и JDK 17. Минимальная версия телефона —
Android 7.0 (API 24).

```bash
cd sportplus_flutter
flutter pub get
flutter run
```

Release-сборка:

```bash
flutter build apk --release
```

Готовый файл появится в
`sportplus_flutter/build/app/outputs/flutter-apk/app-release.apk`. Каталог
`build/` и APK-файлы не включаются в Git.

Проверки:

```bash
dart analyze
flutter test
```

Подробнее: [README Android-приложения](sportplus_flutter/README.md).

## Диагностическая утилита для ПК

Утилита работает на Linux с BlueZ и Python 3.10+. Она умеет сканировать BLE,
читать GATT, подписываться на уведомления, отправлять команды Sports+ и
сохранять отчёты в JSON, TXT и JSONL.

```bash
cd pc_ble
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
chmod +x sportsplus-ble

# Найти устройства
./sportsplus-ble scan --duration 15

# Прочитать GATT выбранного устройства
./sportsplus-ble inspect --name XWatch

# Проверить кадр без подключения и отправки
./sportsplus-ble send battery --address AA:BB:CC:DD:EE:FF --dry-run
```

Команды `send` и `write` могут изменять состояние часов. Используйте их только
для своего устройства и сначала проверяйте кадр через `--dry-run`.

Подробнее: [README PC-утилиты](pc_ble/README.md).

## Структура

```text
sportplus_flutter/   Android-приложение, протокольный codec и тесты
pc_ble/              Python CLI, модуль протокола и документация
```

## Частые запросы

Раздел для тех, кто попал сюда из поиска. Проект закрывает типовые задачи
владельцев часов Skmei:

- приложение для часов **Skmei 1301** вместо Wearfit / Sports+;
- подключение часов Skmei к телефону по Bluetooth без аккаунта;
- синхронизация шагов, калорий, дистанции и пульса с Android;
- будильник и уведомления (звонки, SMS) на часах Skmei;
- реверс-инжиниринг BLE-протокола Sports+ (сервис `FFF0`, команды `FFF6`/`FFF7`).

In English: open-source Android app for **Skmei smart watches** (Skmei 1301 /
XWatch) speaking the **Sports+ BLE protocol** — steps and calories sync,
alarms, call and message notifications, no cloud account required. Includes a
Linux CLI for reverse engineering and debugging the Sports+ BLE protocol.
