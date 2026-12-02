#!/usr/bin/env python3
"""Sports+ (Skmei) BLE protocol: 16-byte frames, builders, decoders.

Byte-level port of the reverse-engineered protocol:

- frame/checksum: ``reverse/jadx-1.93.240823/sources/m1/e.java`` (``u()``,
  lines 235-241) and ``m1/d.java:118-145``;
- outgoing builders: ``m1/e.java`` and inline assembly in ``g1/f.java``,
  ``m1/a.java``, ``MainActivity.java`` (see ``reverse/protocol/outgoing.md``);
- incoming dispatch/parsers: ``m1/d.java`` and ``m1/c.java``
  (see ``reverse/protocol/incoming.md``);
- mirrors the verified Dart codec in
  ``sportplus_flutter/lib/core/protocol``.

Multi-byte integers are big-endian (``a2.a.t0``, ``a2/a.java:1551``:
``(b[0]<<24 >>> 8) | ((b[1]<<8) & 0xFF00) | (b[2] & 0xFF)``), dates and
times are BCD (decimal digits in hex nibbles).
"""

from __future__ import annotations

import re
from datetime import datetime
from typing import Any, Iterable

FRAME_LENGTH = 16
CHECKSUM_INDEX = 15
MAX_PAYLOAD = CHECKSUM_INDEX - 1  # bytes 1..14

SPORTS_SERVICE_UUID = "0000fff0-0000-1000-8000-00805f9b34fb"
WRITE_CHAR_UUID = "0000fff6-0000-1000-8000-00805f9b34fb"
NOTIFY_CHAR_UUID = "0000fff7-0000-1000-8000-00805f9b34fb"


class ProtocolError(ValueError):
    """Invalid frame, hex input or builder argument."""


# ---------------------------------------------------------------------------
# Frame primitives
# ---------------------------------------------------------------------------

def frame_checksum(data: bytes | bytearray | list[int]) -> int:
    """Checksum: sum of bytes 0..14 modulo 256 (`m1/e.java:235-241`)."""
    total = 0
    for byte in list(data)[:CHECKSUM_INDEX]:
        total = (total + (byte & 0xFF)) & 0xFF
    return total


def build_frame(opcode: int, payload: bytes | Iterable[int] = b"") -> bytes:
    """Assemble a 16-byte frame: opcode, payload from byte 1, checksum at 15."""
    if not 0 <= opcode <= 0xFF:
        raise ProtocolError(f"opcode must be 0..255, got {opcode}")
    payload = bytes(payload)
    if len(payload) > MAX_PAYLOAD:
        raise ProtocolError(
            f"payload is {len(payload)} bytes, maximum is {MAX_PAYLOAD}"
        )
    frame = bytearray(FRAME_LENGTH)
    frame[0] = opcode
    frame[1 : 1 + len(payload)] = payload
    frame[CHECKSUM_INDEX] = frame_checksum(frame)
    return bytes(frame)


def has_valid_checksum(frame: bytes | bytearray | list[int]) -> bool:
    """Strict check: exactly 16 bytes and matching checksum (`m1/d.java:126-142`)."""
    if len(frame) != FRAME_LENGTH:
        return False
    return frame_checksum(frame) == frame[CHECKSUM_INDEX] & 0xFF


def validate_frame(frame: bytes | bytearray | list[int]) -> bytes:
    """Return the frame as bytes or raise ProtocolError (strict 16-byte check)."""
    frame = bytes(frame)
    if len(frame) != FRAME_LENGTH:
        raise ProtocolError(f"frame must be {FRAME_LENGTH} bytes, got {len(frame)}")
    if not has_valid_checksum(frame):
        raise ProtocolError(
            f"bad checksum: expected 0x{frame_checksum(frame):02X}, "
            f"got 0x{frame[CHECKSUM_INDEX]:02X}"
        )
    return frame


def frame_to_hex(frame: bytes | bytearray | list[int]) -> str:
    """Spaced uppercase hex, e.g. '01 26 12 ...'."""
    return " ".join(f"{byte & 0xFF:02X}" for byte in frame)


_HEX_TOKEN_RE = re.compile(r"^(?:0[xX])?([0-9a-fA-F]{1,2})$")


def parse_hex(text: str) -> bytes:
    """Parse hex text into bytes.

    Accepts '01 26 12', '01:26:12', '0x01,0x26', '0126 12' and newlines.
    A contiguous run of hex digits is split into byte pairs.
    """
    cleaned = re.sub(r"[,;:\s]+", " ", text.strip())
    data = bytearray()
    for token in cleaned.split(" "):
        if not token:
            continue
        match = _HEX_TOKEN_RE.match(token)
        if match:
            data.append(int(match.group(1), 16))
            continue
        compact = token[2:] if token.lower().startswith("0x") else token
        if len(compact) % 2 != 0 or not re.fullmatch(r"[0-9a-fA-F]+", compact):
            raise ProtocolError(f"cannot parse hex token {token!r}")
        data.extend(bytes.fromhex(compact))
    if not data:
        raise ProtocolError("empty hex input")
    return bytes(data)


def parse_frame_hex(text: str) -> bytes:
    """Parse hex text and strictly validate it as one 16-byte frame."""
    return validate_frame(parse_hex(text))


# ---------------------------------------------------------------------------
# BCD and integer helpers
# ---------------------------------------------------------------------------

def bcd_encode(value: int) -> int:
    """Decimal 0..99 -> BCD byte (`a2.a.o0` + `a2.a.J`)."""
    if not 0 <= value <= 99:
        raise ProtocolError(f"BCD value must be 0..99, got {value}")
    return ((value // 10) << 4) | (value % 10)


def bcd_decode(byte: int) -> int:
    """BCD byte -> decimal (`Integer.valueOf(hex)` in `m1/c.java`)."""
    byte &= 0xFF
    return (byte >> 4) * 10 + (byte & 0x0F)


def u24be(data: bytes, offset: int) -> int:
    """24-bit big-endian read (`a2.a.t0`, `a2/a.java:1551`)."""
    return ((data[offset] & 0xFF) << 16) | ((data[offset + 1] & 0xFF) << 8) | (data[offset + 2] & 0xFF)


def u16be(data: bytes, offset: int) -> int:
    return ((data[offset] & 0xFF) << 8) | (data[offset + 1] & 0xFF)


def u16le(data: bytes, offset: int) -> int:
    return (data[offset] & 0xFF) | ((data[offset + 1] & 0xFF) << 8)


def s8(byte: int) -> int:
    byte &= 0xFF
    return byte - 256 if byte > 127 else byte


# ---------------------------------------------------------------------------
# Outgoing command builders (phone -> watch, written to characteristic fff6)
# ---------------------------------------------------------------------------

LANGUAGE_CODES = {
    "zh-cn": 0, "zh-tw": 1, "en": 2, "ar": 3, "de": 4, "ru": 5,
    "fr": 6, "ko": 7, "pt": 8, "ja": 9, "es": 10, "it": 11,
}


def cmd_set_time(moment: datetime | None = None) -> bytes:
    """0x01 - set date/time, BCD YY MM DD hh mm ss (`m1/e.java:171-184`)."""
    moment = moment or datetime.now()
    if not 2000 <= moment.year <= 2099:
        raise ProtocolError("year must be 2000..2099")
    return build_frame(0x01, [
        bcd_encode(moment.year - 2000),
        bcd_encode(moment.month),
        bcd_encode(moment.day),
        bcd_encode(moment.hour),
        bcd_encode(moment.minute),
        bcd_encode(moment.second),
    ])


def cmd_set_user_profile(
    sex: int, age: int, height_cm: int, weight_kg: int, language: int = 2
) -> bytes:
    """0x02 - user profile + language (`m1/e.java:195-233`)."""
    for name, value in (("sex", sex), ("age", age), ("height", height_cm),
                        ("weight", weight_kg), ("language", language)):
        if not 0 <= value <= 0xFF:
            raise ProtocolError(f"{name} must be 0..255, got {value}")
    return build_frame(0x02, [sex, age, height_cm, weight_kg, language])


def cmd_request_sport_summary(day: int) -> bytes:
    """0x07 - sport summary for 'day days ago', 0..14 (`g1/f.java:298-305`)."""
    if not 0 <= day <= 14:
        raise ProtocolError("summary day must be 0..14")
    return build_frame(0x07, [day])


def cmd_set_step_goal(steps: int) -> bytes:
    """0x0B - step goal, uint32 big-endian at bytes 2..5 (`m1/e.java:123-137`)."""
    if not 0 <= steps <= 0xFFFFFFFF:
        raise ProtocolError("step goal must be 0..0xFFFFFFFF")
    return build_frame(0x0B, [
        0,
        (steps >> 24) & 0xFF,
        (steps >> 16) & 0xFF,
        (steps >> 8) & 0xFF,
        steps & 0xFF,
    ])


def cmd_set_distance_unit(unit: int) -> bytes:
    """0x0F - distance unit: 0 = km, 1 = mile (`m1/e.java:87-94`)."""
    if unit not in (0, 1):
        raise ProtocolError("distance unit must be 0 (km) or 1 (mile)")
    return build_frame(0x0F, [unit])


def cmd_set_alarm(alarm_id: int, week_mask: int, hour: int, minute: int) -> bytes:
    """0x23 - set alarm (`m1/e.java:64-85`).

    alarm_id is 1-based (byte 1 = id - 1). week_mask: bit 7 -> byte 2
    (on/off flag position), bit 6 -> byte 5 (Sunday), bits 5..0 -> bytes
    11, 10, 9, 8, 7, 6 (Sat..Mon). Bytes 3/4 are BCD hour/minute.
    """
    if not 1 <= alarm_id <= 3:
        raise ProtocolError("alarm id must be 1..3 (watch has three alarms)")
    if not 0 <= week_mask <= 0xFF:
        raise ProtocolError("week mask must be 0..255")
    return build_frame(0x23, [
        alarm_id - 1,
        (week_mask >> 7) & 1,
        bcd_encode(hour),
        bcd_encode(minute),
        (week_mask >> 6) & 1,  # Sunday    -> byte 5
        week_mask & 1,         # Monday    -> byte 6
        (week_mask >> 1) & 1,  # Tuesday   -> byte 7
        (week_mask >> 2) & 1,  # Wednesday -> byte 8
        (week_mask >> 3) & 1,  # Thursday  -> byte 9
        (week_mask >> 4) & 1,  # Friday    -> byte 10
        (week_mask >> 5) & 1,  # Saturday  -> byte 11
    ])


def alarm_week_mask(enabled: bool, days: Iterable[str]) -> int:
    """Build the 8-bit alarm mask from an enabled flag and weekday names."""
    mask = 0x80 if enabled else 0
    bit_for_day = {"sun": 6, "mon": 0, "tue": 1, "wed": 2,
                   "thu": 3, "fri": 4, "sat": 5}
    for day in days:
        key = day.strip().lower()[:3]
        if key not in bit_for_day:
            raise ProtocolError(f"unknown weekday {day!r}")
        mask |= 1 << bit_for_day[key]
    return mask


def cmd_read_alarm(index: int) -> bytes:
    """0x24 - read alarm by index 0..2 (`m1/e.java:21-28`)."""
    if not 0 <= index <= 2:
        raise ProtocolError("alarm index must be 0..2")
    return build_frame(0x24, [index])


def _time_window(opcode: int, enabled: bool, start_hour: int, start_minute: int,
                 end_hour: int, end_minute: int) -> bytes:
    return build_frame(opcode, [
        1 if enabled else 0,
        bcd_encode(start_hour),
        bcd_encode(start_minute),
        bcd_encode(end_hour),
        bcd_encode(end_minute),
    ])


def cmd_set_sedentary(enabled: bool, start_hour: int, start_minute: int,
                      end_hour: int, end_minute: int) -> bytes:
    """0x25 - sedentary reminder window (`m1/e.java:139-153`)."""
    return _time_window(0x25, enabled, start_hour, start_minute, end_hour, end_minute)


def cmd_set_sleep_window(enabled: bool, start_hour: int, start_minute: int,
                         end_hour: int, end_minute: int) -> bytes:
    """0x32 - sleep window (`m1/e.java:155-169`)."""
    return _time_window(0x32, enabled, start_hour, start_minute, end_hour, end_minute)


def cmd_set_hr_window(enabled: bool, start_hour: int, start_minute: int,
                      end_hour: int, end_minute: int) -> bytes:
    """0x51 - automatic heart-rate measurement window (`m1/e.java:96-110`)."""
    return _time_window(0x51, enabled, start_hour, start_minute, end_hour, end_minute)


def cmd_request_sedentary() -> bytes:
    """0x26 - read sedentary settings (`OutsitRemidnActivity.java:150-153`)."""
    return build_frame(0x26)


def cmd_request_firmware() -> bytes:
    """0x27 - firmware version/date (`AboutActivity.java:191-194`)."""
    return build_frame(0x27)


def cmd_find_device() -> bytes:
    """0x28 - make the watch vibrate/ring (`SettingActivity.java:616-619`)."""
    return build_frame(0x28)


def cmd_request_sleep_window() -> bytes:
    """0x33 - read sleep window (`SleepTimeSettingActivity.java:149-152`)."""
    return build_frame(0x33)


def cmd_set_time_format(fmt: int) -> bytes:
    """0x37 - 0 = 12H, 1 = 24H (`m1/e.java:186-193`)."""
    if fmt not in (0, 1):
        raise ProtocolError("time format must be 0 (12H) or 1 (24H)")
    return build_frame(0x37, [fmt])


def cmd_request_detail_sport(day: int) -> bytes:
    """0x43 - detailed sport history, day 0..14 (`g1/f.java:260-267`)."""
    if not 0 <= day <= 14:
        raise ProtocolError("detail sport day must be 0..14")
    return build_frame(0x43, [day])


def cmd_notify_event(app_id: int) -> bytes:
    """0x4D - notification event for app id 0..16 (`m1/e.java:55-62`)."""
    if not 0 <= app_id <= 16:
        raise ProtocolError("app id must be 0..16")
    return build_frame(0x4D, [app_id])


def cmd_request_brightness() -> bytes:
    """0x4E - read 'wrist-up to wake' state (`SettingActivity.java:435-438`)."""
    return build_frame(0x4E)


def cmd_request_detail_heart(day: int) -> bytes:
    """0x50 - detailed heart-rate history, day 0..6 (`g1/f.java:226-233`)."""
    if not 0 <= day <= 6:
        raise ProtocolError("detail heart day must be 0..6")
    return build_frame(0x50, [day])


def cmd_request_hr_window() -> bytes:
    """0x52 - read HR measurement window (`HeartrateMonitorActivity.java:150-153`)."""
    return build_frame(0x52)


def cmd_start_realtime() -> bytes:
    """0x55 - start realtime measurement; data arrives as 0x09 frames
    (`MainActivity.java:3771-3774`)."""
    return build_frame(0x55)


def cmd_request_hr_history() -> bytes:
    """0x56 - short heart-rate history, 15 frames x 2 records
    (`MainActivity.java:4021-4024`)."""
    return build_frame(0x56)


def cmd_set_reminders(mask_default: int, mask_extend: int, mask_other: int) -> bytes:
    """0x60 - notification switches, three 8-bit masks
    (`RemindActivity.java:710-716`)."""
    for name, value in (("default", mask_default), ("extend", mask_extend),
                        ("other", mask_other)):
        if not 0 <= value <= 0xFF:
            raise ProtocolError(f"{name} mask must be 0..255, got {value}")
    return build_frame(0x60, [mask_default, mask_extend, mask_other])


def cmd_request_reminders() -> bytes:
    """0x61 - read notification switches (`RemindActivity.java:427-430`)."""
    return build_frame(0x61)


def cmd_request_device_config() -> bytes:
    """0x62 - device type/configuration query (`m1/a.java:57-60`)."""
    return build_frame(0x62)


def cmd_request_battery() -> bytes:
    """0x13 - battery level query (`MainActivity.java:3687-3690`)."""
    return build_frame(0x13)


def cmd_push_text(app_id: int, text: str) -> list[bytes]:
    """0x70+appId - push notification text, 13-byte packets (`y1/a.java:77-110`).

    Termination mirrors the original queue (`y1/a.java:52-110`,
    `reverse/protocol/outgoing.md` §6.2): a multi-packet message marks its
    last data packet with packet number 0x13 instead of the number; a
    single-packet message (<= 13 bytes) goes out with number 0 followed by
    an empty terminator packet (0x13, no payload). A message consisting of
    exactly "-:-" collapses to one terminator (queue-head sentinel
    substitution in the original). 258 bytes / 13 = 20 packets max, which
    matches the original 20-frame cap (`v0.java:85-87`).
    """
    if not 0 <= app_id <= 16:
        raise ProtocolError("app id must be 0..16")
    opcode = 0x70 + app_id if app_id <= 15 else 0x80
    data = text.encode("utf-8")
    if len(data) > 258:
        raise ProtocolError("push text is limited to 258 bytes by the original app")
    terminator = build_frame(opcode, bytes([0x13]))
    if data == b"-:-":
        return [terminator]
    chunks = [data[i : i + 13] for i in range(0, len(data), 13)]
    if not chunks:
        return [terminator]
    if len(chunks) == 1:
        return [build_frame(opcode, bytes([0]) + chunks[0]), terminator]
    frames = [
        build_frame(opcode, bytes([number]) + chunk)
        for number, chunk in enumerate(chunks[:-1])
    ]
    frames.append(build_frame(opcode, bytes([0x13]) + chunks[-1]))
    return frames


# ---------------------------------------------------------------------------
# Incoming frame decoding (watch -> phone, notifications on fff7)
# ---------------------------------------------------------------------------

ACK_OPCODES = {0x01, 0x02, 0x0B, 0x0F, 0x0E, 0x23, 0x25, 0x28, 0x32,
               0x37, 0x4D, 0x51, 0x55, 0x60, 0x64, 0x66}

PARAM_OPCODES = {0x26: "sedentary", 0x33: "sleep_window", 0x52: "hr_window"}


def _base_event(frame: bytes) -> dict[str, Any]:
    return {
        "opcode": frame[0],
        "opcode_hex": f"0x{frame[0]:02X}",
        "hex": frame.hex(),
        "hex_spaced": frame_to_hex(frame),
        "valid_checksum": has_valid_checksum(frame),
    }


def decode_frame(frame: bytes | bytearray | list[int], strict: bool = False) -> dict[str, Any]:
    """Decode one incoming frame into a JSON-serialisable event dict.

    Mirrors `m1/d.java` dispatch and `m1/c.java` parsers. Frames with a bad
    length/checksum are returned as ``type='invalid'`` events (the original
    app still publishes most of them); with ``strict=True`` a ProtocolError
    is raised instead.
    """
    raw = bytes(frame)
    if len(raw) != FRAME_LENGTH:
        if strict:
            raise ProtocolError(f"frame must be {FRAME_LENGTH} bytes, got {len(raw)}")
        return {"type": "invalid", "reason": f"length {len(raw)} != {FRAME_LENGTH}",
                "hex": raw.hex(), "hex_spaced": frame_to_hex(raw),
                "valid_checksum": False}
    if not has_valid_checksum(raw):
        if strict:
            raise ProtocolError("bad checksum")
        event = _base_event(raw)
        event.update({"type": "invalid", "reason": "checksum"})
        return event

    event = _base_event(raw)
    opcode = raw[0]

    if opcode in ACK_OPCODES:
        event.update({"type": "ack"})
        return event

    if opcode in PARAM_OPCODES:
        values = [raw[i] for i in range(1, 6)]
        event.update({
            "type": "params",
            "params": PARAM_OPCODES[opcode],
            "enabled": values[0],
            "start": f"{bcd_decode(values[1]):02d}:{bcd_decode(values[2]):02d}",
            "end": f"{bcd_decode(values[3]):02d}:{bcd_decode(values[4]):02d}",
            "values_hex": [f"{v:02X}" for v in values],
        })
        return event

    if opcode == 0x07:
        part = raw[1]
        if part in (0, 1):
            event.update({"type": "sport_summary_part", "part": part,
                          "day_index": raw[2]})
            if part == 0:
                has_date = raw[3] != 0 or raw[4] != 0 or raw[5] != 0
                event.update({
                    "date": (f"20{bcd_decode(raw[3]):02d}-{bcd_decode(raw[4]):02d}-"
                             f"{bcd_decode(raw[5]):02d}") if has_date else None,
                    "steps": u24be(raw, 6),
                    "reserved_9_11": u24be(raw, 9),
                    "calorie_raw": u24be(raw, 12),
                })
            else:
                event.update({
                    "distance_raw": u24be(raw, 6),
                    "sport_time": u16be(raw, 9),
                })
            return event
        event.update({"type": "unknown"})
        return event

    if opcode == 0x09:
        event.update({
            "type": "realtime",
            "steps": u24be(raw, 1),
            "heart_rate": raw[6],
            "calorie_raw": u24be(raw, 7),
            "distance_raw": u24be(raw, 10),
            "sport_time": u16be(raw, 13),
        })
        return event

    if opcode == 0x13:
        event.update({"type": "battery", "raw_level": raw[1],
                      "percent": raw[1] * 10})
        return event

    if opcode == 0x24:
        week_mask = ((raw[2] & 1) << 7) | ((raw[5] & 1) << 6) | \
            ((raw[11] & 1) << 5) | ((raw[10] & 1) << 4) | \
            ((raw[9] & 1) << 3) | ((raw[8] & 1) << 2) | \
            ((raw[7] & 1) << 1) | (raw[6] & 1)
        event.update({
            "type": "alarm",
            "id": raw[1],
            "hour": bcd_decode(raw[3]),
            "minute": bcd_decode(raw[4]),
            "week_mask": week_mask,
            "week_mask_hex": f"0x{week_mask:02X}",
            "enabled": bool(week_mask & 0x80),
        })
        return event

    if opcode == 0x27:
        event.update({
            "type": "firmware",
            "version": "20" + "".join(f"{raw[i]:02X}" for i in range(1, 5)),
        })
        return event

    if opcode == 0x41:
        event.update({
            "type": "device_time",
            "time": (f"20{bcd_decode(raw[1]):02d}-{bcd_decode(raw[2]):02d}-"
                     f"{bcd_decode(raw[3]):02d} {bcd_decode(raw[4]):02d}:"
                     f"{bcd_decode(raw[5]):02d}:{bcd_decode(raw[6]):02d}"),
        })
        return event

    if opcode == 0x42:
        event.update({
            "type": "user_profile",
            "sex": s8(raw[1]),
            "age": raw[2],
            "height_cm": raw[3],
            "weight_kg": raw[4],
        })
        return event

    if opcode == 0x43:
        if raw[1] != 0xF0:
            event.update({"type": "detail_sport", "has_data": False})
            return event
        nibbles = []
        for nibble_index in range(8):
            byte = raw[11 + nibble_index // 2]
            nibbles.append((byte >> 4) & 0xF if nibble_index % 2 == 0 else byte & 0xF)
        deep = normal = light = 0
        sleep_type = []
        for index, nibble in enumerate(nibbles):
            weight = 1 if index == 7 else 2
            if nibble == 0:
                deep += weight
                sleep_type.append("0")
            elif nibble == 1:
                normal += weight
                sleep_type.append("1")
            elif nibble == 2:
                light += weight
                sleep_type.append("2")
            elif nibble == 3:
                sleep_type.append("3")
            else:
                sleep_type.append("F")
        event.update({
            "type": "detail_sport",
            "has_data": True,
            "slot": raw[5],
            "slot_minutes": raw[5] * 15,
            "date": f"20{bcd_decode(raw[2]):02d}-{bcd_decode(raw[3]):02d}-{bcd_decode(raw[4]):02d}",
            "steps": u16le(raw, 9),
            "sleep_type": "".join(sleep_type),
            "deep_sleep_min": deep,
            "normal_sleep_min": normal,
            "light_sleep_min": light,
            "last_slot": raw[5] == 95,
        })
        return event

    if opcode == 0x50:
        if raw[1] != 0xF0:
            event.update({"type": "detail_heart", "has_data": False})
            return event
        event.update({
            "type": "detail_heart",
            "has_data": True,
            "slot": raw[5],
            "slot_minutes": raw[5] * 15,
            "date": f"20{bcd_decode(raw[2]):02d}-{bcd_decode(raw[3]):02d}-{bcd_decode(raw[4]):02d}",
            "samples": [
                {"avg": raw[6], "min": raw[7], "max": raw[8]},
                {"avg": raw[9], "min": raw[10], "max": raw[11]},
                {"avg": raw[12], "min": raw[13], "max": raw[14]},
            ],
            "last_slot": raw[5] == 95,
        })
        return event

    if opcode == 0x56:
        records = []
        if raw[2] != 0 and raw[3] != 0 and raw[4] != 0 and raw[7] != 0:
            records.append({
                "date": f"20{bcd_decode(raw[2]):02d}-{bcd_decode(raw[3]):02d}-{bcd_decode(raw[4]):02d}",
                "time": f"{bcd_decode(raw[5]):02d}:{bcd_decode(raw[6]):02d}",
                "heart_rate": raw[7],
            })
        if raw[8] != 0 and raw[9] != 0 and raw[10] != 0 and raw[13] != 0:
            records.append({
                "date": f"20{bcd_decode(raw[8]):02d}-{bcd_decode(raw[9]):02d}-{bcd_decode(raw[10]):02d}",
                "time": f"{bcd_decode(raw[11]):02d}:{bcd_decode(raw[12]):02d}",
                "heart_rate": raw[13],
            })
        event.update({
            "type": "hr_history",
            "sequence": raw[1],
            "last_frame": raw[1] == 14,
            "records": records,
        })
        return event

    if opcode == 0x61:
        event.update({"type": "reminders", "masks": [raw[1], raw[2], raw[3]]})
        return event

    if opcode == 0x62:
        event.update({
            "type": "device_config",
            "device_type": s8(raw[1]),
            "message_push": raw[2] == 1,
            "sport_ui": raw[3],
            "sleep_ui": raw[4],
            "heart_rate_ui": raw[5],
            "outsit_remind": bool(raw[6] & 0x01),
            "bright_switch": bool(raw[6] & 0x02),
            "message_extension": bool(raw[6] & 0x04),
            "find_device": bool(raw[6] & 0x08),
        })
        return event

    if opcode == 0x4B:
        # int32 big-endian из b[2..5] (b[2] — старший), `m1/d.java:423-431`;
        # потребитель в оригинале не найден, назначение неизвестно.
        event.update({
            "type": "value32",
            "value": int.from_bytes(raw[2:6], "big", signed=True),
            "value_unsigned": int.from_bytes(raw[2:6], "big"),
        })
        return event

    if opcode == 0x4E:
        # Состояние «wrist-up to wake»: obj = b[1], 1 = вкл (`m1/d.java:439-445`).
        event.update({"type": "brightness", "raw_value": raw[1],
                      "enabled": raw[1] == 1})
        return event

    if opcode & 0x80:
        event.update({"type": "notify_ack", "ack_for": f"0x{opcode & 0x7F:02X}"})
        return event

    event.update({"type": "unknown"})
    return event


class FrameParser:
    """Incremental parser: feed arbitrary BLE chunks, get 16-byte frames out.

    Notifications normally carry exactly one frame, but the parser is safe
    against concatenated or split chunks.
    """

    def __init__(self) -> None:
        self._buffer = bytearray()

    @property
    def pending_bytes(self) -> int:
        return len(self._buffer)

    def reset(self) -> None:
        self._buffer.clear()

    def feed(self, chunk: bytes | bytearray) -> list[bytes]:
        self._buffer.extend(chunk)
        frames = []
        while len(self._buffer) >= FRAME_LENGTH:
            frames.append(bytes(self._buffer[:FRAME_LENGTH]))
            del self._buffer[:FRAME_LENGTH]
        return frames

    def feed_events(self, chunk: bytes | bytearray) -> list[dict[str, Any]]:
        return [decode_frame(frame) for frame in self.feed(chunk)]


# ---------------------------------------------------------------------------
# Command registry for the CLI
# ---------------------------------------------------------------------------

def _hhmm(value: str) -> tuple[int, int]:
    parts = value.split(":")
    if len(parts) != 2:
        raise ProtocolError(f"expected HH:MM, got {value!r}")
    hour, minute = int(parts[0]), int(parts[1])
    if not (0 <= hour <= 23 and 0 <= minute <= 59):
        raise ProtocolError(f"invalid time {value!r}")
    return hour, minute


def build_named_command(name: str, options: dict[str, Any]) -> list[tuple[str, bytes]]:
    """Build one or more (label, frame) pairs for a named CLI command.

    ``name`` is one of COMMANDS below; ``options`` carries CLI values
    (day, index, masks, text, ...). Unknown names raise ProtocolError.
    """
    day = options.get("day", 0)
    if name == "sync-time":
        return [("0x01 set time", cmd_set_time())]
    if name == "battery":
        return [("0x13 battery query", cmd_request_battery())]
    if name == "device-config":
        return [("0x62 device config query", cmd_request_device_config())]
    if name == "firmware":
        return [("0x27 firmware version query", cmd_request_firmware())]
    if name == "find-device":
        return [("0x28 find device", cmd_find_device())]
    if name == "brightness":
        return [("0x4E wrist-up-to-wake query", cmd_request_brightness())]
    if name == "sleep-window":
        return [("0x33 sleep window query", cmd_request_sleep_window())]
    if name == "sedentary":
        return [("0x26 sedentary settings query", cmd_request_sedentary())]
    if name == "hr-window":
        return [("0x52 HR window query", cmd_request_hr_window())]
    if name == "reminders":
        return [("0x61 notification switches query", cmd_request_reminders())]
    if name == "alarm":
        index = options.get("index")
        if index is None:
            return [(f"0x24 read alarm {i}", cmd_read_alarm(i)) for i in range(3)]
        return [(f"0x24 read alarm {index}", cmd_read_alarm(index))]
    if name == "set-alarm":
        hour, minute = _hhmm(options["time"])
        mask = alarm_week_mask(options.get("enabled", True),
                               options.get("days") or [])
        return [(f"0x23 set alarm {options['alarm_id']}",
                 cmd_set_alarm(options["alarm_id"], mask, hour, minute))]
    if name == "realtime":
        return [("0x55 start realtime measurement", cmd_start_realtime())]
    if name == "hr-history":
        return [("0x56 heart-rate history query", cmd_request_hr_history())]
    if name == "history-summary":
        return [(f"0x07 sport summary day {day}", cmd_request_sport_summary(day))]
    if name == "history-sport":
        return [(f"0x43 detail sport day {day}", cmd_request_detail_sport(day))]
    if name == "history-heart":
        return [(f"0x50 detail heart day {day}", cmd_request_detail_heart(day))]
    if name == "push":
        frames = cmd_push_text(options["app_id"], options["text"])
        return [(f"0x{frames[0][0]:02X} push packet {i}", frame)
                for i, frame in enumerate(frames)]
    raise ProtocolError(f"unknown command {name!r}")


COMMANDS: dict[str, dict[str, Any]] = {
    "sync-time": {"help": "0x01 set current date/time (BCD)", "writes_settings": True},
    "battery": {"help": "0x13 battery level query", "writes_settings": False},
    "device-config": {"help": "0x62 device type/config query", "writes_settings": False},
    "firmware": {"help": "0x27 firmware version query", "writes_settings": False},
    "find-device": {"help": "0x28 make the watch vibrate", "writes_settings": True},
    "brightness": {"help": "0x4E read wrist-up-to-wake state", "writes_settings": False},
    "sleep-window": {"help": "0x33 read sleep window", "writes_settings": False},
    "sedentary": {"help": "0x26 read sedentary settings", "writes_settings": False},
    "hr-window": {"help": "0x52 read HR measurement window", "writes_settings": False},
    "reminders": {"help": "0x61 read notification switches", "writes_settings": False},
    "alarm": {"help": "0x24 read alarm(s), --index 0..2 or all three", "writes_settings": False},
    "set-alarm": {"help": "0x23 set alarm (writes settings)", "writes_settings": True},
    "realtime": {"help": "0x55 start realtime measurement (0x09 frames)", "writes_settings": True},
    "hr-history": {"help": "0x56 short heart-rate history (15 frames)", "writes_settings": False},
    "history-summary": {"help": "0x07 sport summary for --day 0..14", "writes_settings": False},
    "history-sport": {"help": "0x43 detailed sport for --day 0..14", "writes_settings": False},
    "history-heart": {"help": "0x50 detailed heart rate for --day 0..6", "writes_settings": False},
    "push": {"help": "0x70+id push notification text (experimental)", "writes_settings": True},
}
