# Provenance и целостность `SportsPlus-1.93.240823.apk`

Пакет: `com.forler.j_style`, versionName `1.93.240823`, versionCode `93`, размер 43 009 899 байт.
Проверки выполнены статически, оригинал не модифицировался. Дата проверки: 2026-12-02.

## 1. Хеши локального файла

Команды:

```bash
sha256sum original/SportsPlus-1.93.240823.apk
sha1sum   original/SportsPlus-1.93.240823.apk
md5sum    original/SportsPlus-1.93.240823.apk
stat -c %s original/SportsPlus-1.93.240823.apk
```

| Алгоритм | Значение |
|---|---|
| SHA-256 | `83e16697789a8ba271aa710166298428e1cd576541e7ff19d4c4e4416aa3b1a1` |
| SHA-1 | `f0646bf747ab32a8ad669f8d1cd9746468a497c3` |
| MD5 | `d4b193b9de5f35ae8d02846a90e446f9` |
| Размер | 43 009 899 байт |

## 2. Подпись (apksigner / keytool)

Команда:

```bash
~/Android/Sdk/build-tools/36.0.0/apksigner verify --print-certs -v original/SportsPlus-1.93.240823.apk
keytool -printcert -jarfile original/SportsPlus-1.93.240823.apk   # перекрёстная проверка v1
```

Результат:

- Подпись валидна по схемам **v1 (JAR), v2, v3**; v3.1/v4 отсутствуют (нормально).
- **Source Stamp присутствует и валиден** (`Verified for SourceStamp: true`) — признак APK, сгенерированного/подписанного инфраструктурой Google Play.
- 1 signer. Сертификат подписи:
  - DN: `CN=Android, OU=Android, O=Google Inc., L=Mountain View, ST=California, C=US` — это **Google Play App Signing** сертификат (ключом владеет Google, а не разработчик).
  - Cert SHA-256: `60:DC:6E:C2:1E:38:D4:B2:9D:0F:E8:B4:60:37:F0:F0:B1:DC:9C:1B:65:4C:DF:C6:D4:68:71:58:84:FA:48:84`
  - Cert SHA-1: `86:3B:80:5C:3E:F1:FC:83:02:92:88:6D:17:0A:37:F9:D8:91:23:9D` (= `863b805c3ef1fc830292886d170a37f9d891239d`)
  - Cert MD5: `CD:82:53:25:5E:31:AD:64:05:EA:87:83:10:26:28:06` (= `cd8253255e31ad6405ea878310262806`)
  - Ключ RSA 4096.
- Source Stamp signer: Google (`CN=Android, ...`), cert SHA-256 `3257d599a49d2c961a471ca9843f59d341a405884583fc087df4237b733bbd6d`, timestamp `1724384989` = **2024-08-23 03:49:49 UTC** — совпадает с датой в versionName (`240823`).
- `keytool -printcert -jarfile` подтвердил тот же Owner и те же SHA-1/SHA-256 сертификата.
- Предупреждения apksigner о неподписанных `META-INF/*.version` — стандартны для APK от Play, на целостность подписанных файлов не влияют.

Важное пересечение с реверсом: SHA-1 сертификата `863b805c…239d` совпадает с константой `sha1final_google` в `libbluetoothJni.so` (анти-тампер проверка в `native init`, см. `reverse/ANALYSIS_INDEX.md` §9). То есть APK подписан именно тем ключом, который прошивка-проверка ожидает как «Google Play signature».

## 3. Внешние источники

### Aptoide (подтверждено, побайтно)

API: `https://ws75.aptoide.com/api/7/app/get?package_name=com.forler.j_style`

- vername `1.93.240823`, vercode `93`, filesize `43009899` — совпадает.
- md5sum `d4b193b9de5f35ae8d02846a90e446f9` — **совпадает с локальным MD5**.
- signature.sha1 `86:3B:80:5C:3E:F1:FC:83:02:92:88:6D:17:0A:37:F9:D8:91:23:9D`, owner `CN=Android, OU=Android, O=Google Inc.` — совпадает.
- malware: rank `TRUSTED`, `thirdparty_validated: {store: "Google Play", date: 2026-10-27}`, `signature_validated: {status: passed, signature_from: market}` — Aptoide подтверждает, что файл получен из Google Play и подпись совпадает с маркетной.

Скачанная копия (легально, публичный CDN Aptoide, без CAPTCHA):

```bash
curl -sL "https://pool.apk.aptoide.com/appupdater/com-forler-j-style-93-77280612-d4b193b9de5f35ae8d02846a90e446f9.apk" \
  -o original/candidates/SportsPlus-1.93.240823-aptoide.apk
```

Результат: `original/candidates/SportsPlus-1.93.240823-aptoide.apk` — 43 009 899 байт, SHA-256 `83e16697…a3b1a1`, **побайтно идентичен** `original/SportsPlus-1.93.240823.apk`.

### Uptodown (метаданные проверены, файл не скачан — Turnstile)

Страница: `https://com-forler-j-style.en.uptodown.com/android` (app id `1000695768`), версия 1.93.240823, download id `1164190536`, `datePublished` 2026-04-20 (дата публикации страницы, не сборки). В истории версий Uptodown есть более новая `1.96.261020` и старая `1.84.220612`.

Метаданные со страницы версии 1.93.240823 (HTML сохранён локально и разобран):

| Поле | Uptodown | Локальный файл |
|---|---|---|
| Версия | 1.93.240823 | 1.93.240823 ✓ |
| Размер | **41.02 MB** (= 43 009 899 байт в MiB: 43009899 / 2²⁰ = 41.016) | 43 009 899 байт ✓ совпадает побайтно по длине |
| SHA-256 | `ff28575ec31511be4c2e242b1570f042d7841b0af9c79a59b9ee51f84d12776d` | `83e16697…a3b1a1` ✗ отличается |

Итог: **длина файлов совпадает до байта, содержимое — нет**. Скачать файл Uptodown для побайтового сравнения нельзя: страница `/android/download/1164190536` отдаётся, но выдача ссылки на файл (`dw.uptodown.com/dwn/...`) защищена **Cloudflare Turnstile** (`challenges.cloudflare.com/turnstile`, колбэк `onDownloadTurnstileAPILoaded` в HTML). Обход CAPTCHA/Turnstile не выполнялся. Wayback Machine снапшотов страницы не имеет; archive.org на момент проверки «Temporarily Offline».

Примечание: slug `sports-plus.en.uptodown.com` не существует (404); корректный slug — `com-forler-j-style.en.uptodown.com`. Анонимный curl на правильный slug работает (HTTP 200).

### APKPure

- Страница `https://apkpure.com/sports+/com.forler.j_style` открывается, но метаданные версий подгружаются JS; прямое скачивание `https://d.apkpure.com/b/APK/com.forler.j_style?version=latest` → HTTP 403 (Cloudflare). Файл не получен.

### Google Play

- Страница `play.google.com/store/apps/details?id=com.forler.j_style` из этой сети не открылась (network error). Google Play в любом случае не публикует хеши файлов. Косвенное подтверждение происхождения из Play: Google Play App Signing сертификат + Source Stamp + вердикт Aptoide `signature_from: market`.

### Softonic

- `https://sports.softonic.com.br/android` перечисляет версию `1.93.240823`, размер `43.01 MB` — совпадает с локальным размером (43 009 899 B ≈ 43.01 MB). Хеши на странице не публикуются; страница за browser-check, файл не скачивался.

## 4. Вывод

1. Локальный `original/SportsPlus-1.93.240823.apk` **цел и подлинен**: подпись валидна (v1/v2/v3 + Source Stamp), подписан Google Play App Signing ключом, и его байты **полностью совпадают** с копией Aptoide, которую Aptoide независимо завалидировал как файл из Google Play (`signature_from: market`, `thirdparty_validated: Google Play`). Скачанная копия сохранена в `original/candidates/` как независимый эталон.
2. Расхождение с SHA-256 Uptodown (`ff28575e…2776d`) **не является признаком порчи или подмены локального файла**. Проверенные факты: файлы одной версии (1.93.240823) и **одинаковой длины до байта** (43 009 899), но разного содержимого. Наиболее вероятное объяснение — Uptodown хранит **другую генерацию того же билда, выданную Google Play**: Play генерирует APK из AAB заново при каждой выдаче, и Source Stamp / блок подписи v2 содержат timestamp фиксированной длины — байты меняются, длина файла остаётся той же, подписанное содержимое идентично. Альтернативы (перепаковка Uptodown, иной набор split'ов) тоже возможны. Какая именно причина — **неизвестно**: файл Uptodown не получен (Cloudflare Turnstile на скачивании, обход не выполнялся). Проверка на будущее: скачать файл Uptodown вручную и сравнить signer cert SHA-256 — если он равен `60dc6ec2…fa4884`, различие только в упаковке/генерации; дополнительно можно сравнить содержимое ZIP-записей (`unzip -l`, CRC32 по файлам) — при совпадении CRC всех записей файлы эквивалентны по содержимому.
3. Для дальнейшей работы эталонные хеши: файл SHA-256 `83e16697…a3b1a1`, сертификат SHA-256 `60dc6ec2…fa4884` / SHA-1 `863b805c…239d` / MD5 `cd8253255e31ad6405ea878310262806`.

## 5. Артефакты

- `original/SportsPlus-1.93.240823.apk` — оригинал, не изменён.
- `original/candidates/SportsPlus-1.93.240823-aptoide.apk` — эталонная копия с Aptoide (SHA-256 совпадает с оригиналом).
- `original/PROVENANCE.md` — этот отчёт.
