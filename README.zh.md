# Skmei 智能手表应用 — Sports+（XWatch、Skmei 1301）Android 与 PC 版

**[Русская версия → README.md](README.md) | [English version → README.en.md](README.en.md)**

**Skmei 智能手表官方 Sports+ / Wearfit 应用的开放源代码替代品。**
一个带俄语界面的 Android 应用和一个 Linux 命令行诊断工具，通过蓝牙低功耗
（BLE）直接与 **Skmei 1301（XWatch）** 及其他使用 Sports+ 协议
（BLE 服务 `FFF0`）的 Skmei 手表通信。

如果您正在寻找 Skmei 手表应用——如何将 Skmei 手表连接到手机、同步步数和
卡路里、在手表上设置闹钟或接收通知——本项目无需第三方云服务或注册即可完成
这些任务。

项目包含两个独立的工具：

- **`sportplus_flutter/`** — 俄语界面的 Android 应用；
- **`pc_ble/`** — 基于 Python 的 Linux 命令行诊断工具。

## 支持的手表

- **Skmei 1301 / XWatch** — 已在真实设备上验证；
- 其他兼容 **Sports+** 协议的 Skmei 智能手表及仿品（Wearfit / Sports+
  应用）：具有 `FFF0` BLE 服务、写入特征 `FFF6` 和通知特征 `FFF7` 的设备，
  扫描时通常显示为 **XWatch**。

## Android 应用

主要功能：

- 扫描、连接手表并自动重连；
- 时间同步和当前活动数据读取；
- 15 天的步数和卡路里历史记录，7/15 天图表；
- 管理三个闹钟槽位，支持指定日期的单次闹钟；
- 将电话、短信和系统通知推送到手表，可选择单个应用（包括“其他”中的具体应用）；在 Skmei 1301 上，Telegram、MAX 和其他应用通过 WeChat 兼容通道发送；
- 本地保存历史记录、设置、上次设备和 BLE 日志；
- 前台服务，在应用最小化后保持连接。

需要 Flutter stable、Android SDK 和 JDK 17。手机最低版本为
Android 7.0（API 24）。

```bash
cd sportplus_flutter
flutter pub get
flutter run
```

Release 构建：

```bash
flutter build apk --release
```

生成的文件位于
`sportplus_flutter/build/app/outputs/flutter-apk/app-release.apk`。
`build/` 目录和 APK 文件不包含在 Git 中。

检查：

```bash
dart analyze
flutter test
```

详情：[Android 应用 README](sportplus_flutter/README.zh.md)。

## PC 诊断工具

该工具在 Linux 上运行，依赖 BlueZ 和 Python 3.10+。它可以扫描 BLE、读取
GATT、订阅通知、发送 Sports+ 命令，并将报告保存为 JSON、TXT 和 JSONL
格式。

```bash
cd pc_ble
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
chmod +x sportsplus-ble

# 查找设备
./sportsplus-ble scan --duration 15

# 读取所选设备的 GATT
./sportsplus-ble inspect --name XWatch

# 在不连接和不发送的情况下验证数据帧
./sportsplus-ble send battery --address AA:BB:CC:DD:EE:FF --dry-run
```

`send` 和 `write` 命令可能会改变手表状态。请仅在您自己的设备上使用，并先
通过 `--dry-run` 验证数据帧。

详情：[PC 工具 README](pc_ble/README.zh.md)。

## 仓库结构

```text
sportplus_flutter/   Android 应用、Sports+ 协议编解码器和测试
pc_ble/              Python CLI、协议模块和文档
```

## 常见用途

本节面向通过搜索引擎访问的用户。本项目涵盖 Skmei 手表用户的典型需求：

- 替代 Wearfit / Sports+ 的 **Skmei 1301** 手表应用；
- 通过蓝牙将 Skmei 手表连接到手机，无需账号；
- 与 Android 同步步数、卡路里、距离和心率；
- Skmei 手表上的闹钟和通知（来电、短信）；
- Sports+ BLE 协议逆向工程（服务 `FFF0`，命令 `FFF6`/`FFF7`）。

关键词：Skmei 手表应用、Skmei 1301、XWatch、Wearfit 替代品、Sports+ 协议、
智能手表蓝牙连接、Android 手表应用。
