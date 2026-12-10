# Sports+ — Skmei 手表应用（1301 / XWatch）Android 版

**[Русская версия → README.md](README.md) | [English version → README.en.md](README.en.md)**

适用于兼容 **Sports+** 协议的 **Skmei** 智能手表的 Flutter 应用（俄语界面）。
已在 **Skmei 1301** 上验证，该手表在 BLE 扫描时显示为 **XWatch**。
这是 Sports+ / Wearfit 官方应用的开放源代码替代品：无云服务、无需账号、
无广告——手表通过蓝牙低功耗直接连接到手机。

当前版本：**1.1.8+10**。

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
- 在手表的三个闹钟槽位中添加、编辑、启用和禁用闹钟，支持指定日期的单次闹钟及响铃后自动关闭；
- 按类别或单个应用设置通知，可选择“其他”中的具体应用；在 Skmei 1301 上，Telegram、MAX 和其他应用通过可用的 WeChat 通道发送；支持转发来电、短信和系统通知；
- 诊断通知数据帧和 BLE 通信日志；
- 前台服务，在 Activity 最小化后保持连接。

单次闹钟会将所选日期对应的星期发送给手表，并由 Android 通过 `AlarmManager`
安排关闭槽位。该计划在手机重启后保留；如果手表暂时不可用，则在下次连接时关闭。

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

## CI/CD 与 GitHub Releases

[.github/workflows/android-apk.yml](../.github/workflows/android-apk.yml)
workflow 会检查代码、运行测试，并为 pull request、`main` 分支的变更以及通过
**Actions → Android APK** 手动触发的任务构建 `SportsPlus.apk`。APK 作为
workflow artifact 保留 14 天。

首次发布标签版本前，请在 **Settings → Secrets and variables → Actions**
中添加四个 repository secrets：

- `ANDROID_KEYSTORE_BASE64` — Base64 编码的 keystore
  （`base64 -w 0 keystore.jks`）；
- `ANDROID_KEYSTORE_PASSWORD` — keystore 密码；
- `ANDROID_KEY_ALIAS` — 密钥别名；
- `ANDROID_KEY_PASSWORD` — 密钥密码。

请妥善保存原始 keystore 和密码：在手机上更新应用时必须使用相同的签名。
无标签的构建使用 debug 签名；未配置全部四个 secrets 时，不会发布标签版本。

更新 `pubspec.yaml` 中的 `version`，然后创建并推送以 `v` 开头的标签：

```bash
git tag v1.1.5
git push origin v1.1.5
```

Workflow 会将 `SportsPlus.apk` 附加到对应的 GitHub Release。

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

`WatchConnectionService` 是类型为 `connectedDevice` 的原生前台服务，也是
`BluetoothGatt` 的唯一所有者。它负责发现 FFF0、订阅 FFF7、完成时间同步和
配置握手、串行执行所有写入，并通过 Android autoConnect 自动重连。MAC 地址和
自动连接许可保存在原生存储中。进程被回收后，`START_STICKY` 会重建真正的
GATT 客户端，无需 Activity 或 Flutter engine。手动断开会停止服务和自动连接。

Flutter 通过原生 backend 扫描设备并发送命令，现有 Dart 编解码器继续解析
手表响应。关闭 Activity 只会取消 UI 订阅；重新打开时会获取当前状态快照，
不会中断 GATT。

来电、短信和系统通知由原生 dispatcher 过滤，并通过同一 GATT 队列发送。
Flutter 仅接收投递诊断。“其他”应用的选择保存在原生存储中，并在 BLE 发送前
按 package name 过滤，因此 UI 最小化或 Flutter 进程重启后仍然生效；列表仅
包含具有 launcher 活动的应用，已选包会保留。断线会取消消息尚未发送的帧，
旧通知不会留待以后发送。

在 Android 12+ 上，“改善后台连接”按钮会打开系统 Companion Device 关联界面。
在 Android 13+ 上，应用还会监听手表的出现，以便系统唤醒连接。重启和更新
软件包后也会恢复已保存的连接。安装此版本后需打开应用一次，将上次设备和
设置迁移到原生存储。

强制停止后需要手动启动，这是 Android 的预期限制。包括 TECNO Hiber 在内的
某些定制系统可能还要求厂商自启动或后台运行权限；服务无法绕过用户或厂商的
完全限制。连接卡片仍提供电池优化豁免入口。

连接后立即请求电量、当前活动摘要和闹钟。Flutter UI 运行期间每 5 分钟刷新
一次状态。完整的 15 天历史记录在“历史”页面通过按钮刷新。Skmei 1301 对电量
查询返回的全零响应是无测量数据的回显，日志记录为“未提供电量”而非 `0 %`。

## 检查

```bash
dart analyze
flutter test
(cd android && ./gradlew :app:testDebugUnitTest)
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
