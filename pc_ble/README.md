# pc_ble — диагностика и протокол BLE Sports+/Skmei

Самодостаточный Linux CLI на Python + Bleak/BlueZ для диагностики BLE и
работы с реверс-инженерным протоколом Sports+ (16-байтные кадры):

- сканирование с именем, MAC, RSSI, manufacturer data, service data и service UUID;
- выбор устройства по `--address`, `--name`, `--index` или интерактивно;
- подключение только для чтения GATT;
- полный список services / characteristics / descriptors, их свойств и значений;
- машиночитаемый JSON и текстовый отчёт;
- подписка на notify/indicate с hex-дампом входящих пакетов;
- эвристическое выделение кандидатов Sports+ (сервис `fff0` или имя Skmei/Sports+);
- протокольные команды (`send`, `write`, `listen`): сборка/разбор 16-байтных
  кадров со строгой проверкой checksum, декодирование ответов часов,
  JSONL-журнал TX/RX для сравнения с дампами.

Файлы:

- `sportsplus_ble.py` — CLI (scan / inspect / send / write / listen);
- `sportsplus_protocol.py` — чистый модуль протокола: кадры, checksum, BCD,
  builders исходящих команд, декодер входящих, реестр команд. Побайтово
  совпадает с Dart-кодеком `sportplus_flutter/lib/core/protocol` (проверено
  кросс-прогоном всех общих builder'ов).

Источники протокола: `reverse/protocol/outgoing.md`, `incoming.md`,
`session.md` и JADX-декомпиляция `reverse/jadx-1.93.240823/sources`
(`m1/e.java`, `m1/d.java`, `m1/c.java`, `g1/f.java`).

## Требования

- Linux с BlueZ и включённым адаптером;
- Python 3.10+;
- доступ к системному D-Bus BlueZ. Обычно достаточно прав пользователя из группы `bluetooth`;
  `sudo` для сканирования не нужен.
- Утилита `bluetoothctl` полезна для проверки адаптера.

Проверка адаптера:

```bash
bluetoothctl show
```

В выводе должно быть `Powered: yes`.

## Установка

```bash
cd /media/alexander/data1/Embedded/Реверс/pc_ble
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
chmod +x sportsplus-ble
```

`Bleak` установлен локально в `pc_ble/.venv`, системный Python не меняется.

## Быстрый старт

```bash
cd /media/alexander/data1/Embedded/Реверс/pc_ble

# 1. Сканирование 15 секунд, вывод в терминал + JSON/TXT в output/
./sportsplus-ble scan --duration 15

# 2. Интерактивный выбор устройства из свежего скана и чтение GATT
./sportsplus-ble inspect

# Либо устройство из последнего скана по индексу
./sportsplus-ble inspect --index 0

# Либо напрямую по MAC
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF

# Либо по части имени; при нескольких совпадениях будет выбор
./sportsplus-ble inspect --name Skmei
```

Все команды печатают отчёт в stdout. По умолчанию JSON и TXT сохраняются в
`pc_ble/output/`; пути печатаются в stderr. `--no-save` отключает файлы.

## Сканирование

```bash
./sportsplus-ble scan --duration 20
./sportsplus-ble scan --duration 30 --named-only
./sportsplus-ble scan --min-rssi -85
./sportsplus-ble scan --service-uuid fff0
./sportsplus-ble scan --name-contains SKMEI --duration 30
./sportsplus-ble scan --json /tmp/scan.json --report /tmp/scan.txt
```

Что попадает в JSON:

- `address`, `name`, `local_name`, `rssi`, `tx_power`;
- `manufacturer_data` с company ID и полным hex;
- `service_data` с UUID и hex;
- `service_uuids`, число обнаружений, время последнего пакета;
- `likely_sportsplus` и `candidate_reasons`.

Индекс устройства — это позиция в отсортированном по RSSI списке последнего
сканирования. Скан кэшируется в `pc_ble/.last_scan.json` на 15 минут; именно
этот кэш использует `inspect --index`.

## Чтение GATT

```bash
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF --no-read-values
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF --no-read-descriptors
```

Вывод и JSON содержат:

- service UUID, handle, описание;
- characteristic UUID, handle, service UUID, properties;
- значения всех readable characteristics;
- descriptor UUID, handle и значения; ошибки чтения сохраняются отдельно;
- MTU и состояние соединения;
- признак найденного профиля Sports+ (`service fff0`, `char fff6/fff7`);
- ошибки отдельных операций не прерывают весь отчёт.

Некоторые характеристики и дескрипторы могут требовать шифрования, bonding
или предварительного рукопожатия. В таком случае в отчёте будет `read_error`,
а остальные данные всё равно сохранятся.

## Notify / indicate и hex-дамп

```bash
./sportsplus-ble inspect --index 0 --watch 20
./sportsplus-ble inspect --name SKMEI --watch 30
```

Во время `--watch` инструмент подписывается на все характеристики с
`notify`/`indicate`. Входящие пакеты печатаются сразу:

```text
[    0.417s] NOTIFY   0000fff7-0000-1000-8000-00805f9b34fb handle=0x0021 len= 12  AA 55 01 ... |.U..|
```

События также сохраняются в JSON (`notifications.events`) с UTC-временем,
монотонным смещением, UUID, handle, типом, длиной и hex.

Подписка может включать стандартную запись CCCD (Client Characteristic
Configuration Descriptor), которую выполняет BlueZ/Bleak. Это не команда
протокола часов. При `--watch 0` (по умолчанию) подписки и записи CCCD нет.

## Профиль Sports+ из APK

В декомпилированном APK видны:

- service UUID `0000fff0-0000-1000-8000-00805f9b34fb`;
- characteristic `fff6` для записи;
- characteristic `fff7` для notify.

Все кадры протокола — ровно 16 байт: `b[0]` — opcode, `b[15]` — checksum
(сумма байт 0..14 по модулю 256), даты/времена — BCD, многобайтовые целые —
big-endian (`a2.a.t0`). Подробности — в `reverse/protocol/*.md`.

## Протокольные команды (запись в часы)

`send`, `write` и `listen` используют ту же модель выбора устройства, что и
`inspect` (`--address` / `--name` / `--index` / интерактивно). Дополнительные
предохранители для записи:

- перед отправкой всегда печатаются MAC устройства и hex каждого кадра;
- без `--yes` требуется интерактивное подтверждение (`yes`); в
  неинтерактивном режиме без `--yes` команда отклоняется;
- `--dry-run` показывает MAC + hex и пишет JSONL, не подключаясь к устройству;
- запись выполняется только если у устройства есть характеристика `fff6`
  (предпочтительно в сервисе `fff0`), иначе команда отклоняется;
- каждый кадр перед отправкой повторно валидируется (16 байт + checksum);
- весь TX/RX hex и декодированные события пишутся в JSONL
  (по умолчанию `output/session_<UTC>_<MAC>.jsonl`, `--jsonl PATH`,
  `--no-jsonl`).

### send — именованные команды

```bash
# Просмотр без отправки
./sportsplus-ble send battery --address AA:BB:CC:DD:EE:FF --dry-run

# Синхронизация времени (0x01, локальное время ПК, BCD)
./sportsplus-ble send sync-time --address AA:BB:CC:DD:EE:FF

# Запросы (ничего не записывают в настройки часов)
./sportsplus-ble send battery --index 0          # 0x13 заряд
./sportsplus-ble send device-config --index 0    # 0x62 тип/конфигурация
./sportsplus-ble send firmware --index 0         # 0x27 версия прошивки
./sportsplus-ble send alarm --index 0            # 0x24 все три будильника
./sportsplus-ble send alarm --alarm-index 1 ...  # 0x24 один будильник
./sportsplus-ble send sleep-window|sedentary|hr-window|reminders|brightness ...

# История
./sportsplus-ble send history-summary --day 0 ...  # 0x07 сводка спорта (0..14)
./sportsplus-ble send history-sport --day 1 ...    # 0x43 детальный спорт (0..14)
./sportsplus-ble send history-heart --day 0 ...    # 0x50 детальный пульс (0..6)
./sportsplus-ble send hr-history ...               # 0x56 краткая история пульса

# Realtime: 0x55 запускает поток кадров 0x09 (шаги/пульс/калории/дистанция)
./sportsplus-ble send realtime --wait 30 ...

# Записывающие команды (меняют состояние часов — обдуманно и с подтверждением)
./sportsplus-ble send find-device ...
./sportsplus-ble send set-alarm --alarm-id 1 --time 07:30 --days mon,tue,wed,thu,fri ...
./sportsplus-ble send push --app-id 16 --text "Hello" ...   # экспериментально
```

Push (`0x70+appId`) повторяет фрагментацию оригинала: текст режется на пакеты
по 13 байт (≤258 байт, ≤20 пакетов); у много-пакетного сообщения последний
пакет несёт номер `0x13`, а одно-пакетное сообщение (≤13 байт) уходит кадром
с номером 0 **плюс пустой терминатор** `b[1]=0x13` (`outgoing.md` §6.2).

`--wait SEC` (по умолчанию 5) — сколько слушать ответы после отправки;
принятые кадры декодируются (батарея %, realtime, будильники, окна,
конфигурация, wrist-up-to-wake 0x4E, слоты истории) и попадают в stdout и
JSONL.

### write — произвольный кадр hex

```bash
./sportsplus-ble write '07 00 00 00 00 00 00 00 00 00 00 00 00 00 00 07' \
    --address AA:BB:CC:DD:EE:FF --dry-run
```

Hex принимается в форматах `01 26 12`, `01:26:12`, `0x01,0x26`, `0126 12`.
Кадр строго проверяется: ровно 16 байт и корректная checksum, иначе команда
отклоняется до всякого подключения.

### listen — декодирование уведомлений

```bash
./sportsplus-ble listen --index 0 --duration 60
```

Подписывается только на `fff7` (протокольный канал), ничего не записывает в
часы. Каждый принятый кадр печатается в декодированном виде и пишется в JSONL
вместе с сырым hex; кадры с битой checksum помечаются `invalid`, а не
отбрасываются молча.

### Формат JSONL

Одна строка — одно событие с UTC-меткой `ts`:

```json
{"ts": "...", "kind": "session_start", "command": "send battery", "address": "...", "frames": [...]}
{"ts": "...", "kind": "tx", "address": "...", "label": "0x13 battery query", "hex": "1300...0013", "hex_spaced": "13 00 ... 13"}
{"ts": "...", "kind": "rx", "address": "...", "decoded": {"type": "battery", "opcode_hex": "0x13", "percent": 70, "hex": "1307..."}}
```

`kind`: `session_start`, `connected`, `tx`, `rx`, `disconnected`, `aborted`.
`decoded` — тот же словарь, что возвращает `sportsplus_protocol.decode_frame`.

## Проверено на устройстве: Skmei 1301 (2026-12-02)

Часы Skmei 1301 рекламируются под именем **XWatch** и сразу видны по сервису
`fff0` в advertisement — `--service-uuid fff0` или колонка `Candidate: YES`
в скане выделяют их без угадывания по имени. Живой прогон полного цикла
(скан → inspect → sync-time → запросы → история) прошёл без ошибок CLI;
подробный отчёт с сырыми кадрами — в `SKMEI_1301_LIVE.md`, JSONL-сессии — в
`output/session_20261202T*_0055445B50D8.jsonl`.

Фактические особенности прошивки (учитывайте при интерпретации вывода):

- GATT: `fff6` = read+write (чтение отклоняется ошибкой `0x80` — это норма),
  `fff7` = notify, MTU 23; спонтанных уведомлений нет (проверено 45 с listen).
- Достаточно `send sync-time` (0x01) после подключения — история
  (`history-summary`/`history-sport`/`history-heart`) отдаётся без полного
  handshake приложения (0x02/0x0B/0x0F/0x37 не требуются).
- `battery` (0x13), `firmware` (0x27), `device-config` (0x62), `hr-history`
  (0x56) отвечают «эхом» запроса с нулевым payload: заряд 0 %, версия нулевая,
  тип 0. Это поведение прошивки, а не ошибка декодера.
- `realtime` (0x55) подтверждается ack, но поток кадров `0x09` без контакта
  датчика пульса с кожей не идёт (ожидание до 60 с — пусто).
- `history-sport` возвращает ровно 96 кадров (слоты 0..95, маркер
  `b[1]=0xF0`); нибблы сна у этой прошивки всегда 0, что декодер честно
  показывает как «deep 15 мин» в каждом слоте — реальных данных о сне в
  кадрах нет.

## Безопасность и ограничения

- Подключение выполняется только по явному `--address/--name/--index` или
  после интерактивного выбора; автоматического подключения ко всем найденным
  устройствам нет.
- `scan` и `inspect` не выполняют прикладных записей в часы; `listen` пишет
  только стандартный CCCD для подписки (через BlueZ/Bleak).
- `send`/`write` — единственные команды, пишущие в `fff6`. Они требуют явного
  выбора устройства, печатают MAC + hex, спрашивают подтверждение и имеют
  `--dry-run`. Не направляйте их на чужие устройства.
- Инструмент не выполняет pairing/bonding и не меняет настроек, кроме явно
  заказанных записывающих команд (`sync-time`, `set-alarm`, `find-device`,
  `realtime`, `push`).
- Не подключайтесь к чужим известным устройствам (наушникам, клавиатурам,
  датчикам), даже если они видны в скане.
- `--watch` и `listen` намеренно оставлены opt-in.

## Формат JSON

Корень:

```json
{
  "schema": "sportsplus.ble.diagnostics/v1",
  "tool": {"name": "sportsplus-ble", "version": "0.1.0", "bleak": "3.1.0"},
  "command": "scan",
  "generated_at": "2026-12-02T00:00:00.000+00:00",
  "success": true,
  "scan": {}
}
```

Для `inspect` дополнительно есть `target`, `connection`, `gatt` и
`notifications`. JSON предназначен для последующей обработки скриптами;
текстовый отчёт — человекочитаемая копия.

## Диагностика проблем

- `No Bluetooth adapters found` — проверьте `bluetoothctl show`, питание
  адаптера и доступ к D-Bus.
- `org.bluez.Error.NotReady` — адаптер выключен или ещё инициализируется.
- `InProgress`/`AlreadyExists` — повторите команду после завершения
  предыдущего сканирования или отключите устройство от другого клиента.
- Устройство не видно — часы должны быть разбужены и не подключены к телефону;
  увеличьте `--duration` и проверьте `--named-only`/фильтры.
- Нет пакетов при `--watch` — не все характеристики разрешают notify без
  рукопожатия; это ожидаемо и фиксируется в `notifications.failed`.
