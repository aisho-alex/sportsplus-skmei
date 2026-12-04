# Sports+ — Skmei 手表应用（1301 / XWatch）Android 版

**[Русская версия → README.md](README.md) | [English version → README.en.md](README.en.md)**

适用于兼容 **Sports+** 协议的 **Skmei** 智能手表的 Flutter 应用（俄语界面）。
已在 **Skmei 1301** 上验证，该手表在 BLE 扫描时显示为 **XWatch**。
这是 Sports+ / Wearfit 官方应用的开放源代码替代品：无云服务、无需账号、
无广告——手表通过蓝牙低功耗直接连接到手机。

当前版本：**1.1.4+6**。

## 支持的手表

- **Skmei 1301 / XWatch** — 完整支持，已在真实设备上验证；
- 其他使用 Sports+ 协议、具有 `FFF0` BLE 服务（写入 `FFF6`，通知 `FFF7`）
  的 Skmei 型号及类似手表——核心功能应可正常工作，欢迎在 issues 中反馈结果。

## 功能

- BLE 扫描、选择手表、连接和断开；
- 启动时自动连接已保存的手表，意外断开后自动重连；
- 时间同步；
- 当前步数、卡路里、距离和心率（当手表上报这些数据时）；连接后及每 5 分钟
  请求一次数据；
- 15 天步数和卡路里历史记录，7/15 天图表及每日精确数值；
- 在手表的三个闹钟槽位中添加、编辑、启用和禁用闹钟；
- 通知设置，转发来电、短信和系统通知；
- 诊断通知数据帧和 BLE 通信日志；
- 前台服务，在 Activity 最小化后保持连接。

最近加载的历史记录、通知设置、上次使用的手表以及最多 300 条日志通过
`SharedPreferences` 保存在本地。连续的日志事件合并为一次延迟保存；连接、
历史记录和清除日志则立即保存。

## 要求

- 支持 Dart 3.12 的 Flutter stable；
- 构建需要 Android SDK 37 和 JDK 17；
- 手机需 Android 7.0（API 24）或更高版本；
- 手表需具有 BLE 服务 `FFF0`、写入特征 `FFF6` 和通知特征 `FFF7`。

真实 BLE 传输仅在 Android 上使用。`MockBleTransport` 保留在项目中，用于
无需手表的单元测试和 widget 测试。

## 运行与构建

```bash
cd sportplus_flutter
flutter pub get
flutter run -d <android-device>
```

构建：

```bash
flutter build apk --debug
flutter build apk --release
```

构建结果位于 `build/app/outputs/flutter-apk/`。

## Android 权限

应用仅在执行相应操作时请求权限：

- “附近的设备” — 在 Android 12+ 上搜索和连接手表；
- 位置信息 — 在旧版 Android 上进行 BLE 扫描；
- 通知访问权限 — 转发系统通知；
- 电话、通话记录和联系人 — 来电显示和联系人姓名；
- 短信 — 转发收到的消息；
- Android 13+ 通知权限 — 前台服务状态；
- 电池优化豁免 — 当 Android 或厂商定制系统暂停 BLE 进程时，通过
  “允许后台运行”按钮请求。

如果权限被永久拒绝，应用会显示跳转到系统设置的入口。当
`messagePush=true` 时，发送事件 `0x4D` 和文本数据帧。Skmei 1301 对配置
查询返回全零回显，无法反映固件能力，因此对其使用经过验证的文本兼容模式。
当 `messagePush=false` 可靠或未收到响应时，仅发送声音/振动事件 `0x4D`。

## 后台运行

连接后启动类型为 `connectedDevice` 的 `WatchConnectionService`，并将
Flutter engine 保存在 `FlutterEngineCache` 中。断开后按 1、2、4、8、16 秒，
之后每 30 秒重试重连。手动断开连接会停止重连循环和前台服务。

强制停止进程会终止活动的 BLE 连接，但已保存的历史记录、设置和上次设备会在
下次启动时恢复。应用将自动重新连接，无需重新扫描；临时错误使用相同的重试
计划。手动断开连接会停止自动循环。

临时断开显示为“正在重新连接…”状态并写入日志，但不会弹出 SnackBar 队列：
此处无需用户操作。如果系统限制后台运行，连接卡片会提供打开系统电池优化
豁免请求的入口。在某些定制系统（包括 TECNO Hiber）上，可能还需要厂商特定的
自启动或省电设置；仅靠前台服务无法解除此类冻结。

连接后立即请求电量、当前活动摘要和闹钟。连接期间每 5 分钟刷新一次状态。
完整的 15 天历史记录在“历史”页面通过按钮刷新。Android 写入错误
`GATT_ERROR 133` 被视为连接丢失并触发常规重连流程。Skmei 1301 对电量查询
返回的全零响应是无测量数据的回显，日志记录为“未提供电量”而非 `0 %`。

## 检查

```bash
dart analyze
flutter test
```

测试套件涵盖协议、控制器、权限、历史记录、图表、通知、状态持久化、后台
运行和自动重连。

## 结构

```text
lib/
  core/
    models/         # 活动、设备、闹钟、设置
    protocol/       # Sports+ 数据帧、命令、解析器和历史记录组装
    transport/      # Android BLE 和测试用 mock
    notifications/  # Android 系统通知
    permissions/    # 运行时权限
    app_controller.dart
  ui/
    pages/          # 概览、历史、闹钟、通知、日志
    widgets/        # 卡片、图表、指标和对话框
android/            # 原生服务、电话、短信和清单文件
test/               # 单元测试和 widget 测试
```

如需从电脑诊断 BLE，请使用 [`pc_ble`](../pc_ble/README.zh.md)。

## 常见问题

**如何将 Skmei 手表连接到手机？**
打开蓝牙，启动应用，授予“附近的设备”权限，然后在扫描列表中选择手表
（通常显示为 XWatch）。之后应用会自动连接。

**它可以替代 Wearfit / Sports+ 吗？**
可以。对于支持的型号，它可替代官方应用：时间同步、步数、卡路里和 15 天
历史记录、闹钟、来电和消息通知——无需注册，数据不会发送到云端。

**哪些手表决对可用？**
已在 Skmei 1301（XWatch）上验证。其他具有 `FFF0` BLE 服务的 Skmei 手表
使用相同的 Sports+ 协议，核心功能应可正常工作。

关键词：Skmei 手表应用、Skmei 1301、XWatch、Wearfit、Sports+、智能手表
蓝牙连接手机、Android 手表应用。
