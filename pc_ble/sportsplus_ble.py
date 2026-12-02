#!/usr/bin/env python3
"""BLE diagnostics and Sports+ protocol CLI for Skmei/Sports+ watches.

Read-only commands: scan, inspect. Protocol commands: send (named Sports+
commands), write (raw 16-byte frame), listen (decoded notification log).
Every write requires an explicitly selected device, shows MAC + frame hex
before sending, asks for confirmation (unless --yes) and supports
--dry-run. TX/RX hex and decoded events are appended to a JSONL log.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import platform
import re
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable

try:
    import bleak
    from bleak import BleakClient, BleakScanner
    from bleak.exc import BleakError
    import importlib.metadata as importlib_metadata
except ImportError:  # pragma: no cover - only exercised without the venv
    sys.stderr.write(
        "Bleak is not installed. Run setup from pc_ble/README.md first:\n"
        "  python3 -m venv .venv\n"
        "  .venv/bin/pip install -r requirements.txt\n"
    )
    raise SystemExit(2)

import sportsplus_protocol as sp


TOOL_NAME = "sportsplus-ble"
TOOL_VERSION = "0.2.0"
SCHEMA = "sportsplus.ble.diagnostics/v1"
SPORTS_SERVICE_UUID = "0000fff0-0000-1000-8000-00805f9b34fb"
SPORTS_NOTIFY_UUID = "0000fff7-0000-1000-8000-00805f9b34fb"
SPORTS_WRITE_UUID = "0000fff6-0000-1000-8000-00805f9b34fb"
SPORTS_NAME_RE = re.compile(r"(?i)(?:skmei|sports\s*\+|sportplus|sportsplus)")
BASE_DIR = Path(__file__).resolve().parent
DEFAULT_OUTPUT_DIR = BASE_DIR / "output"
CACHE_PATH = BASE_DIR / ".last_scan.json"
CACHE_MAX_AGE_S = 15 * 60


class CliError(RuntimeError):
    """An expected command-line or environment error."""


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


def hex_spaced(data: bytes) -> str:
    return " ".join(f"{byte:02X}" for byte in data) or "(empty)"


def ascii_preview(data: bytes) -> str:
    return "".join(chr(byte) if 32 <= byte < 127 else "." for byte in data)


def uuid_short(uuid: str) -> str:
    low = uuid.lower()
    if low.startswith("0000") and low.endswith("-0000-1000-8000-00805f9b34fb"):
        return low[4:8]
    return low


def uuid_query_matches(value: str, query: str) -> bool:
    value_low = value.lower()
    query_low = query.lower()
    if value_low == query_low:
        return True
    if len(query_low) == 4:
        return uuid_short(value_low) == query_low
    return False


def atomic_write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp_name, path)
    finally:
        try:
            os.unlink(temp_name)
        except FileNotFoundError:
            pass


def manufacturer_json(data: dict[int, bytes]) -> dict[str, dict[str, Any]]:
    result: dict[str, dict[str, Any]] = {}
    for company_id in sorted(data):
        raw = bytes(data[company_id])
        result[f"0x{company_id:04x}"] = {
            "company_id": company_id,
            "hex": raw.hex(),
            "length": len(raw),
        }
    return result


def service_data_json(data: dict[str, bytes]) -> list[dict[str, Any]]:
    return [
        {"uuid": uuid, "hex": bytes(raw).hex(), "length": len(raw)}
        for uuid, raw in sorted(data.items())
    ]


def candidate_reasons(record: dict[str, Any]) -> list[str]:
    reasons: list[str] = []
    names = " ".join(
        part for part in (record.get("name"), record.get("local_name")) if part
    )
    if SPORTS_NAME_RE.search(names):
        reasons.append("advertised name matches Sports+/Skmei")

    service_uuids = [str(item) for item in record.get("service_uuids", [])]
    service_uuids.extend(
        str(item.get("uuid")) for item in record.get("service_data", [])
    )
    if any(uuid_query_matches(uuid, "fff0") for uuid in service_uuids):
        reasons.append("advertises Sports+ service fff0")
    return reasons


def scan_text(scan: dict[str, Any]) -> str:
    lines = [
        "Sports+/Skmei BLE scan",
        f"Generated: {scan['ended_at']}",
        f"Duration:  {scan['duration_s']:.1f} s",
        f"Adapter:   {scan['adapter']}",
        (
            f"Devices:   {len(scan['devices'])} "
            f"({scan['candidate_count']} Sports+/Skmei candidate(s))"
        ),
        "",
    ]
    if not scan["devices"]:
        lines.append("No BLE advertisements received.")
        return "\n".join(lines) + "\n"

    for device in scan["devices"]:
        name = device.get("name") or device.get("local_name") or "(unnamed)"
        lines.append(f"[{device['index']}] {device['address']}  {name}")
        lines.append(f"    RSSI:        {device.get('rssi')} dBm")
        if device.get("local_name"):
            lines.append(f"    Local name:  {device['local_name']}")
        if device.get("tx_power") is not None:
            lines.append(f"    TX power:    {device['tx_power']} dBm")
        uuids = device.get("service_uuids") or []
        lines.append(
            "    Services:    " + (", ".join(uuids) if uuids else "(none advertised)")
        )
        manufacturer = device.get("manufacturer_data") or {}
        if manufacturer:
            lines.append("    Manufacturer data:")
            for key, item in manufacturer.items():
                lines.append(f"      {key} (id {item['company_id']}): {hex_spaced(bytes.fromhex(item['hex']))}")
        service_data = device.get("service_data") or []
        if service_data:
            lines.append("    Service data:")
            for item in service_data:
                lines.append(f"      {item['uuid']}: {hex_spaced(bytes.fromhex(item['hex']))}")
        seen = device.get("seen_count", 1)
        lines.append(f"    Seen:        {seen} advertisement(s)")
        if device.get("likely_sportsplus"):
            lines.append(
                "    Candidate:   YES - " + "; ".join(device["candidate_reasons"])
            )
        else:
            lines.append("    Candidate:   no")
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def sportsplus_profile(services: list[dict[str, Any]]) -> dict[str, bool]:
    service_found = any(
        uuid_query_matches(service["uuid"], "fff0") for service in services
    )
    characteristics = [
        char
        for service in services
        for char in service.get("characteristics", [])
    ]
    return {
        "service_fff0": service_found,
        "characteristic_fff6": any(
            uuid_query_matches(char["uuid"], "fff6") for char in characteristics
        ),
        "characteristic_fff7": any(
            uuid_query_matches(char["uuid"], "fff7") for char in characteristics
        ),
    }


def gatt_text(payload: dict[str, Any]) -> str:
    target = payload["target"]
    connection = payload["connection"]
    gatt = payload["gatt"]
    notify = payload["notifications"]
    profile = gatt.get("sportsplus_profile") or {}
    profile_parts = [
        name
        for name, present in (
            ("service fff0", profile.get("service_fff0")),
            ("char fff6", profile.get("characteristic_fff6")),
            ("char fff7", profile.get("characteristic_fff7")),
        )
        if present
    ]
    lines = [
        "Sports+/Skmei BLE inspect",
        f"Generated:  {payload['generated_at']}",
        f"Target:     {target['address']}  {target.get('name') or target.get('local_name') or '(unnamed)'}",
        f"RSSI:       {target.get('rssi')} dBm" if target.get("rssi") is not None else "RSSI:       unknown",
        f"Connected:  {'yes' if connection.get('connected') else 'no'}",
        f"Connection: read-only GATT; no application writes",
        (
            f"GATT:       {gatt['service_count']} services, "
            f"{gatt['characteristic_count']} characteristics, "
            f"{gatt['descriptor_count']} descriptors"
        ),
        (
            "Sports+ hint: "
            + (", ".join(profile_parts) + " found" if profile_parts else "profile UUIDs not found")
        ),
        "",
    ]
    if connection.get("error"):
        lines.extend(["Connection error:", f"  {connection['error']}", ""])

    for service in gatt["services"]:
        lines.append(f"Service {service['uuid']}  handle=0x{service['handle']:04x}")
        if service.get("description"):
            lines.append(f"  {service['description']}")
        for char in service["characteristics"]:
            props = ", ".join(char.get("properties", [])) or "(none)"
            lines.append(
                f"  Characteristic {char['uuid']}  handle=0x{char['handle']:04x}  [{props}]"
            )
            if char.get("description"):
                lines.append(f"    {char['description']}")
            if char.get("value_hex") is not None:
                raw = bytes.fromhex(char["value_hex"])
                lines.append(
                    f"    value ({len(raw)} B): {hex_spaced(raw)}  |{ascii_preview(raw)}|"
                )
            if char.get("read_error"):
                lines.append(f"    read error: {char['read_error']}")
            for desc in char.get("descriptors", []):
                lines.append(
                    f"    Descriptor {desc['uuid']}  handle=0x{desc['handle']:04x}"
                )
                if desc.get("description"):
                    lines.append(f"      {desc['description']}")
                if desc.get("value_hex") is not None:
                    raw = bytes.fromhex(desc["value_hex"])
                    lines.append(
                        f"      value ({len(raw)} B): {hex_spaced(raw)}  |{ascii_preview(raw)}|"
                    )
                if desc.get("read_error"):
                    lines.append(f"      read error: {desc['read_error']}")
        lines.append("")

    lines.append(
        f"Notifications: watched {notify['duration_s']:.1f} s, "
        f"{len(notify['events'])} packet(s), {len(notify['enabled'])} subscription(s)"
    )
    if notify.get("note"):
        lines.append(f"  note: {notify['note']}")
    for failure in notify.get("failed", []):
        lines.append(
            f"  subscribe failed {failure['characteristic_uuid']}: {failure['error']}"
        )
    for event in notify.get("events", [])[:200]:
        lines.append(
            f"  +{event['elapsed_s']:.3f}s {event['kind'].upper():8s} "
            f"{event['characteristic_uuid']}  {hex_spaced(bytes.fromhex(event['hex']))}"
        )
    if len(notify.get("events", [])) > 200:
        lines.append(
            f"  ... {len(notify['events']) - 200} more event(s) only in JSON"
        )
    if payload.get("errors"):
        lines.extend(["", "Errors:"])
        lines.extend(f"  - {error}" for error in payload["errors"])
    return "\n".join(lines).rstrip() + "\n"


def tool_metadata() -> dict[str, str]:
    try:
        bleak_version = importlib_metadata.version("bleak")
    except importlib_metadata.PackageNotFoundError:
        bleak_version = getattr(bleak, "__version__", "unknown")
    return {
        "name": TOOL_NAME,
        "version": TOOL_VERSION,
        "python": platform.python_version(),
        "bleak": bleak_version,
        "platform": platform.platform(),
    }


def save_or_print(payload: dict[str, Any], text: str, args: argparse.Namespace) -> tuple[Path, Path] | None:
    if args.no_save:
        sys.stdout.write(text)
        return None
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    default_stem = f"{payload['command']}_{stamp}"
    json_path = Path(args.json) if args.json else DEFAULT_OUTPUT_DIR / f"{default_stem}.json"
    report_path = Path(args.report) if args.report else DEFAULT_OUTPUT_DIR / f"{default_stem}.txt"
    if json_path.resolve() == report_path.resolve():
        raise CliError("--json and --report must point to different files")
    atomic_write_text(
        json_path,
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
    )
    atomic_write_text(report_path, text)
    sys.stdout.write(text)
    sys.stderr.write(f"JSON:   {json_path}\nReport: {report_path}\n")
    return json_path, report_path


def save_cache(scan: dict[str, Any]) -> None:
    cached = {
        "schema": SCHEMA,
        "tool": tool_metadata(),
        "cached_at": utc_now(),
        "scan": scan,
    }
    try:
        atomic_write_text(
            CACHE_PATH, json.dumps(cached, ensure_ascii=False, indent=2) + "\n"
        )
    except OSError as exc:
        sys.stderr.write(f"warning: could not write scan cache: {exc}\n")


def load_cache() -> dict[str, Any] | None:
    try:
        raw = json.loads(CACHE_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    scan = raw.get("scan")
    if not isinstance(scan, dict) or not isinstance(scan.get("devices"), list):
        return None
    return raw


def cache_age_s(cache: dict[str, Any]) -> float | None:
    try:
        cached_at = datetime.fromisoformat(cache["cached_at"])
        return max(0.0, (datetime.now(timezone.utc) - cached_at).total_seconds())
    except (KeyError, TypeError, ValueError):
        return None


async def scan_devices(duration_s: float, adapter: str | None) -> dict[str, Any]:
    records: dict[str, dict[str, Any]] = {}

    def on_detection(device: Any, advertisement: Any) -> None:
        address = str(device.address).upper()
        name = getattr(device, "name", None)
        local_name = advertisement.local_name
        record = {
            "address": address,
            "name": name,
            "local_name": local_name,
            "rssi": advertisement.rssi,
            "tx_power": advertisement.tx_power,
            "manufacturer_data": manufacturer_json(advertisement.manufacturer_data),
            "service_data": service_data_json(advertisement.service_data),
            "service_uuids": [str(value).lower() for value in advertisement.service_uuids],
            "seen_count": 1,
            "last_seen": utc_now(),
        }
        if address in records:
            record["seen_count"] = records[address]["seen_count"] + 1
            if record["name"] is None:
                record["name"] = records[address].get("name")
            if record["local_name"] is None:
                record["local_name"] = records[address].get("local_name")
            if record["tx_power"] is None:
                record["tx_power"] = records[address].get("tx_power")
            old_service_uuids = records[address].get("service_uuids", [])
            for uuid in old_service_uuids:
                if uuid not in record["service_uuids"]:
                    record["service_uuids"].append(uuid)
            old_service_data = {
                item["uuid"]: item for item in records[address].get("service_data", [])
            }
            for item in record["service_data"]:
                old_service_data[item["uuid"]] = item
            record["service_data"] = [old_service_data[key] for key in sorted(old_service_data)]
            old_manufacturer = records[address].get("manufacturer_data", {})
            old_manufacturer.update(record["manufacturer_data"])
            record["manufacturer_data"] = old_manufacturer
        records[address] = record

    kwargs: dict[str, Any] = {}
    if adapter:
        kwargs["bluez"] = {"adapter": adapter}
    scanner = BleakScanner(
        detection_callback=on_detection,
        scanning_mode="active",
        **kwargs,
    )
    started_at = utc_now()
    await scanner.start()
    try:
        await asyncio.sleep(duration_s)
    finally:
        await scanner.stop()
    ended_at = utc_now()

    devices = sorted(
        records.values(),
        key=lambda item: (
            -(item["rssi"] if item["rssi"] is not None else -999),
            item["address"],
        ),
    )
    for index, device in enumerate(devices):
        device["index"] = index
        reasons = candidate_reasons(device)
        device["candidate_reasons"] = reasons
        device["likely_sportsplus"] = bool(reasons)
    return {
        "started_at": started_at,
        "ended_at": ended_at,
        "duration_s": duration_s,
        "adapter": adapter or "auto",
        "devices": devices,
        "candidate_count": sum(1 for item in devices if item["likely_sportsplus"]),
    }


def filtered_devices(devices: Iterable[dict[str, Any]], args: argparse.Namespace) -> list[dict[str, Any]]:
    result: list[dict[str, Any]] = []
    for device in devices:
        name = " ".join(
            part for part in (device.get("name"), device.get("local_name")) if part
        )
        if args.named_only and not name:
            continue
        if args.name_contains and args.name_contains.casefold() not in name.casefold():
            continue
        if args.min_rssi is not None and (device.get("rssi") is None or device["rssi"] < args.min_rssi):
            continue
        if args.service_uuid:
            uuids = list(device.get("service_uuids", []))
            uuids.extend(item["uuid"] for item in device.get("service_data", []))
            if not any(
                uuid_query_matches(uuid, query)
                for uuid in uuids
                for query in args.service_uuid
            ):
                continue
        result.append(device)
    for index, device in enumerate(result):
        device["index"] = index
    return result


async def run_scan(args: argparse.Namespace) -> int:
    sys.stderr.write(f"Scanning BLE for {args.duration:.1f} s...\n")
    scan = await scan_devices(args.duration, args.adapter)
    scan["devices"] = filtered_devices(scan["devices"], args)
    scan["candidate_count"] = sum(
        1 for item in scan["devices"] if item["likely_sportsplus"]
    )
    scan["filter"] = {
        "named_only": args.named_only,
        "name_contains": args.name_contains,
        "min_rssi": args.min_rssi,
        "service_uuid": args.service_uuid,
    }
    save_cache(scan)
    payload = {
        "schema": SCHEMA,
        "tool": tool_metadata(),
        "command": "scan",
        "generated_at": utc_now(),
        "success": True,
        "scan": scan,
    }
    save_or_print(payload, scan_text(scan), args)
    return 0


def print_choice_list(devices: list[dict[str, Any]]) -> None:
    sys.stderr.write("Nearby devices:\n")
    for device in devices:
        name = device.get("name") or device.get("local_name") or "(unnamed)"
        marker = " *candidate*" if device.get("likely_sportsplus") else ""
        sys.stderr.write(
            f"  [{device['index']}] {device['address']}  RSSI {device.get('rssi')}  {name}{marker}\n"
        )


def choose_interactively(devices: list[dict[str, Any]]) -> dict[str, Any]:
    if not devices:
        raise CliError("no BLE devices found; check that the watch is awake and advertising")
    print_choice_list(devices)
    while True:
        try:
            answer = input("Select an index or MAC (empty to cancel): ").strip()
        except EOFError:
            raise CliError("no device selected") from None
        if not answer:
            raise CliError("no device selected")
        if answer.isdigit():
            wanted = int(answer)
            for device in devices:
                if device["index"] == wanted:
                    return device
            sys.stderr.write(f"index {wanted} is out of range\n")
            continue
        wanted_address = answer.upper()
        for device in devices:
            if device["address"].upper() == wanted_address:
                return device
        sys.stderr.write(f"address {answer} is not in the scan result\n")


def choose_named(devices: list[dict[str, Any]], query: str, interactive: bool) -> dict[str, Any]:
    matches = []
    for device in devices:
        names = " ".join(
            part for part in (device.get("name"), device.get("local_name")) if part
        )
        if query.casefold() in names.casefold():
            matches.append(device)
    if not matches:
        raise CliError(f"no advertised device name contains {query!r}")
    if len(matches) == 1:
        return matches[0]
    if not interactive:
        listing = ", ".join(device["address"] for device in matches)
        raise CliError(
            f"{len(matches)} devices match {query!r} ({listing}); use --address"
        )
    sys.stderr.write(f"{len(matches)} devices match {query!r}:\n")
    return choose_interactively(matches)


async def scan_for_inspect(args: argparse.Namespace, quiet: bool = False) -> dict[str, Any]:
    if not quiet:
        sys.stderr.write(f"Scanning BLE for {args.scan_time:.1f} s...\n")
    scan = await scan_devices(args.scan_time, args.adapter)
    save_cache(scan)
    return scan


def cache_target(args: argparse.Namespace) -> tuple[dict[str, Any], dict[str, Any] | None]:
    cache = load_cache()
    if cache is None:
        raise CliError(
            "no previous scan found; run 'sportsplus-ble scan' first, "
            "or use --address/--name"
        )
    age = cache_age_s(cache)
    if age is not None and age > CACHE_MAX_AGE_S:
        sys.stderr.write(
            f"warning: selected device comes from a scan {age / 60:.1f} min old\n"
        )
    devices = cache["scan"]["devices"]
    if not devices:
        raise CliError("the cached scan contains no devices; scan again")
    if args.index >= len(devices):
        raise CliError(
            f"index {args.index} is out of range for the cached scan "
            f"(0..{len(devices) - 1})"
        )
    return devices[args.index], cache["scan"]


def descriptor_record(desc: Any) -> dict[str, Any]:
    return {
        "uuid": str(desc.uuid).lower(),
        "handle": int(desc.handle),
        "description": getattr(desc, "description", None) or None,
    }


async def read_characteristic(client: BleakClient, char: Any, timeout_s: float) -> tuple[str | None, str | None]:
    try:
        value = await asyncio.wait_for(client.read_gatt_char(char), timeout=timeout_s)
        return bytes(value).hex(), None
    except Exception as exc:
        return None, f"{type(exc).__name__}: {exc}"


async def read_descriptor(client: BleakClient, desc: Any, timeout_s: float) -> tuple[str | None, str | None]:
    try:
        value = await asyncio.wait_for(
            client.read_gatt_descriptor(desc.handle), timeout=timeout_s
        )
        return bytes(value).hex(), None
    except Exception as exc:
        return None, f"{type(exc).__name__}: {exc}"


async def inspect_target(
    args: argparse.Namespace,
    target: dict[str, Any],
    scan: dict[str, Any] | None,
) -> tuple[dict[str, Any], str]:
    address = str(target["address"]).upper()
    errors: list[str] = []
    connection_state = {
        "connected": False,
        "address": address,
        "mtu": None,
        "disconnected_early": False,
        "error": None,
        "read_only": True,
        "application_writes_sent": False,
        "standard_cccd_writes_used": False,
    }
    notifications: dict[str, Any] = {
        "duration_s": float(args.watch),
        "enabled": [],
        "failed": [],
        "events": [],
        "note": None,
    }
    services_payload: list[dict[str, Any]] = []
    characteristic_count = 0
    descriptor_count = 0
    client: BleakClient | None = None
    disconnected_event = asyncio.Event()
    observed_disconnect = {"at": None}

    def on_disconnect(_: BleakClient) -> None:
        observed_disconnect["at"] = utc_now()
        disconnected_event.set()

    client_kwargs: dict[str, Any] = {"timeout": args.timeout, "pair": False}
    if args.adapter:
        client_kwargs["bluez"] = {"adapter": args.adapter}

    sys.stderr.write(
        f"Connecting read-only to {address} "
        f"({target.get('name') or target.get('local_name') or 'unnamed'})...\n"
    )
    try:
        client = BleakClient(address, disconnected_callback=on_disconnect, **client_kwargs)
        await client.connect()
        connection_state["connected"] = bool(client.is_connected)
        if not client.is_connected:
            raise BleakError("client did not report a connected state")
        try:
            connection_state["mtu"] = int(client.mtu_size)
        except Exception:
            connection_state["mtu"] = None

        raw_services = list(client.services) if client.services is not None else []
        for service in raw_services:
            service_payload: dict[str, Any] = {
                "uuid": str(service.uuid).lower(),
                "handle": int(service.handle),
                "description": getattr(service, "description", None) or None,
                "characteristics": [],
            }
            for char in service.characteristics:
                characteristic_count += 1
                properties = [str(prop) for prop in char.properties]
                char_payload: dict[str, Any] = {
                    "uuid": str(char.uuid).lower(),
                    "handle": int(char.handle),
                    "service_uuid": str(char.service_uuid).lower(),
                    "description": getattr(char, "description", None) or None,
                    "properties": properties,
                    "value_hex": None,
                    "read_error": None,
                    "descriptors": [],
                }
                if "read" in properties and not args.no_read_values:
                    value_hex, read_error = await read_characteristic(
                        client, char, args.read_timeout
                    )
                    char_payload["value_hex"] = value_hex
                    char_payload["read_error"] = read_error
                for desc in char.descriptors:
                    descriptor_count += 1
                    desc_payload = descriptor_record(desc)
                    desc_payload["value_hex"] = None
                    desc_payload["read_error"] = None
                    if not args.no_read_descriptors:
                        value_hex, read_error = await read_descriptor(
                            client, desc, args.read_timeout
                        )
                        desc_payload["value_hex"] = value_hex
                        desc_payload["read_error"] = read_error
                    char_payload["descriptors"].append(desc_payload)
                service_payload["characteristics"].append(char_payload)
            services_payload.append(service_payload)

        if args.watch > 0:
            started_monotonic = time.monotonic()
            sequence = 0

            def make_callback(char_uuid: str, handle: int, kind: str):
                def callback(_: Any, data: bytearray) -> None:
                    nonlocal sequence
                    sequence += 1
                    raw = bytes(data)
                    elapsed = time.monotonic() - started_monotonic
                    event = {
                        "sequence": sequence,
                        "time": utc_now(),
                        "elapsed_s": round(elapsed, 6),
                        "characteristic_uuid": char_uuid,
                        "handle": handle,
                        "kind": kind,
                        "length": len(raw),
                        "hex": raw.hex(),
                    }
                    notifications["events"].append(event)
                    sys.stdout.write(
                        f"[{elapsed:9.3f}s] {kind.upper():8s} "
                        f"{char_uuid} handle=0x{handle:04x} "
                        f"len={len(raw):3d}  {hex_spaced(raw)}  |{ascii_preview(raw)}|\n"
                    )
                    sys.stdout.flush()

                return callback

            for service in raw_services:
                for char in service.characteristics:
                    properties = [str(prop) for prop in char.properties]
                    if "notify" not in properties and "indicate" not in properties:
                        continue
                    kind = "indicate" if "indicate" in properties else "notify"
                    try:
                        await client.start_notify(
                            char,
                            make_callback(str(char.uuid).lower(), int(char.handle), kind),
                        )
                        notifications["enabled"].append(
                            {
                                "characteristic_uuid": str(char.uuid).lower(),
                                "handle": int(char.handle),
                                "kind": kind,
                            }
                        )
                    except Exception as exc:
                        notifications["failed"].append(
                            {
                                "characteristic_uuid": str(char.uuid).lower(),
                                "handle": int(char.handle),
                                "error": f"{type(exc).__name__}: {exc}",
                            }
                        )
            connection_state["standard_cccd_writes_used"] = bool(
                notifications["enabled"]
            )
            if notifications["enabled"]:
                sys.stderr.write(
                    f"Listening for notifications for {args.watch:.1f} s "
                    "(CCCD was enabled by BlueZ/Bleak)...\n"
                )
            else:
                sys.stderr.write(
                    "No notification subscriptions succeeded; "
                    f"waiting {args.watch:.1f} s anyway...\n"
                )
            try:
                await asyncio.wait_for(disconnected_event.wait(), timeout=args.watch)
                connection_state["disconnected_early"] = True
                notifications["note"] = "device disconnected before the watch interval ended"
            except asyncio.TimeoutError:
                pass

            for subscription in notifications["enabled"]:
                try:
                    await asyncio.wait_for(
                        client.stop_notify(subscription["handle"]),
                        timeout=2.0,
                    )
                except Exception:
                    pass

        connection_state["connected"] = bool(client.is_connected)
    except Exception as exc:
        error = f"{type(exc).__name__}: {exc}"
        errors.append(error)
        connection_state["error"] = error
        connection_state["connected"] = bool(client and client.is_connected)
    finally:
        if client is not None:
            try:
                if client.is_connected:
                    await asyncio.wait_for(client.disconnect(), timeout=5.0)
            except Exception as exc:
                errors.append(f"disconnect: {type(exc).__name__}: {exc}")
        connection_state["connected"] = bool(client and client.is_connected)
        if observed_disconnect["at"]:
            connection_state["disconnected_at"] = observed_disconnect["at"]

    payload = {
        "schema": SCHEMA,
        "tool": tool_metadata(),
        "command": "inspect",
        "generated_at": utc_now(),
        "success": False,
        "scan": scan,
        "target": {
            "address": address,
            "name": target.get("name"),
            "local_name": target.get("local_name"),
            "rssi": target.get("rssi"),
            "manufacturer_data": target.get("manufacturer_data", {}),
            "service_uuids": target.get("service_uuids", []),
            "service_data": target.get("service_data", []),
            "likely_sportsplus": target.get("likely_sportsplus", False),
            "candidate_reasons": target.get("candidate_reasons", []),
        },
        "connection": connection_state,
        "gatt": {
            "service_count": len(services_payload),
            "characteristic_count": characteristic_count,
            "descriptor_count": descriptor_count,
            "sportsplus_profile": sportsplus_profile(services_payload),
            "services": services_payload,
        },
        "notifications": notifications,
        "errors": errors,
    }
    # A zero-error run ends disconnected, so success is tracked separately.
    payload["success"] = bool(connection_state["error"] is None and not errors)
    return payload, gatt_text(payload)


async def select_target(args: argparse.Namespace) -> tuple[dict[str, Any], dict[str, Any] | None]:
    """Resolve the explicitly selected device (address/index/name/interactive)."""
    scan: dict[str, Any] | None = None
    if args.address:
        address = args.address.strip().upper()
        if not address:
            raise CliError("--address is empty")
        cache = load_cache()
        target = None
        if cache:
            for device in cache["scan"]["devices"]:
                if str(device["address"]).upper() == address:
                    target = device
                    scan = cache["scan"]
                    break
        if target is None:
            target = {
                "address": address,
                "name": None,
                "local_name": None,
                "rssi": None,
                "manufacturer_data": {},
                "service_uuids": [],
                "service_data": [],
                "likely_sportsplus": False,
                "candidate_reasons": [],
            }
    elif args.index is not None:
        target, scan = cache_target(args)
    elif args.name:
        scan = await scan_for_inspect(args)
        target = choose_named(scan["devices"], args.name, sys.stdin.isatty())
    else:
        if not sys.stdin.isatty():
            raise CliError(
                "no device selected in non-interactive mode; use "
                "--address, --name or --index"
            )
        scan = await scan_for_inspect(args)
        target = choose_interactively(scan["devices"])
    return target, scan


async def run_inspect(args: argparse.Namespace) -> int:
    target, scan = await select_target(args)
    payload, text = await inspect_target(args, target, scan)
    save_or_print(payload, text, args)
    return 0 if payload["success"] else 1


class JsonlLogger:
    """Append-only JSONL log of TX/RX hex and decoded protocol events."""

    def __init__(self, path: Path | None) -> None:
        self.path = path
        self._handle = None
        if path is not None:
            path.parent.mkdir(parents=True, exist_ok=True)
            self._handle = path.open("a", encoding="utf-8")

    def log(self, record: dict[str, Any]) -> None:
        if self._handle is None:
            return
        record = {"ts": utc_now(), **record}
        self._handle.write(json.dumps(record, ensure_ascii=False) + "\n")
        self._handle.flush()

    def close(self) -> None:
        if self._handle is not None:
            self._handle.close()
            self._handle = None


def make_jsonl_logger(args: argparse.Namespace, address: str) -> JsonlLogger:
    if getattr(args, "no_jsonl", False):
        return JsonlLogger(None)
    if getattr(args, "jsonl", None):
        path = Path(args.jsonl)
    else:
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        safe_address = address.replace(":", "")
        path = DEFAULT_OUTPUT_DIR / f"session_{stamp}_{safe_address}.jsonl"
    logger = JsonlLogger(path)
    sys.stderr.write(f"JSONL:  {path}\n")
    return logger


def find_sports_characteristic(
    client: BleakClient, wanted_uuid: str, need_write: bool
) -> Any | None:
    """Locate a Sports+ characteristic, preferring the fff0 service."""
    short = uuid_short(wanted_uuid)
    fallback = None
    for service in client.services or []:
        for char in service.characteristics:
            if not uuid_query_matches(str(char.uuid), short):
                continue
            if need_write and not ({"write", "write-without-response"} & set(char.properties)):
                continue
            if str(service.uuid).lower() == SPORTS_SERVICE_UUID:
                return char
            if fallback is None:
                fallback = char
    return fallback


def decode_event_line(event: dict[str, Any]) -> str:
    """One-line human summary of a decoded protocol event."""
    kind = event.get("type")
    if kind == "invalid":
        return f"INVALID ({event.get('reason')}): {event.get('hex_spaced', event.get('hex'))}"
    head = f"{event['opcode_hex']} {kind}"
    details = {
        "ack": lambda e: "ack",
        "battery": lambda e: f"battery {e['percent']}% (raw {e['raw_level']})",
        "realtime": lambda e: (
            f"steps={e['steps']} hr={e['heart_rate']} "
            f"cal_raw={e['calorie_raw']} dist_raw={e['distance_raw']} "
            f"sport_time={e['sport_time']}"
        ),
        "alarm": lambda e: (
            f"alarm id={e['id']} {e['hour']:02d}:{e['minute']:02d} "
            f"mask={e['week_mask_hex']} enabled={e['enabled']}"
        ),
        "params": lambda e: (
            f"{e['params']} enabled={e['enabled']} {e['start']}-{e['end']}"
        ),
        "firmware": lambda e: f"firmware {e['version']}",
        "device_time": lambda e: f"device time {e['time']}",
        "user_profile": lambda e: (
            f"profile sex={e['sex']} age={e['age']} "
            f"{e['height_cm']}cm {e['weight_kg']}kg"
        ),
        "sport_summary_part": lambda e: (
            f"summary part={e['part']} day={e['day_index']} "
            + (f"date={e['date']} steps={e['steps']} cal_raw={e['calorie_raw']}"
               if e['part'] == 0 else
               f"dist_raw={e['distance_raw']} sport_time={e['sport_time']}")
        ),
        "detail_sport": lambda e: (
            f"detail sport slot={e['slot']} steps={e['steps']} "
            f"sleep={e['deep_sleep_min']}/{e['normal_sleep_min']}/{e['light_sleep_min']}min"
            if e.get("has_data") else "detail sport: no data for day"
        ),
        "detail_heart": lambda e: (
            f"detail heart slot={e['slot']} samples={e['samples']}"
            if e.get("has_data") else "detail heart: no data for day"
        ),
        "hr_history": lambda e: (
            f"hr history seq={e['sequence']} records={e['records']}"
        ),
        "device_config": lambda e: (
            f"config type={e['device_type']} push={e['message_push']} "
            f"ui={e['sport_ui']}/{e['sleep_ui']}/{e['heart_rate_ui']} "
            f"flags(outsit={e['outsit_remind']},bright={e['bright_switch']},"
            f"msgext={e['message_extension']},find={e['find_device']})"
        ),
        "reminders": lambda e: f"reminders masks={e['masks']}",
        "brightness": lambda e: (
            f"wrist-up-to-wake {'on' if e['enabled'] else 'off'} "
            f"(raw {e['raw_value']})"
        ),
        "value32": lambda e: f"int32 {e['value']} (purpose unknown)",
        "notify_ack": lambda e: f"notify-ack for {e['ack_for']}",
        "unknown": lambda e: "undecoded payload",
    }.get(kind)
    return f"{head}: {details(event) if details else ''}".rstrip(": ")


async def subscribe_notify(
    client: BleakClient,
    logger: JsonlLogger,
    address: str,
    parser: sp.FrameParser,
    stats: dict[str, int],
) -> Any | None:
    """Subscribe to fff7 and stream decoded frames to stdout + JSONL."""

    def on_notify(_: Any, data: bytearray) -> None:
        for frame in parser.feed(bytes(data)):
            stats["rx_frames"] = stats.get("rx_frames", 0) + 1
            event = sp.decode_frame(frame)
            logger.log({"kind": "rx", "address": address, "decoded": event})
            sys.stdout.write(f"RX {decode_event_line(event)}\n")
            sys.stdout.flush()

    for service in client.services or []:
        for char in service.characteristics:
            if not uuid_query_matches(str(char.uuid), "fff7"):
                continue
            if "notify" not in char.properties and "indicate" not in char.properties:
                continue
            await client.start_notify(char, on_notify)
            return char
    return None


async def run_protocol_write(
    args: argparse.Namespace,
    frames: list[tuple[str, bytes]],
    source: str,
) -> int:
    """Send validated 16-byte frames to the explicitly selected device."""
    for label, frame in frames:
        sp.validate_frame(frame)  # defense in depth: never send a bad frame

    target, _scan = await select_target(args)
    address = str(target["address"]).upper()
    name = target.get("name") or target.get("local_name") or "(unnamed)"

    logger = make_jsonl_logger(args, address)
    try:
        sys.stdout.write(f"Target device: {address}  {name}\n")
        for label, frame in frames:
            sys.stdout.write(f"  TX {label}: {sp.frame_to_hex(frame)}\n")
        sys.stdout.flush()
        logger.log({
            "kind": "session_start",
            "command": source,
            "address": address,
            "name": name,
            "dry_run": bool(args.dry_run),
            "frames": [
                {"label": label, "hex": frame.hex(),
                 "hex_spaced": sp.frame_to_hex(frame)}
                for label, frame in frames
            ],
        })

        if args.dry_run:
            for label, frame in frames:
                logger.log({"kind": "tx", "dry_run": True, "address": address,
                            "label": label, "hex": frame.hex(),
                            "hex_spaced": sp.frame_to_hex(frame)})
            sys.stdout.write("dry-run: nothing was sent\n")
            return 0

        if not args.yes:
            if not sys.stdin.isatty():
                raise CliError(
                    "confirmation required in interactive mode; "
                    "re-run with --yes to send non-interactively "
                    "(or --dry-run to preview)"
                )
            answer = input(
                f"Type 'yes' to send {len(frames)} frame(s) to {address}: "
            ).strip().lower()
            if answer != "yes":
                logger.log({"kind": "aborted", "address": address})
                sys.stdout.write("aborted, nothing sent\n")
                return 1

        client_kwargs: dict[str, Any] = {"timeout": args.timeout, "pair": False}
        if args.adapter:
            client_kwargs["bluez"] = {"adapter": args.adapter}
        client = BleakClient(address, **client_kwargs)
        stats: dict[str, int] = {"rx_frames": 0}
        try:
            sys.stderr.write(f"Connecting to {address}...\n")
            await client.connect()
            logger.log({"kind": "connected", "address": address})

            write_char = find_sports_characteristic(client, SPORTS_WRITE_UUID, True)
            if write_char is None:
                raise CliError(
                    f"{address} does not expose the Sports+ write "
                    "characteristic fff6; refusing to write"
                )
            parser = sp.FrameParser()
            notify_char = await subscribe_notify(client, logger, address, parser, stats)
            if notify_char is None:
                sys.stderr.write(
                    "warning: no fff7 notify characteristic; "
                    "responses will not be captured\n"
                )

            use_response = "write" in write_char.properties
            for label, frame in frames:
                await client.write_gatt_char(write_char, frame, response=use_response)
                logger.log({"kind": "tx", "address": address, "label": label,
                            "hex": frame.hex(), "hex_spaced": sp.frame_to_hex(frame),
                            "with_response": use_response})
                sys.stdout.write(f"SENT {label}\n")
                await asyncio.sleep(0.05)

            if args.wait > 0:
                sys.stderr.write(f"Listening for responses for {args.wait:.1f} s...\n")
                end = time.monotonic() + args.wait
                while time.monotonic() < end:
                    if not client.is_connected:
                        sys.stderr.write("device disconnected\n")
                        break
                    await asyncio.sleep(0.1)
            sys.stdout.write(f"Response frames received: {stats['rx_frames']}\n")
        finally:
            try:
                if client.is_connected:
                    await client.disconnect()
            except Exception:
                pass
            logger.log({"kind": "disconnected", "address": address})
        return 0
    finally:
        logger.close()


async def run_send(args: argparse.Namespace) -> int:
    options = {
        "day": args.day,
        "index": args.alarm_index,
        "alarm_id": args.alarm_id,
        "time": args.time,
        "days": args.days.split(",") if args.days else [],
        "enabled": not args.off,
        "app_id": args.app_id,
        "text": args.text,
    }
    frames = sp.build_named_command(args.command_name, options)
    return await run_protocol_write(args, frames, f"send {args.command_name}")


async def run_write(args: argparse.Namespace) -> int:
    frame = sp.parse_frame_hex(args.hex)
    return await run_protocol_write(args, [("raw frame", frame)], "write raw")


async def run_listen(args: argparse.Namespace) -> int:
    target, _scan = await select_target(args)
    address = str(target["address"]).upper()
    name = target.get("name") or target.get("local_name") or "(unnamed)"
    logger = make_jsonl_logger(args, address)
    client_kwargs: dict[str, Any] = {"timeout": args.timeout, "pair": False}
    if args.adapter:
        client_kwargs["bluez"] = {"adapter": args.adapter}
    client = BleakClient(address, **client_kwargs)
    try:
        logger.log({"kind": "session_start", "command": "listen",
                    "address": address, "name": name})
        sys.stdout.write(f"Target device: {address}  {name}\n")
        sys.stderr.write(f"Connecting to {address}...\n")
        await client.connect()
        logger.log({"kind": "connected", "address": address})
        parser = sp.FrameParser()
        stats: dict[str, int] = {"rx_frames": 0}
        notify_char = await subscribe_notify(client, logger, address, parser, stats)
        if notify_char is None:
            raise CliError(
                f"{address} does not expose the Sports+ notify "
                "characteristic fff7; nothing to listen to"
            )
        sys.stderr.write(
            f"Listening on fff7 for {args.duration:.1f} s "
            "(decoded events go to stdout and JSONL)...\n"
        )
        end = time.monotonic() + args.duration
        while time.monotonic() < end:
            if not client.is_connected:
                sys.stderr.write("device disconnected\n")
                break
            await asyncio.sleep(0.1)
        if parser.pending_bytes:
            sys.stderr.write(
                f"warning: {parser.pending_bytes} trailing byte(s) did not "
                "form a complete 16-byte frame\n"
            )
        sys.stdout.write(f"Decoded frames: {stats['rx_frames']}\n")
        return 0
    finally:
        try:
            if client.is_connected:
                await client.disconnect()
        except Exception:
            pass
        logger.log({"kind": "disconnected", "address": address})
        logger.close()


def add_target_args(parser: argparse.ArgumentParser) -> None:
    """Device selection arguments shared by inspect/send/write/listen."""
    selector = parser.add_mutually_exclusive_group()
    selector.add_argument("--address", metavar="MAC", help="device MAC to connect to")
    selector.add_argument(
        "--name", metavar="TEXT",
        help="scan and select a device whose advertised name contains TEXT",
    )
    selector.add_argument(
        "--index", type=int, metavar="N",
        help="device index from the most recent scan (cache is valid for 15 min)",
    )
    parser.add_argument(
        "--scan-time", type=float, default=8.0, metavar="SEC",
        help="scan duration when selecting by name or interactively (default: 8)",
    )
    add_scan_common(parser)
    parser.add_argument(
        "--timeout", type=float, default=20.0, metavar="SEC",
        help="connection timeout (default: 20)",
    )


def add_write_safety_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        "--dry-run", action="store_true",
        help="show MAC and frame hex without connecting or sending",
    )
    parser.add_argument(
        "--yes", action="store_true",
        help="skip the interactive confirmation prompt",
    )
    parser.add_argument(
        "--jsonl", metavar="PATH",
        help="JSONL session log (default: output/session_<UTC>_<MAC>.jsonl)",
    )
    parser.add_argument(
        "--no-jsonl", action="store_true",
        help="do not write the JSONL session log",
    )


def add_output_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        "--json",
        metavar="PATH",
        help="machine-readable report (default: output/<command>_<UTC>.json)",
    )
    parser.add_argument(
        "--report",
        metavar="PATH",
        help="text report (default: output/<command>_<UTC>.txt)",
    )
    parser.add_argument(
        "--no-save",
        action="store_true",
        help="print the report only, do not create JSON/text files",
    )


def add_scan_common(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        "--adapter",
        metavar="HCI",
        help="BlueZ adapter, for example hci0 (default: BlueZ default)",
    )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog=TOOL_NAME,
        description=(
            "BLE tool for Sports+/Skmei watches: discovery, read-only GATT "
            "diagnostics and the reversed 16-byte Sports+ protocol "
            "(send/write/listen with mandatory device selection, "
            "confirmation and dry-run)."
        ),
        epilog=(
            "Write commands (send/write) only run against an explicitly "
            "selected device, print MAC + frame hex first and require "
            "confirmation unless --yes is given. Notification subscription "
            "may use BlueZ's standard CCCD write."
        ),
    )
    parser.add_argument(
        "--version", action="version", version=f"{TOOL_NAME} {TOOL_VERSION}"
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    scan = subparsers.add_parser(
        "scan",
        help="scan BLE advertisements and save JSON/text reports",
        description="Scan BLE advertisements, including manufacturer and service data.",
    )
    scan.add_argument(
        "--duration", type=float, default=10.0, metavar="SEC",
        help="scan duration in seconds (default: 10)",
    )
    add_scan_common(scan)
    scan.add_argument("--name-contains", metavar="TEXT", help="filter advertised name")
    scan.add_argument("--min-rssi", type=int, metavar="DBM", help="filter weak devices")
    scan.add_argument(
        "--service-uuid", action="append", metavar="UUID",
        help="filter by service UUID (short fff0 or full UUID; repeatable)",
    )
    scan.add_argument("--named-only", action="store_true", help="hide unnamed devices")
    add_output_args(scan)
    scan.set_defaults(handler=run_scan)

    inspect = subparsers.add_parser(
        "inspect",
        help="connect read-only and dump GATT plus optional notifications",
        description=(
            "Connect read-only to one selected device and dump services, "
            "characteristics, descriptors, properties and values."
        ),
    )
    add_target_args(inspect)
    inspect.add_argument(
        "--read-timeout", type=float, default=4.0, metavar="SEC",
        help="per-characteristic/descriptor read timeout (default: 4)",
    )
    inspect.add_argument(
        "--watch", type=float, default=0.0, metavar="SEC",
        help=(
            "subscribe to notify/indicate for SEC seconds and hex-dump packets "
            "(default: 0, no subscription)"
        ),
    )
    inspect.add_argument(
        "--no-read-values", action="store_true",
        help="do not read characteristic values",
    )
    inspect.add_argument(
        "--no-read-descriptors", action="store_true",
        help="list descriptors but do not read descriptor values",
    )
    add_output_args(inspect)
    inspect.set_defaults(handler=run_inspect)

    command_names = ", ".join(sorted(sp.COMMANDS))
    send = subparsers.add_parser(
        "send",
        help="send a named Sports+ command to the selected watch",
        description=(
            "Build and send a Sports+ protocol command (16-byte frame to "
            "characteristic fff6), then listen for decoded responses. "
            "Available commands: " + command_names
        ),
    )
    send.add_argument("command_name", metavar="COMMAND",
                      help=f"one of: {command_names}")
    add_target_args(send)
    send.add_argument("--day", type=int, default=0, metavar="N",
                      help="history day index: 0=today (0x07/0x43: 0..14, 0x50: 0..6)")
    send.add_argument("--alarm-index", type=int, metavar="N",
                      help="alarm index 0..2 for 'alarm' (default: read all three)")
    send.add_argument("--alarm-id", type=int, default=1, metavar="N",
                      help="alarm id 1..3 for 'set-alarm' (default: 1)")
    send.add_argument("--time", metavar="HH:MM",
                      help="alarm time for 'set-alarm'")
    send.add_argument("--days", metavar="LIST",
                      help="comma-separated repeat days for 'set-alarm', "
                           "e.g. mon,tue,wed,thu,fri")
    send.add_argument("--off", action="store_true",
                      help="disable the alarm for 'set-alarm'")
    send.add_argument("--app-id", type=int, default=16, metavar="N",
                      help="push app id 0..16 for 'push' (default: 16)")
    send.add_argument("--text", default="", metavar="TEXT",
                      help="notification text for 'push'")
    send.add_argument("--wait", type=float, default=5.0, metavar="SEC",
                      help="listen for responses after sending (default: 5, 0=off)")
    add_write_safety_args(send)
    send.set_defaults(handler=run_send)

    write = subparsers.add_parser(
        "write",
        help="write one raw 16-byte hex frame to the selected watch",
        description=(
            "Strictly validate a raw 16-byte Sports+ frame (length + "
            "checksum) from hex text and write it to characteristic fff6. "
            "Example: write '07 00 00 00 00 00 00 00 00 00 00 00 00 00 00 07'"
        ),
    )
    write.add_argument("hex", metavar="HEX",
                       help="16-byte frame as hex ('01 26 ...' or '0126...')")
    add_target_args(write)
    write.add_argument("--wait", type=float, default=5.0, metavar="SEC",
                       help="listen for responses after sending (default: 5, 0=off)")
    add_write_safety_args(write)
    write.set_defaults(handler=run_write)

    listen = subparsers.add_parser(
        "listen",
        help="connect and decode Sports+ notifications from the selected watch",
        description=(
            "Connect to the selected device, subscribe to characteristic "
            "fff7 and decode incoming 16-byte frames. Never writes "
            "application-level commands."
        ),
    )
    add_target_args(listen)
    listen.add_argument("--duration", type=float, default=30.0, metavar="SEC",
                        help="listen duration in seconds (default: 30)")
    listen.add_argument(
        "--jsonl", metavar="PATH",
        help="JSONL session log (default: output/session_<UTC>_<MAC>.jsonl)",
    )
    listen.add_argument(
        "--no-jsonl", action="store_true",
        help="do not write the JSONL session log",
    )
    listen.set_defaults(handler=run_listen)
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if getattr(args, "duration", 1) <= 0:
        parser.error("--duration must be greater than 0")
    if getattr(args, "scan_time", 1) <= 0:
        parser.error("--scan-time must be greater than 0")
    if getattr(args, "watch", 1) < 0:
        parser.error("--watch must be zero or greater")
    if args.command == "inspect" and args.index is not None and args.index < 0:
        parser.error("--index must be zero or greater")
    if args.command in ("send", "write", "listen") and args.index is not None and args.index < 0:
        parser.error("--index must be zero or greater")
    if args.command == "send":
        if args.command_name not in sp.COMMANDS:
            parser.error(
                f"unknown command {args.command_name!r}; "
                f"choose from: {', '.join(sorted(sp.COMMANDS))}"
            )
        if args.command_name == "set-alarm" and not args.time:
            parser.error("send set-alarm requires --time HH:MM")
        if args.command_name == "push" and not args.text:
            parser.error("send push requires --text TEXT")
    if args.command in ("send", "write") and getattr(args, "wait", 1) < 0:
        parser.error("--wait must be zero or greater")
    try:
        return asyncio.run(args.handler(args))
    except KeyboardInterrupt:
        sys.stderr.write("\ninterrupted\n")
        return 130
    except CliError as exc:
        sys.stderr.write(f"error: {exc}\n")
        return 2
    except sp.ProtocolError as exc:
        sys.stderr.write(f"protocol error: {exc}\n")
        return 2
    except BleakError as exc:
        sys.stderr.write(f"BLE error: {exc}\n")
        return 2
    except OSError as exc:
        sys.stderr.write(f"OS error: {exc}\n")
        return 2
    except Exception as exc:
        if os.environ.get("SPORTS_BLE_DEBUG"):
            raise
        sys.stderr.write(f"unexpected error: {type(exc).__name__}: {exc}\n")
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
