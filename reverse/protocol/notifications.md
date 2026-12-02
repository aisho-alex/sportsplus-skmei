# Sports+ 1.93.240823 — уведомления и телефонные события → часы

Разбор передачи уведомлений (NotificationListenerService), входящих звонков, SMS и
событий «часы → телефон» (find phone, камера, музыка). Все ссылки — на
`reverse/jadx-1.93.240823/sources/…`. Общий BLE state machine, connect и GATT здесь
не дублируются — см. `reverse/ANALYSIS_INDEX.md`. Запись всегда идёт в характеристику
`fff6` сервиса `fff0` через `g1.f.m(byte[])`
(`g1/f.java:416-463` → `a.g.f3r.writeCharacteristic`, характеристика `a.g.f7d` = fff6).

Общий формат кадра: 16 байт, `b[0]` — opcode, `b[15] = sum(b[0..14]) & 0xFF`
(`m1/e.java:235-241`, для текстовых кадров checksum считается inline в `y1/a.java:95-99`).

## 1. Точки входа (телефон → часы)

### 1.1 NotificationListenerService

`com/forler/j_style/notify/NotificationService.java` (манифест:
`resources/AndroidManifest.xml:187-195`, permission `BIND_NOTIFICATION_LISTENER_SERVICE`,
exported=false). `onNotificationRemoved` пуст.

`onNotificationPosted` (строки 22-80):

1. Проверка подключения: `m1.e.w(null)` — `g1.f.d() == 2` (`m1/e.java:258-267`).
2. Читаются только `extras.getString("android.title")` и `("android.text")`
   (строки 29-30). BigText/MessagingStyle/пакетные уведомления не разбираются.
3. Package name → appId (строки 33-66), см. таблицу §3.
4. Фильтр: `g1.a.b().d(appId)` (per-app переключатель, §5) — если выключен, не
   отправляется ничего (ни событие, ни текст).
5. Если включен — отправляется кадр-событие `0x4D` (`f.g().m(m1.e.g(appId))`, строки 73-75).
6. Если дополнительно включён `msg_push_<адрес>` (`g1.a.c()`, `g1/a.java:41-46`) —
   ставится в очередь текст уведомления: `y1.b.c().f(appId, title, text)` (строка 77).

Фильтры по содержимому: QQ (`com.tencent.mobileqq`) отбрасывается при
title = `“QQ”正在运行`; WhatsApp требует непустой title.

### 1.2 Входящий звонок

Два параллельных механизма (оба шлют одинаковое):

- `com/forler/j_style/notify/PhoneStateReceiver.java` — BroadcastReceiver на
  `android.intent.action.PHONE_STATE`, регистрируется **динамически** (в манифесте его
  нет) в `g1/f.java:348-359` (только API < 28, приоритет MAX_VALUE).
- `y1/d.java` (`PhoneStateListener`) — для API ≥ 28: `TelephonyManager.listen(…, 32)`
  в `g1/f.java:361-369`.

Включение прослушки: `g1.f.k(true)` — из `MainActivity.java:1231` и из колбэка
разрешения `RemindActivity` (`com/amap/api/col/p0003sl/j3.java:40`).

Логика (`PhoneStateReceiver.java:20-52`, `y1/d.java:20-61`): при `CALL_STATE_RINGING`
(состояние 1) и непустом номере:

- кадр `0x4D`, `b[1]=0` (appId 0 = входящий звонок);
- если `msg_push` включён: текст = имя контакта из `ContactsContract.PhoneLookup`
  (`e/a.java:331-347`, `U(String)`), если имени нет — сам номер; content = номер;
  постановка в очередь `y1.b.c().f(0, имя, номер)`.

Состояния OFFHOOK(2)/IDLE(0) только меняют внутренний счётчик дребезга (`y1/d.java:23-38`).
**Команды «звонок завершён/отклонён» на часы не отправляется** — такого кода нет.

### 1.3 SMS

`com/forler/j_style/notify/SmsReceiver.java` (манифест `AndroidManifest.xml:197-205`,
`android.provider.Telephony.SMS_RECEIVED`, priority 999, exported=true):

- разбор `pdus` → `SmsMessage` (строки 25-40); берутся
  `getDisplayOriginatingAddress()` и `getDisplayMessageBody()` **последнего** PDU
  (перезапись в цикле, строки 31-37);
- пустой адрес/тело или выключенный appId 1 → выход (строка 41);
- кадр `0x4D`, `b[1]=1`; при `msg_push` — `y1.b.c().f(1, имяКонтакта|номер, текст)`
  (строки 44-53).

## 2. Исходящие кадры

### 2.1 Кадр-событие 0x4D («notify event»)

Билдер `m1.e.g(int)` (`m1/e.java:55-62`):

| Offset | Значение |
|---|---|
| 0 | `0x4D` (77) |
| 1 | appId (0..16, таблица §3) |
| 2..14 | 0x00 |
| 15 | checksum |

Примечание: `ANALYSIS_INDEX.md` §6 помечает 0x4D как «вызовов не найдено (legacy)» —
это неверно: вызывается из `NotificationService.java:75`, `SmsReceiver.java:46`,
`PhoneStateReceiver.java:40`, `y1/d.java:49`. ACK часов (входящий 0x4D) попадает в
generic-ветку диспетчера (`m1/d.java:193`) и просто транслируется в EventBus —
потребителей в UI не найдено, т.е. подтверждение не используется.

### 2.2 Текстовые кадры 0x70–0x80 (title + text)

Отправитель — очередь в `y1/b.java` (singleton `y1.b.c()`, конструктор-«default»
`y1/b.java:64-71`) + Runnable `y1/a.java` (case 0, строки 38-111). Очередь —
`androidx/appcompat/widget/v0.java` (слитый класс; BLE-часть: `d()` строки 77-90,
`b()` 39-54).

Таблица opcode по appId — массив `{112..127, -128}` (`y1/b.java:68`):

```
b[0] = 0x70 + appId   (appId 0..15 → 0x70..0x7F; appId 16 → 0x80)
```

Сборка строки (`y1/b.java:206-264`, метод `f(appId, title, text)`):

- `getBytes()` без charset — на Android это всегда **UTF-8**;
- title усекается до **48 байт** UTF-8 (по посимвольному подсчёту, строки 216-233);
- итоговая строка: `"title" + ":" + "content"`; если title пуст — только content;
- суммарная длина (title + 1 + content) ограничена **258 байтами** (строки 235-250);
- пустой content → сообщение отбрасывается (строка 209).

Фрагментация (`v0.d()` + `y1/a.java:77-99`): строка кодируется в UTF-8-байты и режется
на куски по **13 байт**; максимум **20 кадров** (`f937a` cap, `v0.java:85-87`). Разрез
байтовый — многобайтовый UTF-8-символ может быть разрезан между кадрами, часы должны
склеивать payload до декодирования.

Формат кадра:

| Offset | Значение |
|---|---|
| 0 | `0x70 + appId` |
| 1 | номер фрагмента (0,1,2,…) или `0x13` (19) — **последний кадр сообщения** |
| 2..14 | 13 байт payload (хвост добит 0x00) |
| 15 | checksum |

Маркировка конца сообщения:

- сообщение из **нескольких** кадров: последний кадр несёт `b[1]=0x13` вместо номера
  (`y1/a.java:85-89`), payload в нём — остаток;
- сообщение из **одного** кадра (≤13 байт): кадр уходит с `b[1]=0`, затем через 50 мс
  отправляется **пустой терминатор** `b[1]=0x13`, payload нулевой — реализовано
  подменой головы очереди сентинелом `"-:-"` (`y1/a.java:60-69`); побочный эффект:
  сообщение, состоящее ровно из строки `"-:-"`, превратится в один терминатор.

Тайминг/надёжность (`y1/a.java:107-110`): интервал 50 мс между кадрами
(`postDelayed(…, 50)`); при неудачной записи (`g1.f.m()` вернул false) счётчик
откатывается и тот же кадр повторяется через 50 мс; при разрыве соединения
(`e.w(null)` == false) обе очереди очищаются (строки 46-51). ACK от часов на текстовые
кадры не ожидается и в `m1/d` не разбирается (opcode 0x70-0x80 входящими не
обрабатываются вообще).

### 2.3 Переключатели уведомлений на часах: 0x60 / 0x61

UI — `RemindActivity`. Билды inline (не через `m1.e`):

Установка (`RemindActivity.java:710-717`): `b[0]=0x60`, `b[1]`=default_remind,
`b[2]`=extend_remind, `b[3]`=other_remind, `b[15]`=checksum. ACK часов — входящий
`0x60` → приложение сохраняет локальные копии строк (`RemindActivity.java:469-483`).

Чтение (`RemindActivity.java:423-432`): `b[0]=0x61`, остальное 0. Ответ — входящий
`0x61`: `b[1..3]` = те же три байта (`m1/d.java:1294-1297` → `RemindActivity.java:485-515`,
конвертация `a2.a.K(int)` = 8-битная бинарная строка, `a2/a.java:355-366`).

Битовые раскладки (строка строится switch[0]→charAt(0)=MSB, `RemindActivity.java:610-698`;
индексы свитчей — `RemindActivity.java:361-387`; проверка — `g1.a.d()`,
`g1/a.java:60-82`):

- `b[1]` default_remind: bit0=Call, bit1=SMS, bit2=QQ, bit3=WeChat, bit4=Twitter,
  bit5=Facebook, bit6=WhatsApp, bit7=Skype;
- `b[2]` extend_remind: bit0=Mail, bit1=TikTok/Douyin, bit2=Instagram, bit3=Line,
  bit4=KakaoTalk, bit5=Telegram, bit6=Viber, bit7=LinkedIn;
- `b[3]` other_remind: используется только **bit1** = «Other» (appId 16,
  `g1/a.java:79` читает charAt(6)); остальные биты UI всегда 0.

Т.е. соответствие appId ↔ бит: appId 0..7 = bit(appId) в b[1]; appId 8..15 = bit(appId-8)
в b[2]; appId 16 = bit1 в b[3].

Важно: эта фильтрация **дублируется на телефоне** — `g1.a.d(appId)` читает локальные
prefs `default_remind`/`extend_remind`/`other_remind` до отправки (§5), по часам и
телефону ходят одни и те же байты.

### 2.4 Флаги устройства, влияющие на push (входящий 0x62)

Ответ конфигурации устройства `0x62` (`m1/d.java:1298-1352`):

- `b[2] == 1` → pref `msg_push_<адрес>` = true — это и есть `g1.a.c()`: разрешение
  слать **текст** уведомлений (иначе только 0x4D-событие);
- `b[6]` — битовое поле (charAt бинарной строки, MSB=charAt(0)): bit0 «outsit_remind»,
  bit1 «bright_switch», bit2 «message_extension», bit3 «find_device»;
- `g1.a.d()` дополнительно требует `f6486e == true`, которое `g1.a.e()`
  (`g1/a.java:84-90`) выставляет как «bit3 байта типа устройства == 0» (инвертировано!).
  Смысл этого гейта из кода не восстанавливается — помечено как неизвестное; факт:
  если bit3 device-type = 1, `d()` всегда false и push полностью выключен.

## 3. AppId → opcode → переключатель

| appId | package(s) | opcode текста | байт/бит свитча | Примечание |
|---|---|---|---|---|
| 0 | (входящий звонок, не package) | 0x70 | b[1] bit0 | имя контакта/номер |
| 1 | SMS (`SmsReceiver`, не package-фильтр) | 0x71 | b[1] bit1 | |
| 2 | com.tencent.mobileqq | 0x72 | b[1] bit2 | title «“QQ”正在运行» игнорируется |
| 3 | com.tencent.mm (WeChat) | 0x73 | b[1] bit3 | |
| 4 | com.twitter.android | 0x74 | b[1] bit4 | |
| 5 | com.facebook.katana / com.facebook.orca | 0x75 | b[1] bit5 | |
| 6 | com.whatsapp | 0x76 | b[1] bit6 | только при непустом title |
| 7 | com.skype.polaris / com.skype.rover | 0x77 | b[1] bit7 | |
| 8 | mail-пакеты: com.android.email, com.htc.android.mail, com.lge.email, com.samsung.android.email.composer, com.google.android.gm, com.tencent.androidqqmail, com.netease.mail, com.yahoo.mobile.client.android.mail, com.microsoft.office.outlook, любой package содержащий «mail» | 0x78 | b[2] bit0 | `NotificationService.java:50` |
| 9 | com.ss.android.ugc.aweme (TikTok/Douyin) | 0x79 | b[2] bit1 | |
| 10 | com.instagram.android | 0x7A | b[2] bit2 | |
| 11 | jp.naver.line.android | 0x7B | b[2] bit3 | |
| 12 | com.kakao.talk | 0x7C | b[2] bit4 | |
| 13 | org.telegram.messenger | 0x7D | b[2] bit5 | |
| 14 | com.viber.voip | 0x7E | b[2] bit6 | |
| 15 | com.linkedin.android | 0x7F | b[2] bit7 | |
| 16 | всё остальное | 0x80 | b[3] bit1 | «Other» |

## 4. Входящие события «часы → телефон»

Диспетчер `m1/d.a(byte[], String)`. Специализированные ветки:

| Opcode | Действие | Код |
|---|---|---|
| 0x29 (41) | **Find phone**: будильник (SoundPool `t1.b`), вибрация `x1.a`, heads-up-уведомление с кнопкой стоп (broadcast `sportPlus_notify_action_alarm_pause` → `g1.f.i()`, `m9.java:32-33`), автостоп через 60 с | `m1/d.java:315-320` → `androidx/appcompat/app/u0.java:34-84` |
| 0x4C (76) | **Спуск затвора камеры**: событие в EventBus; обрабатывает только открытая `CameraActivity` (запускается из `MainActivity` через `q6.java:113`, requestCode 888): запрос permission → `camera.takePicture` | `m1/d.java:432-438` → `CameraActivity.java:357-371` → `u2.java:108-117`. Публикуется **только при `b[1]==1`** — подтверждено байткодом (androguard, `Lm1/d;->a` @0x145e: `if-ne b[1], 1 → return-void` без публикации); в JADX-декомпиляции тело проверки потеряно |
| 0x53 (83) | **Управление музыкой**, `int[]{b[1], b[2], b[3]}` | `m1/d.java:1213-1218` → `u0.java:160-206` → `qa.java:105-129` |
| 0x54 (84) | Запрос геолокации с часов: запуск AMap-локации `g1.f.n(null)` | `m1/d.java:1219-1224`. Ответный кадр с координатами (`m1.e.f()`, opcode 0x54/0xD4, `m1/e.java:30-53`) в этой версии **не имеет call sites** — ответ, видимо, не отправляется (legacy/недоведено) |
| 0x60 (96) | ACK записи переключателей уведомлений | §2.3 |
| 0x61 (97) | Чтение переключателей: `b[1..3]` | §2.3 |
| 0x4D (77) | ACK кадра-события 0x4D — generic-ветка, не используется | `m1/d.java:193` |

Раскладка 0x53 (keycode'ы Android, down+up через `AudioManager.dispatchMediaKeyEvent`;
громкость — `adjustStreamVolume`):

| Поле | Значение | Действие |
|---|---|---|
| b[1] | 1 / 2 | KEYCODE_VOLUME_UP (24) / VOLUME_DOWN (25) |
| b[2] | 1 | «предыдущий трек»: если музыка не активна — сначала MEDIA_PLAY (126), затем MEDIA_PREVIOUS (88); на Meizu повтор через 100 мс |
| b[2] | 2 | «следующий трек»: (126 если не активна) + MEDIA_NEXT (87) |
| b[2] | 3 | MEDIA_FAST_FORWARD (90), только если музыка активна |
| b[2] | 4 | MEDIA_REWIND (89), только если музыка активна |
| b[3] | 1 | MEDIA_PLAY_PAUSE (85) |

Остальные входящие opcode'ы (0x28, 0x55, 0x64, 0x66, отрицательные 0x81…0xE6 и др.) идут
по generic-ветке `m1/d.java:149-202`: без разбора payload кладутся в `Message.what` и
публикуются в EventBus (`a.d.q(message, a3.f.b())`). Потребителей, относящихся к
уведомлениям/звонкам, среди подписчиков (`MainActivity`, `SettingActivity`,
`AboutActivity`, `RemindActivity`, `TimeSettingActivity` и т.д.) для них не найдено.

**Ответов часов на входящий звонок (answer/reject/hangup) в протоколе этой версии
нет**: в коде отсутствуют `TelecomManager`, `endCall`, `answerRingingCall`, обработка
какого-либо opcode под управление телефонией. Часы только оповещаются (0x4D + 0x70).

## 5. Класс настроек `g1.a` (фильтрация на телефоне)

`g1/a.java`:

- `d(appId)` (60-82): false при appId вне 0..16, при `f6486e == false` (гейт §2.4) и
  при пустой строке настройки; иначе бит из `default_remind` (charAt(7-appId)),
  `extend_remind` (charAt(15-appId)) или `other_remind` (charAt(6));
- `c()` (41-46): pref `msg_push_<адрес>` — слать ли текст (устанавливается из 0x62/b[2]);
- локальные строки пишутся из `RemindActivity` при изменении свитчей и из ответов
  0x60/0x61.

## 6. Сводка ограничений

- Только `android.title` + `android.text`; без BigText/картинок/группировки.
- Title ≤ 48 байт UTF-8; «title:text» ≤ 258 байт; ≤ 20 кадров по 13 байт; 50 мс между
  кадрами; один терминатор `b[1]=0x13` на сообщение (см. §2.2).
- Кодировка — `String.getBytes()` платформенного дефолта (на Android = UTF-8);
  усечение посимвольное, суррогатные пары могут быть разрезаны (краевой случай).
- Отправка fire-and-forget: ACK не ждётся; при отказе записи — ретрай того же кадра;
  при дисконнекте очередь текстов очищается.
- Между кадрами 0x4D-события и текстовой очередью нет синхронизации: 0x4D пишется
  немедленно, текст встаёт в очередь (возможна гонка при потоке уведомлений).
- SMS: только последний PDU из массива.
- Гейт `f6486e` (bit3 device-type == 0) может полностью выключать push — при
  реализации на PC проверять ответ 0x62.
