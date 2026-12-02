# Sports+ 1.93.240823 — индекс BLE-кода

Карта декомпилированного APK `com.forler.j_style` (versionCode 93, versionName 1.93.240823).
Цель этого документа — навигация по BLE-коду, а не описание протокола. Детальный разбор кадров/команд — следующий этап.

## 1. Выполненные действия и артефакты

| Что | Команда/инструмент | Результат |
|---|---|---|
| Полная декомпиляция | `tools/jadx-1.5.7/bin/jadx -d reverse/jadx-1.93.240823 --show-bad-code -j 8 original/SportsPlus-1.93.240823.apk` | Java-исходники + ресурсы + `AndroidManifest.xml` |
| Распаковка APK | `unzip -o original/SportsPlus-1.93.240823.apk -d reverse/apk-1.93.240823` | 1057 файлов, 66 MB |
| JVM | OpenJDK 21.0.13.1 | — |
| JADX | 1.5.7 | 20 ошибок декомпиляции (см. §11) |

Контрольные суммы и объёмы:

- SHA-256 APK: `83e16697789a8ba271aa710166298428e1cd576541e7ff19d4c4e4416aa3b1a1`
- `reverse/jadx-1.93.240823/sources` — 2715 `.java`, 23 MB (2726 заголовков классов)
- `reverse/jadx-1.93.240823/resources` — 1189 файлов, 64 MB (полное зеркало APK: `AndroidManifest.xml`, `res/`, `assets/`, `lib/`, `kotlin/`)
- `reverse/apk-1.93.240823` — сырое содержимое APK, включая `classes.dex` (3.9 MB) и `lib/`

Проверка наличия ключевых файлов:

```text
reverse/jadx-1.93.240823/resources/AndroidManifest.xml
reverse/jadx-1.93.240823/sources/com/forler/j_style/MControlService.java
reverse/jadx-1.93.240823/sources/com/forler/library/common/bluetooth/CommonManager.java
reverse/jadx-1.93.240823/sources/a/g.java
reverse/jadx-1.93.240823/sources/a/e.java
reverse/jadx-1.93.240823/sources/g1/f.java
reverse/jadx-1.93.240823/sources/m1/e.java
reverse/jadx-1.93.240823/sources/m1/d.java
reverse/jadx-1.93.240823/sources/m1/c.java
reverse/jadx-1.93.240823/sources/n2/d.java
reverse/apk-1.93.240823/lib/arm64-v8a/libbluetoothJni.so
```

## 2. Важное предупреждение о коде

APK прошёл жёсткую обфускацию с **слиянием классов (class merging)**: один DEX-класс содержит тела нескольких логических классов, которые различаются полем `Object fNNNN` и конструкторами с `switch` по дискриминатору. Это подтверждается `dexdump`, например DEX-класс `Lcom/amap/api/col/3sl/q6;` действительно реализует пять несвязанных интерфейсов (`j.x`, `androidx.emoji2.text.l`, `c2.b`, `g2.c`, `z1.e`).

Следствия:

- JADX-класс `g1.f` — это и BLE-модель, и UI-адаптер; BLE-часть сосредоточена в методах `a()`, `b()`, `d()`, `e()`, `f()`, `h()`, `l()`, `m()`.
- `m1.b` — одновременно BLE-сессия синхронизации времени и обёртка `Notification.Builder`; BLE-часть — статические поля/методы до строки ~120 и обработчики `m1.a`.
- `com/amap/api/col/p0003sl/{q6,a9,u2,p2,ad}` — не «настоящий AMap», а слитые прикладные классы, часть из них относится к BLE-колбэкам. В DEX пакет называется `com/amap/api/col/3sl` (JADX переименовал `3sl` → `p0003sl`, т.к. идентификатор не может начинаться с цифры).
- Поэтому имена классов в этом индексе — это имена DEX-классов; роль определена по полям, вызовам и сигнатурам, а не по `package`.

## 3. Карта BLE-пакетов и классов

### 3.1 Точки входа и JNI

| Роль | Класс / файл | Комментарий |
|---|---|---|
| Старт BLE-сервиса | `reverse/jadx-1.93.240823/sources/com/forler/j_style/app/MyApplication.java:29` | `onCreate()` запускает `MControlService` (foreground на API 26+) |
| BLE-сервис, инициализация | `reverse/jadx-1.93.240823/sources/com/forler/j_style/MControlService.java:50` | `onCreate()`: `CommonManager.init`, создание scan/BLE-моделей, назначение UUID (строки 153–160) |
| JNI-обёртка UUID | `reverse/jadx-1.93.240823/sources/com/forler/library/common/bluetooth/CommonManager.java:18` | `System.loadLibrary("bluetoothJni")` (строка 64), `native` методы (86–94) |
| Нативная библиотека | `reverse/apk-1.93.240823/lib/<abi>/libbluetoothJni.so` | Не stripped, с DWARF; исходник в отладочных путях: `BluetoothJni.cpp` |

`CommonManager` предоставляет:

- `d()` — singleton (строка 71);
- `f(Context)` — вызывает `native init(context)`, проверяет наличие BLE (124–149);
- `e()` — service UUID через `getServiceUUID(context, "fff0")` (116–122);
- `b(String)` — UUID характеристики через `getCharacteristicUUID(context, suffix)` (108–114);
- `c()` — descriptor UUID через `getDescriptorUUID()` (67–69);
- `g()` — `native onRelease()` + отписка receiver (151–159).

### 3.2 GATT-соединение

| Роль | Класс / файл | Ключевые места |
|---|---|---|
| Менеджер GATT | `reverse/jadx-1.93.240823/sources/a/g.java:22` | `static BluetoothGatt f3r` (25), UUID-поля (28–37), `connectGatt` (83–125), close/refresh (132–161), reconnect через 1 c (163–172), диспетчеризация входящих кадров (76–81) |
| GATT callback | `reverse/jadx-1.93.240823/sources/a/e.java:19` | `onCharacteristicChanged` (29), `onConnectionStateChange` (57), `onDescriptorWrite` (98), `onMtuChanged` (177), `onReadRemoteRssi` (189), `onServicesDiscovered` (204) |
| Основная BLE-модель | `reverse/jadx-1.93.240823/sources/g1/f.java:48` | connect (168), reconnect (187), state (200), история (213/241/275), scan start/stop (373), **запись в характеристику** (416–463) |
| Тип/настройки устройства | `reverse/jadx-1.93.240823/sources/g1/a.java:7` | тип устройства, флаги UI/уведомлений; хранится в prefs по адресу |
| Колбэк статуса соединения | `reverse/jadx-1.93.240823/sources/com/amap/api/col/p0003sl/q6.java:190` | `k(boolean, BluetoothDevice)` — обновление UI/состояния |
| Колбэк включения notify | `reverse/jadx-1.93.240823/sources/com/amap/api/col/p0003sl/a9.java` | используется как `f15l` в `a/g`; после `onDescriptorWrite` запускает синхронизацию времени |
| Обёртка BLE-модели | `reverse/jadx-1.93.240823/sources/com/amap/api/col/p0003sl/ad.java:67` | вариант конструктора `ad(11)`; поля `f2373b` (Context), `f2374c` (`a.g`), `f2375d` (listener) |
| Обёртка сканера | `reverse/jadx-1.93.240823/sources/com/amap/api/col/p0003sl/p2.java` | поля `f3514a` (`n2.d`), `f3515b` (listener `e`) |
| Сессия/таймауты BLE | `reverse/jadx-1.93.240823/sources/m1/b.java:29` | состояние синхронизации времени, очередь шагов; таймауты в `m1/a.java` |
| Обработчики таймаутов | `reverse/jadx-1.93.240823/sources/m1/a.java:25` | `run()`: повторные команды 0x01/0x02/0x0B/0x0F/0x33/0x37/0x62 |

### 3.3 Сканирование

| Роль | Класс / файл | Комментарий |
|---|---|---|
| Менеджер сканирования | `reverse/jadx-1.93.240823/sources/n2/d.java:15` | `BluetoothLeScanner` (30), фильтры (33), `startScan` (вызывается из `g1/f.l()`), `stopScan` (60) |
| ScanCallback (API 21+) | `reverse/jadx-1.93.240823/sources/n2/b.java:10` | требует непустое имя устройства; фильтр по подстроке `f7069f` |
| LeScanCallback (API < 21) | `reverse/jadx-1.93.240823/sources/n2/c.java:8` | legacy-путь |
| Запуск/остановка | `reverse/jadx-1.93.240823/sources/g1/f.java:373` | `l(boolean)`: старт через `n2.d`, проверка `CommonManager.a()` |

Фильтры `ScanFilter` по умолчанию отсутствуют (список пуст), поэтому сканируются все BLE-устройства с именем; выбор — по имени/адресу в UI.

### 3.4 Протокол: сборка, диспетчеризация, разбор

| Роль | Класс / файл | Комментарий |
|---|---|---|
| Сборка команд | `reverse/jadx-1.93.240823/sources/m1/e.java:16` | 16-байтные кадры, opcode в `bArr[0]`, контрольная сумма в `bArr[15]` (метод `u()`, строка 235) |
| Приём/диспетчеризация | `reverse/jadx-1.93.240823/sources/m1/d.java:98` | `a(byte[] value, String uuidSuffix)`: проверка длины 16, checksum (118–145), `switch` по opcode |
| Разбор payload | `reverse/jadx-1.93.240823/sources/m1/c.java:13` | `a()` — будильник, `b()`/`d()` — сводка и детали спорта, `c()` — параметры, `e()` — realtime, `f()` — нормализация истории |
| Байтовые утилиты | `reverse/jadx-1.93.240823/sources/a2/a.java` | `a(byte[])` — hex-дамп, `J(String)` — hex→bytes (340), `t0(byte[])` — 24-bit int (1551) |
| Парсинг входящих | `reverse/jadx-1.93.240823/sources/a/e.java:204` | после `discoverServices()` находит service/characteristic, пишет CCCD и подписывается |
| Передача в парсер | `reverse/jadx-1.93.240823/sources/a/g.java:76` | `m1.d.a(value, uuid.substring(4, 8))` |

## 4. UUID

Для пакета `com.forler.j_style` нативная библиотека использует **стандартные 16-битные UUID**, развёрнутые в 128-битные:

| Роль | UUID | Где используется |
|---|---|---|
| Service | `0000fff0-0000-1000-8000-00805F9B34FB` | `CommonManager.e()` → `MControlService.java:156` → `a.g.f5b` |
| Notify / indicate | `0000fff7-0000-1000-8000-00805F9B34FB` | `MControlService.java:157` → `a.g.f6c`; `a/e.java:249–265` |
| Write (control point) | `0000fff6-0000-1000-8000-00805F9B34FB` | `MControlService.java:158` → `a.g.f7d`; запись в `g1/f.java:438–445` |
| CCCD | `00002902-0000-1000-8000-00805f9b34fb` | `CommonManager.c()` → `a.g.f8e`; `a/e.java:253–256` |

Как это получено (нативная логика, `libbluetoothJni.so`):

- `Java_..._getServiceUUID` (смещение `0x1868`) получает имя пакета и сравнивает его только с `com.forler.floodlight`, `com.forler.obd`, `com.forler.lightlift`. Для `com.forler.j_style` совпадений нет, поэтому выполняется ветка по умолчанию (`0x1a60`): `"0000"` + суффикс (`fff0`) + `"-0000-1000-8000-00805F9B34FB"`.
- Константы в `.rodata`: `0000` (`0x213c`), `-0000-1000-8000-00805F9B34FB` (`0x2141`).
- `Java_..._getCharacteristicUUID` (смещение `0x1ae4`) для `com.forler.j_style` не имеет отдельной ветки и tail-call’ом вызывает `getServiceUUID` (`0x1b88–0x1bc0`), поэтому `fff7`/`fff6` получают тот же базовый префикс.
- `Java_..._getDescriptorUUID` (смещение `0x183c`) возвращает фиксированную строку `00002902-0000-1000-8000-00805f9b34fb` (`.rodata` `0x20dd`).

В библиотеке также лежат кастомные префиксы для других приложений того же вендора — их **не нужно** использовать для `com.forler.j_style`:

- `com.forler.floodlight`: `5328ecde-f67b-fd78-1cf4-f925e468` + суффикс;
- `com.forler.obd`: `0000` + суффикс + `-3c17-d293-8e48-14fe2e4da212`;
- `com.forler.lightlift`: `fe90` + суффикс + `-00a9-93d1-1259-5b0be6a45fdc`.

## 5. Соединение и обмен (краткая схема)

1. `MyApplication.onCreate()` запускает `MControlService`.
2. `MControlService.onCreate()` вызывает `CommonManager.d().f(context)` → `native init`.
3. Если `init` успешен, создаются `p2` (сканер), `ad` (BLE-модель), назначаются UUID: service `fff0`, notify `fff7`, write `fff6`, CCCD `02902`.
4. Подключение: `g1/f.a(activity, address)` → `a.g.b(address, autoReconnect=true)` → `BluetoothDevice.connectGatt(..., TRANSPORT_LE, PHY_LE_1M)` (API 26+) / `TRANSPORT_LE` (23+) / без транспорта.
5. `a/e.onConnectionStateChange` → `discoverServices()`.
6. `a/e.onServicesDiscovered` находит service `fff0`, характеристику `fff7`; если есть свойство NOTIFY (`properties & 16`), пишет в CCCD `ENABLE_NOTIFICATION_VALUE` и вызывает `setCharacteristicNotification(true)`.
7. После успешной записи CCCD (`a/e.onDescriptorWrite`, проверка суффикса `fff7`) запускается сессия синхронизации времени (`m1.b`): команда 0x01, затем профиль 0x02 и т.д.
8. Входящие notify/read: `a/e.onCharacteristicChanged` → `a.g.a(g, characteristic)` → `m1.d.a(value, uuidSuffix)`; `m1.d` проверяет checksum и разбирает opcode.
9. Исходящие: `g1/f.m(byte[])` → `characteristic.setValue()` + `BluetoothGatt.writeCharacteristic()` в характеристику `fff6`.

Особенности:

- `connectGatt` всегда с `autoConnect=false`; повторное подключение — вручную через 1 секунду (`a/g.java:163–172`).
- `requestMtu()` нигде не вызывается (есть только `onMtuChanged`), `readCharacteristic()` также не используется.
- Адрес и имя устройства хранятся в prefs (`deviceAddress`, `deviceName`) и восстанавливаются в `MControlService`.

## 6. Команды (16-байтные кадры)

Формат: `byte[0]` — opcode, `byte[15]` — сумма байт 0..14 по модулю 256 (`m1/e.java:235–241`). Все команды ниже — исходящие; в `m1.e.f()` при `mode != 1` вместо `0x54` ставится `0xD4` (альтернативная ветка).

| Opcode | Метод/место | Аргументы | Назначение (по вызовам/UI) |
|---|---|---|---|
| `0x01` | `m1/e.java:171` `r(int[])` | y-2000, m, d, h, min, s | Установка времени |
| `0x02` | `m1/e.java:195` `t(...)` | sex, age, height, weight | Профиль пользователя + язык |
| `0x07` | `g1/f.java:275–310` (inline) | номер дня | Запрос сводки спорта |
| `0x0B` | `m1/e.java:123` `o(int)` | шаги | Цель по шагам |
| `0x0F` | `m1/e.java:87` `k(int)` | 0/1/… | Единица расстояния |
| `0x23` | `m1/e.java:64` `h(ClockInfo)` | id, дни, время | Будильник |
| `0x24` | `m1/e.java:21` `b(int)` | — | Вызовов `m1.e.b()` в Java не найдено (legacy) |
| `0x25` | `m1/e.java:139` `p(...)` | вкл, start, end | Напоминание о малоподвижности |
| `0x32` | `m1/e.java:155` `q(...)` | вкл, start, end | Окно сна |
| `0x33` | `m1/a.java` (case 7) | — | Служебная команда синхронизации времени |
| `0x37` | `m1/e.java:186` `s(int)` | 0/1 | 12/24-часовой формат |
| `0x43` | `g1/f.java:241–274` (inline) | номер дня | Запрос детального спорта |
| `0x4D` | `m1/e.java:55` `g(int)` | — | Вызовов `m1.e.g()` в Java не найдено (legacy) |
| `0x50` | `g1/f.java:213–240` (inline) | номер дня | Запрос детального пульса |
| `0x51` | `m1/e.java:96` `l(...)` | вкл, start, end | Окно измерения пульса |
| `0x54` | `m1/e.java:30` `f(...)` | lat, lon, mode | Координаты/AGPS (вероятно); при `mode != 1` ставится `0xD4`. Вызовов в Java не найдено |
| `0x62` | `m1/a.java` (case 2) | — | Повтор/подтверждение установки времени |
| `0x63` | `m1/e.java:112` `n(...)` | 3 байта | Вызовов `m1.e.n()` в Java не найдено (legacy) |

Примечание: `m1.e.h()` формирует будильник, `m1.e.l/p/q` — три разных временных окна; не путать `p` (малоподвижность) и `q` (сон).

## 7. Входящие кадры и парсеры

`m1/d.a(byte[], String)` — единая точка приёма. Проверка: длина 16, `sum(b[0..14]) == b[15]` (кроме отладочного `uuidSuffix == "UUID_TEST"`). Далее `switch (bArr[0])`.

Ключевые ветки (декомпилированный `switch` в `m1/d.java:147–…`):

| Opcode | Обработка | Парсер/действие |
|---|---|---|
| `0x01` | Подтверждение времени | `u2.p()` → следующий шаг `m1.b` |
| `0x02` | Подтверждение профиля | следующий шаг `m1.b` |
| `0x07` | Сводка спорта | `m1.c.d(byte[])` |
| `0x09` | Realtime-данные | `m1.c.e(byte[])` → `RealTimeInfo` |
| `0x0B`, `0x0F`, `0x37` | Подтверждения настроек | событие в EventBus |
| `0x13` (19) | Уровень заряда | `g1.f.H = b[1] * 10` |
| `0x24` (36) | Чтение будильника | `m1.c.a(byte[])` |
| `0x26`/`0x27` | Параметры будильников | `m1.c.c(byte[])` |
| `0x42`/`0x43` | Профиль/детали спорта | `m1.c.b(byte[])`, `UserInfo` |
| `0x50` (80) | Детальный пульс | накопление 96 кадров, `DetailHeartrateInfo` |
| `0x56` (86) | История пульса | разбор двух записей на кадр, `DetailHeartrateInfo` |
| `0x62` (98) | Конфигурация устройства | тип устройства, флаги UI, `g1.a` |
| `0x80…` (отрицательные) | Notify-события | события EventBus/UI |

`m1/c`:

- `a(byte[])` — будильник (`ClockInfo`);
- `b(byte[])` — накопление и разбор детальной спортивной истории (96 кадров, шаги/калории/дистанция/сон);
- `c(byte[])` — 5 строковых параметров;
- `d(byte[])` — сводка спорта (`SumSportInfo`);
- `e(byte[])` — realtime (`RealTimeInfo`: шаги, пульс, калории, дистанция, время);
- `f(ArrayList)` — нормализация 96 кадров по индексу `bArr[5]`;
- `g(String)` — `"F"` → 15.

## 8. DFU / OTA

Признаков DFU/OTA в этом APK **не найдено**:

- в `sources` и `resources` нет классов/строк `DFU`, `OTA`, `firmware`, `upgrade` (китайское «升级») для BLE;
- в `assets` нет `.bin/.hex/.img/.fw`;
- единственный BLE-сервис — `fff0`; отдельных DFU-сервисов (`fe59`, `ffd0`, Nordic DFU и т.п.) нет;
- в `m1/e` и `m1/d` нет команд выше `0x63`, кроме сервисных подтверждений.

Вывод: обновление прошивки через это приложение, вероятно, не поддерживается; это стоит перепроверить на следующем этапе по всем opcode, но текущий индекс DFU не содержит.

## 9. Нативные библиотеки

| ABI | Файл | Размер | Состояние |
|---|---|---|---|
| arm64-v8a | `reverse/apk-1.93.240823/lib/arm64-v8a/libbluetoothJni.so` | 79 144 B | ELF aarch64, **not stripped**, debug_info |
| armeabi-v7a | `reverse/apk-1.93.240823/lib/armeabi-v7a/libbluetoothJni.so` | 98 484 B | ELF ARM, not stripped |
| x86_64 | `reverse/apk-1.93.240823/lib/x86_64/libbluetoothJni.so` | 76 120 B | ELF x86-64, not stripped |
| x86 | `reverse/apk-1.93.240823/lib/x86/libbluetoothJni.so` | 80 012 B | ELF i386, not stripped |

Экспортируемые JNI-функции (`nm -D`):

```text
Java_com_forler_library_common_bluetooth_CommonManager_init
Java_com_forler_library_common_bluetooth_CommonManager_onRelease
Java_com_forler_library_common_bluetooth_CommonManager_getServiceUUID
Java_com_forler_library_common_bluetooth_CommonManager_getCharacteristicUUID
Java_com_forler_library_common_bluetooth_CommonManager_getDescriptorUUID
```

Отладочные пути в DWARF: `/Users/forler/android/projectOther/BluetoothLibrary/CommonLibrary/src/main/cpp/BluetoothJni.cpp` (NDK 16.1.4479499). Это позволяет при необходимости восстановить логику по именам переменных/строк.

### Анти-тампер и срок действия

`native init` проверяет:

- имя пакета `com.forler.j_style`;
- SHA-1 сертификата подписи;
- дату истечения `2024-10-01` (`.data` `0x13004`).

Константы в `.rodata`:

- `283713132FF7CE4BF5AD05F7989C4E4CCAB3BC74` (`.rodata 0x1d08`);
- `863B805C3EF1FC830292886D170A37F9D891239D` (`.rodata 0x1d31`).

Фактический сертификат APK (`apksigner verify --print-certs`): SHA-1 `86:3B:80:5C:3E:F1:FC:83:02:92:88:6D:17:0A:37:F9:D8:91:23:9D`, то есть совпадает со второй константой (`sha1final_google`). Поэтому оригинальный APK проходит проверку и после даты истечения (ветка «Google Play signature» в `init`).

**Критично для проекта:** любая перепаковка/переподпись APK меняет SHA-1 сертификата → `CommonManager.init()` вернёт `false` → `CommonManager.f6246b == false` → BLE-модели не создаются и обмен не работает. Для Flutter-замены это неважно; для отладки оригинала на Android нельзя переподписывать APK без патча `libbluetoothJni.so`.

## 10. Манифест и разрешения (BLE-часть)

`reverse/jadx-1.93.240823/resources/AndroidManifest.xml`:

- `BLUETOOTH`, `BLUETOOTH_ADMIN`, `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, `BLUETOOTH_ADVERTISE`;
- `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`;
- `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`;
- `uses-feature android.hardware.bluetooth_le` (required=false);
- сервис `com.forler.j_style.MControlService` (`foregroundServiceType="dataSync"`, exported=false);
- версии: minSdk 19, targetSdk 34, versionCode 93.

## 11. Проблемы декомпиляции

JADX завершился с кодом 3 и сообщением `finished with errors, count: 20`. JADX считает срабатывания по проходам, поэтому уникальных узлов меньше (16); ниже перечислены все уникальные методы (повторный прогон с `--log-level ERROR`, вывод не затрагивал рабочую папку):

| Метод | Тип ошибки |
|---|---|
| `androidx.recyclerview.widget.a0.getSpanIndex(int,int)` | StackOverflowError (RegionMakerVisitor) |
| `com.amap.api.col.3sl.oc.i(...)` | JadxRuntimeException (RegionMakerVisitor) |
| `com.forler.j_style.R.anim.<init>()` | Method generation error |
| `com.forler.j_style.R.array.<init>()` | Method generation error |
| `com.forler.j_style.R.attr.<init>()` | Method generation error |
| `com.forler.j_style.R.color.<init>()` | Method generation error |
| `com.forler.j_style.R.dimen.<init>()` | Method generation error |
| `com.forler.j_style.R.drawable.<init>()` | Method generation error |
| `com.forler.j_style.R.id.<init>()` | Method generation error |
| `com.forler.j_style.R.layout.<init>()` | Method generation error |
| `com.forler.j_style.R.string.<init>()` | Method generation error |
| `com.forler.j_style.R.style.<init>()` | Method generation error |
| `com.forler.j_style.R.styleable.<init>()` | Method generation error |
| `com.forler.j_style.R.xml.<init>()` | Method generation error |
| `r.e.b(p.c, boolean)` | Type inference failed |
| `r.h.V(int,int,int,int)` | JadxOverflowException |

Все 20 ошибок — в UI/ресурсах/сторонних библиотеках; **ни одна не относится к BLE-классам** `a.g`, `a.e`, `g1.f`, `m1.*`, `n2.*`, `CommonManager`.

Дополнительно:

- `m1/d.java:96` помечен `Code decompiled incorrectly, please refer to instructions dump` — это fallback JADX для сложного `switch`; логика читается, но при расхождении нужно сверяться с байткодом (`dexdump`/smali).
- Из-за слияния классов JADX иногда теряет исходные имена методов/полей; имена `fNNNN` и «JADX INFO: renamed from» — не исходные.
- `R.java` восстановлен с ошибками конструкторов (ожидаемо для resource-only классов), на навигацию по BLE не влияет.
- Пакет `com.amap.api.col.3sl` в DEX отображается в JADX как `com.amap.api.col.p0003sl`; при поиске по декомпилированному коду используйте `p0003sl`.

## 12. Рекомендуемый порядок чтения для следующего этапа

1. `reverse/jadx-1.93.240823/sources/com/forler/library/common/bluetooth/CommonManager.java`
2. `reverse/jadx-1.93.240823/sources/com/forler/j_style/MControlService.java:150`
3. `reverse/jadx-1.93.240823/sources/a/g.java`
4. `reverse/jadx-1.93.240823/sources/a/e.java`
5. `reverse/jadx-1.93.240823/sources/g1/f.java` (методы `a`, `l`, `m`, `e/f/h`)
6. `reverse/jadx-1.93.240823/sources/m1/e.java` (все команды)
7. `reverse/jadx-1.93.240823/sources/m1/d.java` (диспетчер + checksum)
8. `reverse/jadx-1.93.240823/sources/m1/c.java` (парсеры)
9. `reverse/jadx-1.93.240823/sources/m1/b.java` + `m1/a.java` (таймауты/сессия)
10. `reverse/apk-1.93.240823/lib/arm64-v8a/libbluetoothJni.so` (UUID/анти-тампер; DWARF сохранён)

Для Linux-отладки в `pc_ble` достаточно знать: service `0000fff0-...`, notify `0000fff7-...`, write `0000fff6-...`, CCCD `00002902-...`; кадры 16 байт, opcode `b[0]`, checksum `b[15] = sum(b[0..14]) & 0xFF`.
