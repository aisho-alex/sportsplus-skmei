# pc_ble — BLE Sports+/Skmei 诊断与协议工具

**[Русская версия → README.md](README.md) | [English version → README.en.md](README.en.md)**

一个基于 Python + Bleak/BlueZ 的自包含 Linux 命令行工具，用于 BLE 诊断和
Sports+ 协议（16 字节数据帧）操作：

- 扫描设备，显示名称、MAC、RSSI、厂商数据、服务数据和服务 UUID；
- 通过 `--address`、`--name`、`--index` 或交互方式选择设备；
- 只读 GATT 连接；
- 完整的 services / characteristics / descriptors 列表及其属性和值；
- 机器可读的 JSON 和文本报告；
- notify/indicate 订阅，附传入数据包的 hex 转储；
- 启发式识别 Sports+ 候选设备（服务 `fff0` 或 Skmei/Sports+ 名称）；
- 协议命令（`send`、`write`、`listen`）：构建/解析 16 字节数据帧并严格
  校验 checksum，解码手表响应，JSONL TX/RX 日志便于与抓包对比。

文件：

- `sportsplus_ble.py` — CLI（scan / inspect / send / write / listen）；
- `sportsplus_protocol.py` — 纯协议模块：数据帧、checksum、BCD、出站命令
  builder、入站解码器、命令注册表。与 Dart 编解码器
  `sportplus_flutter/lib/core/protocol` 字节级一致（已通过所有共有 builder
  的交叉运行验证）。

## 要求

- 装有 BlueZ 且适配器已启用的 Linux；
- Python 3.10+；
- 可访问 BlueZ 系统 D-Bus。通常 `bluetooth` 组的用户权限即可；扫描不需要
  `sudo`。
- `bluetoothctl` 工具便于检查适配器。

检查适配器：

```bash
bluetoothctl show
```

输出中应包含 `Powered: yes`。

## 安装

```bash
cd pc_ble
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
chmod +x sportsplus-ble
```

`Bleak` 安装在 `pc_ble/.venv` 本地，不会更改系统 Python。

## 快速开始

```bash
cd pc_ble

# 1. 扫描 15 秒，输出到终端 + JSON/TXT 保存到 output/
./sportsplus-ble scan --duration 15

# 2. 从最新扫描结果中交互式选择设备并读取 GATT
./sportsplus-ble inspect

# 或按索引选择上次扫描的设备
./sportsplus-ble inspect --index 0

# 或直接按 MAC 地址
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF

# 或按名称片段；如有多个匹配将弹出选择
./sportsplus-ble inspect --name Skmei
```

所有命令都将报告打印到 stdout。默认情况下 JSON 和 TXT 保存到
`pc_ble/output/`；路径打印到 stderr。`--no-save` 可禁用文件保存。

## 扫描

```bash
./sportsplus-ble scan --duration 20
./sportsplus-ble scan --duration 30 --named-only
./sportsplus-ble scan --min-rssi -85
./sportsplus-ble scan --service-uuid fff0
./sportsplus-ble scan --name-contains SKMEI --duration 30
./sportsplus-ble scan --json /tmp/scan.json --report /tmp/scan.txt
```

JSON 中包含：

- `address`、`name`、`local_name`、`rssi`、`tx_power`；
- 带公司 ID 和完整 hex 的 `manufacturer_data`；
- 带 UUID 和 hex 的 `service_data`；
- `service_uuids`、发现次数、最后数据包时间；
- `likely_sportsplus` 和 `candidate_reasons`。

设备索引是设备在上次扫描按 RSSI 排序列表中的位置。扫描结果缓存在
`pc_ble/.last_scan.json` 中，有效期 15 分钟；`inspect --index` 使用的正是
该缓存。

## 读取 GATT

```bash
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF --no-read-values
./sportsplus-ble inspect --address AA:BB:CC:DD:EE:FF --no-read-descriptors
```

输出和 JSON 包含：

- service UUID、handle、描述；
- characteristic UUID、handle、所属 service UUID、属性；
- 所有可读 characteristic 的值；
- descriptor UUID、handle 和值；读取错误单独记录；
- MTU 和连接状态；
- 是否发现 Sports+ 配置文件（`service fff0`、`char fff6/fff7`）；
- 单个操作的错误不会中断整个报告。

某些 characteristic 和 descriptor 可能需要加密、bonding 或预先握手。
此时报告中会出现 `read_error`，其余数据仍会保存。

## Notify / indicate 与 hex 转储

```bash
./sportsplus-ble inspect --index 0 --watch 20
./sportsplus-ble inspect --name SKMEI --watch 30
```

`--watch` 期间，工具订阅所有具有 `notify`/`indicate` 属性的
characteristic。传入数据包立即打印：

```text
[    0.417s] NOTIFY   0000fff7-0000-1000-8000-00805f9b34fb handle=0x0021 len= 12  AA 55 01 ... |.U..|
```

事件同时保存到 JSON（`notifications.events`），包含 UTC 时间、单调时间
偏移、UUID、handle、类型、长度和 hex。

订阅可能涉及由 BlueZ/Bleak 执行的标准 CCCD（Client Characteristic
Configuration Descriptor）写入。这不是手表协议命令。默认 `--watch 0` 时
不订阅，也不写 CCCD。

## Sports+ 配置文件

- service UUID `0000fff0-0000-1000-8000-00805f9b34fb`；
- 写入用 characteristic `fff6`；
- 通知用 characteristic `fff7`。

所有协议数据帧恰好 16 字节：`b[0]` 为操作码，`b[15]` 为 checksum
（字节 0..14 之和对 256 取模），日期/时间为 BCD 格式，多字节整数为大端序。

## 协议命令（写入手表）

`send`、`write` 和 `listen` 使用与 `inspect` 相同的设备选择模型
（`--address` / `--name` / `--index` / 交互式）。写入操作的额外保护措施：

- 发送前始终打印设备 MAC 和每个数据帧的 hex；
- 不带 `--yes` 时需要交互式确认（输入 `yes`）；非交互模式下不带 `--yes`
  的命令会被拒绝；
- `--dry-run` 显示 MAC + hex 并写入 JSONL，但不连接设备；
- 仅当设备具有 `fff6` characteristic（优先在 `fff0` 服务中）时才执行写入，
  否则命令被拒绝；
- 每个数据帧发送前都会重新校验（16 字节 + checksum）；
- 所有 TX/RX hex 和解码事件写入 JSONL（默认
  `output/session_<UTC>_<MAC>.jsonl`，`--jsonl PATH`，`--no-jsonl`）。

### send — 命名命令

```bash
# 仅预览，不发送
./sportsplus-ble send battery --address AA:BB:CC:DD:EE:FF --dry-run

# 时间同步（0x01，PC 本地时间，BCD）
./sportsplus-ble send sync-time --address AA:BB:CC:DD:EE:FF

# 查询类命令（不修改手表设置）
./sportsplus-ble send battery --index 0          # 0x13 电量
./sportsplus-ble send device-config --index 0    # 0x62 类型/配置
./sportsplus-ble send firmware --index 0         # 0x27 固件版本
./sportsplus-ble send alarm --index 0            # 0x24 全部三个闹钟
./sportsplus-ble send alarm --alarm-index 1 ...  # 0x24 单个闹钟
./sportsplus-ble send sleep-window|sedentary|hr-window|reminders|brightness ...

# 历史记录
./sportsplus-ble send history-summary --day 0 ...  # 0x07 运动摘要 (0..14)
./sportsplus-ble send history-sport --day 1 ...    # 0x43 详细运动 (0..14)
./sportsplus-ble send history-heart --day 0 ...    # 0x50 详细心率 (0..6)
./sportsplus-ble send hr-history ...               # 0x56 简要心率历史

# 实时数据：0x55 启动 0x09 数据帧流（步数/心率/卡路里/距离）
./sportsplus-ble send realtime --wait 30 ...

# 写入类命令（会改变手表状态——请谨慎使用并确认）
./sportsplus-ble send find-device ...
./sportsplus-ble send set-alarm --alarm-id 1 --time 07:30 --days mon,tue,wed,thu,fri ...
./sportsplus-ble send push --app-id 16 --text "Hello" ...   # 实验性
```

Push（`0x70+appId`）使用 Sports+ 分片：文本按 13 字节分包（≤258 字节，
≤20 包）；多包消息的最后一个包编号为 `0x13`，单包消息（≤13 字节）以编号 0
的帧发送，**并附加空的终止帧** `b[1]=0x13`。

`--wait SEC`（默认 5）— 发送后监听响应的时长；接收到的数据帧会被解码
（电量 %、实时数据、闹钟、时间窗口、配置、抬腕亮屏 0x4E、历史槽位）并输出
到 stdout 和 JSONL。

### write — 任意 hex 数据帧

```bash
./sportsplus-ble write '07 00 00 00 00 00 00 00 00 00 00 00 00 00 00 07' \
    --address AA:BB:CC:DD:EE:FF --dry-run
```

Hex 支持以下格式：`01 26 12`、`01:26:12`、`0x01,0x26`、`0126 12`。
数据帧严格校验：必须恰好 16 字节且 checksum 正确，否则命令在任何连接之前
即被拒绝。

### listen — 解码通知

```bash
./sportsplus-ble listen --index 0 --duration 60
```

仅订阅 `fff7`（协议通道），不对手表执行任何写入。每个接收到的数据帧以解码
形式打印，并与原始 hex 一起写入 JSONL；checksum 错误的帧标记为 `invalid`，
不会被静默丢弃。

### JSONL 格式

每行一个事件，带 UTC 时间戳 `ts`：

```json
{"ts": "...", "kind": "session_start", "command": "send battery", "address": "...", "frames": [...]}
{"ts": "...", "kind": "tx", "address": "...", "label": "0x13 battery query", "hex": "1300...0013", "hex_spaced": "13 00 ... 13"}
{"ts": "...", "kind": "rx", "address": "...", "decoded": {"type": "battery", "opcode_hex": "0x13", "percent": 70, "hex": "1307..."}}
```

`kind`：`session_start`、`connected`、`tx`、`rx`、`disconnected`、`aborted`。
`decoded` 与 `sportsplus_protocol.decode_frame` 返回的字典相同。

## 真机验证：Skmei 1301（2026-12-02）

Skmei 1301 手表以 **XWatch** 名称广播，广播中即可见 `fff0` 服务——
`--service-uuid fff0` 或扫描中的 `Candidate: YES` 列无需猜测名称即可识别。
完整流程（扫描 → inspect → sync-time → 查询 → 历史记录）实机运行无 CLI
错误；含原始数据帧的详细报告见 `SKMEI_1301_LIVE.md`，JSONL 会话见
`output/session_20261202T*_0055445B50D8.jsonl`。

该固件的实际特点（解读输出时请注意）：

- GATT：`fff6` = read+write（读取被拒绝并返回错误 `0x80`——这是正常现象），
  `fff7` = notify，MTU 23；无自发通知（已用 45 秒 listen 验证）。
- 连接后仅需 `send sync-time`（0x01）——历史记录
  （`history-summary`/`history-sport`/`history-heart`）无需完整应用握手
  （不需要 0x02/0x0B/0x0F/0x37）即可返回。
- `battery`（0x13）、`firmware`（0x27）、`device-config`（0x62）、
  `hr-history`（0x56）返回零负载的请求回显：电量 0 %、版本为零、类型为 0。
  这是固件行为，不是解码器错误。
- `realtime`（0x55）有 ack 确认，但心率传感器未接触皮肤时 `0x09` 数据帧流
  不会启动（等待 60 秒仍为空）。
- `history-sport` 恰好返回 96 帧（槽位 0..95，标记 `b[1]=0xF0`）；该固件的
  睡眠半字节始终为 0，解码器如实显示为每个槽位“深睡 15 分钟”——数据帧中
  没有真实的睡眠数据。

## 安全与限制

- 仅通过显式的 `--address/--name/--index` 或交互选择后才连接；不会自动连接
  所有发现的设备。
- `scan` 和 `inspect` 不对手表执行应用层写入；`listen` 仅写入订阅所需的标准
  CCCD（通过 BlueZ/Bleak）。
- `send`/`write` 是仅有的写入 `fff6` 的命令。它们要求显式选择设备、打印
  MAC + hex、请求确认，并提供 `--dry-run`。请勿用于他人设备。
- 工具不执行 pairing/bonding，除明确指定的写入命令（`sync-time`、
  `set-alarm`、`find-device`、`realtime`、`push`）外不更改任何设置。
- 请勿连接他人的已知设备（耳机、键盘、传感器），即使在扫描中可见。
- `--watch` 和 `listen` 有意设计为需显式启用。

## JSON 格式

根结构：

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

`inspect` 额外包含 `target`、`connection`、`gatt` 和 `notifications`。
JSON 供脚本后续处理；文本报告是人类可读的副本。

## 故障排查

- `No Bluetooth adapters found` — 检查 `bluetoothctl show`、适配器电源和
  D-Bus 访问权限。
- `org.bluez.Error.NotReady` — 适配器已关闭或仍在初始化。
- `InProgress`/`AlreadyExists` — 在上一次扫描结束后重试，或将设备与另一个
  客户端断开。
- 设备不可见 — 手表需处于唤醒状态且未连接手机；增大 `--duration` 并检查
  `--named-only`/过滤器。
- `--watch` 时无数据包 — 并非所有 characteristic 都能在握手前开启 notify；
  这是预期行为，记录在 `notifications.failed` 中。
