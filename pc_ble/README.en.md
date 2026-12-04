# pc_ble — BLE Sports+/Skmei diagnostics and protocol tool

**[Русская версия → README.md](README.md) | [中文版 → README.zh.md](README.zh.md)**

A self-contained Linux CLI in Python using Bleak/BlueZ for BLE diagnostics and
working with the Sports+ protocol (16-byte frames):

- scanning with name, MAC, RSSI, manufacturer data, service data and service
  UUIDs;
- device selection via `--address`, `--name`, `--index` or interactively;
- read-only GATT connection;
- full list of services / characteristics / descriptors, their properties and
  values;
- machine-readable JSON and a text report;
- notify/indicate subscription with a hex dump of incoming packets;
- heuristic detection of Sports+ candidates (service `fff0` or a Skmei/Sports+
  name);
- protocol commands (`send`, `write`, `listen`): building/parsing 16-byte
  frames with strict checksum validation, decoding watch responses, a JSONL
  TX/RX log for comparison with packet captures.

Files:

- `sportsplus_ble.py` — the CLI (scan / inspect / send / write / listen);
- `sportsplus_protocol.py` — a pure protocol module: frames, checksum, BCD,
  outbound command builders, inbound decoder, command registry. Byte-for-byte
  identical to the Dart codec in `sportplus_flutter/lib/core/protocol`
  (verified by cross-running all shared builders).

## Requirements

- Linux with BlueZ and an enabled adapter;
- Python 3.10+;
- access to the BlueZ system D-Bus. Usually membership in the `bluetooth`
  group is enough; `sudo` is not needed for scanning.
- The `bluetoothctl` utility is handy for checking the adapter.

Adapter check:

```bash
bluetoothctl show
```

The output should contain `Powered: yes`.

## Installation

```bash
cd pc_ble
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
chmod +x sportsplus-ble
```

`Bleak` is installed locally into `pc_ble/.venv`; the system Python is left
untouched.

## Quick start

```bash
cd pc_ble

# 1. Scan for 15 seconds, output to the terminal + JSON/TXT into output/
./sportsplus-ble scan --duration 15

# 2. Interactive device selection from a fresh scan and GATT read
./sportsplus-ble inspect

# Or a device from the last scan by index
./sportsplus-ble inspect --index 0

# Or directly by MAC
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF

# Or by part of the name; if several match, a picker is shown
./sportsplus-ble inspect --name Skmei
```

All commands print the report to stdout. By default JSON and TXT are saved
into `pc_ble/output/`; the paths are printed to stderr. `--no-save` disables
file output.

## Scanning

```bash
./sportsplus-ble scan --duration 20
./sportsplus-ble scan --duration 30 --named-only
./sportsplus-ble scan --min-rssi -85
./sportsplus-ble scan --service-uuid fff0
./sportsplus-ble scan --name-contains SKMEI --duration 30
./sportsplus-ble scan --json /tmp/scan.json --report /tmp/scan.txt
```

What goes into the JSON:

- `address`, `name`, `local_name`, `rssi`, `tx_power`;
- `manufacturer_data` with company ID and the full hex;
- `service_data` with UUIDs and hex;
- `service_uuids`, discovery count, last packet time;
- `likely_sportsplus` and `candidate_reasons`.

A device index is its position in the RSSI-sorted list of the last scan. The
scan is cached in `pc_ble/.last_scan.json` for 15 minutes; `inspect --index`
uses exactly that cache.

## Reading GATT

```bash
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF --no-read-values
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF --no-read-descriptors
```

The output and JSON contain:

- service UUID, handle, description;
- characteristic UUID, handle, service UUID, properties;
- values of all readable characteristics;
- descriptor UUIDs, handles and values; read errors are recorded separately;
- MTU and connection state;
- whether a Sports+ profile was found (`service fff0`, `char fff6/fff7`);
- individual operation errors do not abort the whole report.

Some characteristics and descriptors may require encryption, bonding or a
prior handshake. In that case the report will contain `read_error`, while all
other data is still saved.

## Notify / indicate and hex dump

```bash
./sportsplus-ble inspect --index 0 --watch 20
./sportsplus-ble inspect --name SKMEI --watch 30
```

During `--watch` the tool subscribes to all characteristics with
`notify`/`indicate`. Incoming packets are printed immediately:

```text
[    0.417s] NOTIFY   0000fff7-0000-1000-8000-00805f9b34fb handle=0x0021 len= 12  AA 55 01 ... |.U..|
```

Events are also saved to JSON (`notifications.events`) with UTC time,
monotonic offset, UUID, handle, type, length and hex.

Subscribing may involve the standard CCCD (Client Characteristic Configuration
Descriptor) write performed by BlueZ/Bleak. This is not a watch protocol
command. With `--watch 0` (the default) there is no subscription and no CCCD
write.

## Sports+ profile

- service UUID `0000fff0-0000-1000-8000-00805f9b34fb`;
- characteristic `fff6` for writing;
- characteristic `fff7` for notify.

All protocol frames are exactly 16 bytes: `b[0]` is the opcode, `b[15]` is the
checksum (sum of bytes 0..14 modulo 256), dates/times are BCD, multi-byte
integers are big-endian.

## Protocol commands (writing to the watch)

`send`, `write` and `listen` use the same device selection model as `inspect`
(`--address` / `--name` / `--index` / interactive). Extra safeguards for
writing:

- the device MAC and the hex of every frame are always printed before sending;
- without `--yes` an interactive confirmation (`yes`) is required; in
  non-interactive mode the command is rejected without `--yes`;
- `--dry-run` shows MAC + hex and writes JSONL without connecting to the
  device;
- writing happens only if the device has the `fff6` characteristic
  (preferably in the `fff0` service), otherwise the command is rejected;
- every frame is re-validated before sending (16 bytes + checksum);
- all TX/RX hex and decoded events go to JSONL (default
  `output/session_<UTC>_<MAC>.jsonl`, `--jsonl PATH`, `--no-jsonl`).

### send — named commands

```bash
# Preview without sending
./sportsplus-ble send battery --address AA:BB:CC:DD:EE:FF --dry-run

# Time sync (0x01, local PC time, BCD)
./sportsplus-ble send sync-time --address AA:BB:CC:DD:EE:FF

# Queries (do not change watch settings)
./sportsplus-ble send battery --index 0          # 0x13 battery level
./sportsplus-ble send device-config --index 0    # 0x62 type/configuration
./sportsplus-ble send firmware --index 0         # 0x27 firmware version
./sportsplus-ble send alarm --index 0            # 0x24 all three alarms
./sportsplus-ble send alarm --alarm-index 1 ...  # 0x24 a single alarm
./sportsplus-ble send sleep-window|sedentary|hr-window|reminders|brightness ...

# History
./sportsplus-ble send history-summary --day 0 ...  # 0x07 sport summary (0..14)
./sportsplus-ble send history-sport --day 1 ...    # 0x43 detailed sport (0..14)
./sportsplus-ble send history-heart --day 0 ...    # 0x50 detailed heart rate (0..6)
./sportsplus-ble send hr-history ...               # 0x56 brief heart rate history

# Realtime: 0x55 starts a stream of 0x09 frames (steps/HR/calories/distance)
./sportsplus-ble send realtime --wait 30 ...

# Writing commands (change watch state — use deliberately and confirm)
./sportsplus-ble send find-device ...
./sportsplus-ble send set-alarm --alarm-id 1 --time 07:30 --days mon,tue,wed,thu,fri ...
./sportsplus-ble send push --app-id 16 --text "Hello" ...   # experimental
```

Push (`0x70+appId`) uses Sports+ fragmentation: the text is split into packets
of 13 bytes (≤258 bytes, ≤20 packets); in a multi-packet message the last
packet carries number `0x13`, while a single-packet message (≤13 bytes) is
sent as frame number 0 **plus an empty terminator** with `b[1]=0x13`.

`--wait SEC` (default 5) — how long to listen for responses after sending;
received frames are decoded (battery %, realtime, alarms, windows,
configuration, wrist-up-to-wake 0x4E, history slots) and land in stdout and
JSONL.

### write — an arbitrary hex frame

```bash
./sportsplus-ble write '07 00 00 00 00 00 00 00 00 00 00 00 00 00 00 07' \
    --address AA:BB:CC:DD:EE:FF --dry-run
```

Hex is accepted in the formats `01 26 12`, `01:26:12`, `0x01,0x26`, `0126 12`.
The frame is strictly validated: exactly 16 bytes and a correct checksum,
otherwise the command is rejected before any connection.

### listen — decoding notifications

```bash
./sportsplus-ble listen --index 0 --duration 60
```

Subscribes only to `fff7` (the protocol channel) and writes nothing to the
watch. Every received frame is printed decoded and written to JSONL together
with the raw hex; frames with a bad checksum are marked `invalid` rather than
silently dropped.

### JSONL format

One line is one event with a UTC `ts` timestamp:

```json
{"ts": "...", "kind": "session_start", "command": "send battery", "address": "...", "frames": [...]}
{"ts": "...", "kind": "tx", "address": "...", "label": "0x13 battery query", "hex": "1300...0013", "hex_spaced": "13 00 ... 13"}
{"ts": "...", "kind": "rx", "address": "...", "decoded": {"type": "battery", "opcode_hex": "0x13", "percent": 70, "hex": "1307..."}}
```

`kind`: `session_start`, `connected`, `tx`, `rx`, `disconnected`, `aborted`.
`decoded` is the same dictionary returned by
`sportsplus_protocol.decode_frame`.

## Verified on device: Skmei 1301 (2026-12-02)

Skmei 1301 watches advertise as **XWatch** and are immediately visible by the
`fff0` service in the advertisement — `--service-uuid fff0` or the
`Candidate: YES` column in the scan identify them without guessing by name. A
live run of the full cycle (scan → inspect → sync-time → queries → history)
completed without CLI errors; a detailed report with raw frames is in
`SKMEI_1301_LIVE.md`, JSONL sessions are in
`output/session_20261202T*_0055445B50D8.jsonl`.

Actual firmware quirks (keep in mind when interpreting the output):

- GATT: `fff6` = read+write (reading is rejected with error `0x80` — this is
  normal), `fff7` = notify, MTU 23; no spontaneous notifications (verified
  with 45 s of listen).
- `send sync-time` (0x01) after connecting is enough — history
  (`history-summary`/`history-sport`/`history-heart`) is served without the
  full app handshake (0x02/0x0B/0x0F/0x37 are not required).
- `battery` (0x13), `firmware` (0x27), `device-config` (0x62), `hr-history`
  (0x56) respond with a zero-payload echo of the query: battery 0 %, zero
  version, type 0. This is firmware behavior, not a decoder error.
- `realtime` (0x55) is acknowledged, but the `0x09` frame stream does not run
  without the heart-rate sensor touching skin (waiting up to 60 s yields
  nothing).
- `history-sport` returns exactly 96 frames (slots 0..95, marker
  `b[1]=0xF0`); the sleep nibbles are always 0 on this firmware, which the
  decoder honestly shows as "deep 15 min" in every slot — there is no real
  sleep data in the frames.

## Safety and limitations

- Connecting happens only via an explicit `--address/--name/--index` or after
  an interactive choice; there is no automatic connection to all found
  devices.
- `scan` and `inspect` perform no application-level writes to the watch;
  `listen` writes only the standard CCCD for the subscription (via
  BlueZ/Bleak).
- `send`/`write` are the only commands that write to `fff6`. They require an
  explicit device selection, print MAC + hex, ask for confirmation and have
  `--dry-run`. Do not point them at other people's devices.
- The tool performs no pairing/bonding and changes no settings beyond the
  explicitly requested writing commands (`sync-time`, `set-alarm`,
  `find-device`, `realtime`, `push`).
- Do not connect to other people's known devices (headphones, keyboards,
  sensors), even if they are visible in the scan.
- `--watch` and `listen` are intentionally opt-in.

## JSON format

Root:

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

For `inspect` there are additionally `target`, `connection`, `gatt` and
`notifications`. The JSON is meant for further processing by scripts; the text
report is a human-readable copy.

## Troubleshooting

- `No Bluetooth adapters found` — check `bluetoothctl show`, adapter power and
  D-Bus access.
- `org.bluez.Error.NotReady` — the adapter is off or still initializing.
- `InProgress`/`AlreadyExists` — retry after the previous scan finishes or
  disconnect the device from the other client.
- Device not visible — the watch must be awake and not connected to a phone;
  increase `--duration` and check `--named-only`/filters.
- No packets during `--watch` — not all characteristics allow notify without a
  handshake; this is expected and recorded in `notifications.failed`.
