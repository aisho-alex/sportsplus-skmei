# Sports+ для часов Skmei

Проект содержит два самостоятельных инструмента для BLE-часов, совместимых с
протоколом Sports+ (в частности, Skmei 1301 / XWatch):

- **`sportplus_flutter/`** — Android-приложение с русскоязычным интерфейсом;
- **`pc_ble/`** — диагностическая CLI-утилита для Linux на Python.

## Android-приложение

Основные возможности:

- поиск, подключение и автоматическое переподключение к часам;
- синхронизация времени и чтение текущей активности;
- история шагов и калорий за 15 дней, графики за 7/15 дней;
- управление тремя слотами будильников;
- передача звонков, SMS и системных уведомлений на часы;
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
