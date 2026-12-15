# koi_printer 生态系统 (Ecosystem)

![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)
![Coverage](https://img.shields.io/badge/coverage_gate-90%25-brightgreen.svg)
全新架构的 V4 打印机聚合防腐层门面包。彻底替代旧版 `xii_bluetooth`。

当前版本为 0.3.0，基于 Flutter 3.50.1 / Dart 3.14.0。连接层使用
`universal_ble` 2.3.0、`flutter_classic_bluetooth` 1.2.0 和结构化 TCP
`host + port` 配置；USB 仍未实现。

## 架构组成

- **`koi_printer_command`** 提供纯 Dart 数据模型、JSON 序列化和 ESC/POS、TSPL、CPCL、ZPL 渲染器。
- **`koi_printer_connection`** (Plugin): 硬件通信聚合层，支持 BLE (`KoiBleAdapter`)、Classic Bluetooth (`KoiClassicBtAdapter`)、局域网 (`KoiNetworkAdapter`) 以及全局扫码枪键盘监听 (`KoiKeyboardScanner`)，自带 MTU 分片、单输入流响应协调和可取消重连。
- **`koi_printer`** (当前包): 面向业务开发的终极门面。

## 核心能力 (Phase 1-6)

- [x] **双机独立管理**: 无论您连接多少台设备，体系内支持 `ticket` (小票) 与 `label` (面单) 两个通道独立执行与管理。
- [x] **模板驱动 (`KoiPrintTemplate`)**: 支持直接构建复杂的响应式联单(如客户联/存根联)和 1D/2D 面单，全部采用 `sealed class` 隔离。
- [x] **设备能力库 `PrinterProfile`**: 内置市面主流设备 (芯烨/芝科/佳博/通用等) 能力模型，自动适配最佳打印指令和速率 `DelayProfile` 曲线。
- [x] **所见即所得的预览 `KoiPreviewRenderer`**: 流式结构 (`ESC`) 和绝对坐标空间结构 (`TSPL/CPCL`) 可以按实际点宽与 DPI 预览；原生字体、固件码图和机械进纸效果需要真机校准。
- [x] **可复现验证**: 四包分别检查业务源码清单与 90% 覆盖率门槛；测试日志和真机验证状态单独留存。

## 开发与贡献 (Development & Contribution)

为保证代码质量和 CI 稳定性，我们在项目中加入了 Git Pre-commit Hook (会自动执行 `dart format` 和 `flutter analyze`)。
如果您要在本地参与开发，请先执行以下命令配置 Git Hooks 路径：

```bash
git config core.hooksPath .githooks
```

## 如何使用 (Quick Start)

### 1. 动态模板解析与打印

这是最强大的用法：后台直接下发 JSON，App 仅做渲染壳。

```dart
import 'package:koi_printer/koi_printer.dart';

Future<KoiPrintResult> printTemplate(
  KoiPrinterManager manager,
  String templateJson,
  Map<String, dynamic> data,
) {
  final document = koiPrintDocumentFromJsonString(templateJson);
  return manager.submit(KoiPrintRequest(documents: [document], data: data));
}
```

### 扫描并连接

```dart
import 'package:shared_preferences/shared_preferences.dart';

// 1. 初始化存储 (用于记录绑定过的硬件设备)
final prefs = await SharedPreferences.getInstance();
final storage = KoiPrinterStorage(prefs);

// 2. 注入建立管理器
final manager = KoiPrinterManager(
  storage: storage,
  ticketAdapter: KoiBleAdapter(),
  labelAdapter: KoiBleAdapter(),
);

// 3. 使用与传输匹配的强类型配置进行连接
await manager.connectTicketPrinter(
  const KoiBleConnectionConfig(
    deviceName: 'Ticket printer',
    deviceId: 'XX:XX:XX:XX:XX',
  ),
);
```

### 3. 所见即所得的预览

宿主示例直接依赖 `material_ui: ^1.11.1`，请在应用的 `pubspec.yaml` 中声明。

开发和调试时，可以直接把文档渲染到屏幕上：

```dart
import 'package:material_ui/material_ui.dart';
import 'package:koi_printer/koi_printer.dart';

class PrinterPreview extends StatelessWidget {
  const PrinterPreview({required this.document, super.key});
  final KoiPrintDocument document;
  @override
  Widget build(BuildContext context) => KoiPreviewRenderer.build(
    document: document,
    paperWidthPx: 380,
  );
}
```

## ZPL 物流标签

用 ZPL 设备能力配置连接标签打印机后，在 `KoiPrintRequest.options` 中传入
`KoiPrintOptions(protocol: KoiCommandProtocol.zpl)`。SDK 会展开模板、准备中文位图、
检查全部页面并排队发送。编辑器预览和 SDK 中文输出共用内置 Sarasa 字体，打印机侧
无需安装中文字库。调试时可向 `KoiPreviewRenderer.build` 传入
`labelProtocol: KoiCommandProtocol.zpl`。

示例应用在 **设置 → 标签打印机 → 添加打印机** 中提供 203 dpi 的网络 ZPL II 配置。
在设备上设置并校准实际使用的介质模式，将分辨率设为与模板一致。连接后在
**接收打样** 中选择标签打印机和 ZPL。实际出纸、介质定位和扫码结果留待真机验证。
[ZPL 元素能力表](../docs/remediation/0.3.0/CAPABILITIES.md#zpl-ii-物流标签)

## TSPL、CPCL 中文与打样机型

需要使用主机字体时，可在请求中设置 `KoiPrintOptions(rasterizeLabelChinese: true)`。
也可在自定义 `KoiPrinterProfile` 中设置 `rasterizeLabelChinese`。在编辑器的预览机型
菜单里可以选择目标机型并打开同一选项。旧 TSPL 两端对齐模板沿用原有对齐值，打样时
使用内置 Sarasa 字体栅格化。远程接收端核对编辑器选定的机型后再发送作业。

## 预览与提交

编辑器预览和打印队列共用文档预检。小票纸宽依次采用作业覆盖值、模板显式值和机型默认值，
最终宽度不得超过机型有效点宽。预览可保留尚未绑定的占位符，提交时校验整单。
`KoiPrinterService.submit` 以作业显式协议为准，未指定时使用服务默认协议。
机型或自定义渲染器与最终协议冲突时，作业在写入前返回诊断。

## 远程回执与重启查单

原生 SDK 内置 SQLite。示例把回执保存在应用支持目录的
`koi-remote-receipts.sqlite3`。首次启用时创建空库和新的接收端 ID，
不读取或覆盖旧 JSON 测试日志。同一库重开后沿用原接收端 ID。

自建接收端用 `await KoiRemoteFileReceiptStore.open(path)` 打开数据库，
再把实例传给 `KoiRemotePrintController` 的 `receiptStore`。
停止时先执行 `await server.close()`，等接单和回执写入结束后，
由打开方执行 `await store.close()`。若启动失败，也要释放已打开的存储。
默认控制器仍使用内存存储，支持注入自定义实现。Web 端只能发送打样请求。

本机联调时可用 `KoiRemotePrintServer.loopback(controller)`，监听地址为
`127.0.0.1`。默认构造器继续用于局域网接收。

控制器以同一份请求快照计算内容指纹和构造作业，预留成功后才能入队。
在回执保留期内，相同请求 ID、相同内容只查询原作业，改动份数等参数会返回冲突。
远程作业仅使用协议 v2，升级后不再读取或续打旧版作业。终态默认保留 30 天，
可通过 `retention` 调整。未同步的回包再保留 `syncGrace`（默认 7 天）。
查单不会重置期限。原生作业以 `program` 代替 `manifest`，保留独立的程序格式版本。
`sendAndReceive` 与 `queryNative` 返回 `KoiDeviceReply`。业务代码读取 `data`，
遇到空值需检查 `diagnostic`。严格模式拒绝完整性未知的数据，`rawBytes` 仅供诊断。
无法逐条归属时兼容模式保留整批字节，严格模式在发送前拦截。
中断时，作业结果的 `replies` 可包含仅供诊断的部分帧。若 `truncated` 为真，
只能查看异常回包的前 2 MiB。远程 v2 新回包的摘要还关联作业代次与指令顺序。
使用 `koiDecodeReplies` 核验后再展示，旧 v2 回执按原摘要范围校验。
未决作业始终保留以防重放，超过初始期限后不再占用近期 4,096 条未决名额。
关闭编辑器窗口不会取消已发送的作业。结果未知时按原 ID 查单并核对出纸，
系统不会自动补打。

普通 TCP/BLE 完成传输时显示「已发送」。只有原连接会话提供与该请求对应的设备
证据时，才显示「设备已确认」。切换会话后，旧作业的超时和取消不会断开新会话。

| 接收进程中断前的最后一次写入 | 重启后按原 ID 查询 |
| --- | --- |
| 仅预留 | 返回 `unknown`，保留防重记录 |
| 传输进度 | 返回 `unknown`、`mayHavePrinted=true` 和已保存的累计字节数 |
| 已保存最终结果，客户端未收到 | 返回原终态，沿用接收端身份和确认等级 |

查询不到记录时也需要人工核对。传输字节数无法证明实际出纸张数。

## 0.3.0 迁移

参阅工作区 `docs/remediation/0.3.0/MIGRATION.md`。旧调用通过适配入口进入统一队列；新代码使用 `submit(KoiPrintRequest(...))`。

## 0.1.x → 0.3.0 迁移指南

1. 四个包统一升级到 `0.3.0`，并从 Pub Workspace 根目录执行一次 `flutter pub get`。
2. 将 `KoiConnectionConfig` 替换为 `KoiBleConnectionConfig`、
   `KoiClassicBluetoothConnectionConfig` 或 `KoiNetworkConnectionConfig`。
3. `connect` / `connectTicketPrinter` / `connectLabelPrinter` 成功时返回
   `void`；失败抛出包含错误分类的 `KoiConnectionException`。
4. 网络连接把 `host` 与 `port` 分开传入；不要再把 `host:port` 作为主机名。
5. `KoiDeviceInfo` 持久化使用 schema v2，并拒绝未知连接类型，不会默认降级为 BLE。
6. 打印份数由队列统一执行一次；模板只构建业务文档，不要自行按 `copies` 展开。

## 从 xii_bluetooth 迁移

1. **依赖替换**: 在 `pubspec.yaml` 中移除 `xii_bluetooth`，引入 `koi_printer` 及其对应生态包。
2. **初始化方式替换**:
    旧: `XIIPrinterService.init()` (单例)
    新: 实例化 `KoiPrinterStorage` 和 `KoiPrinterManager` 放入生命周期（例如 Riverpod `Provider`）。
3. **设置项升级**:
    旧: `XIIPrintSettings()`
    新: `KoiUserPreferences()` 并在打印时传入 `KoiPrintConfig` (包含全局参数配置)。
4. **小票创建方式颠覆**:
    旧: 拼接使用 `List<int> bytes = []`、`generator.text()`。
    新: 使用声明式对象 `KoiTicketDocument(elements: [KoiTextElement(text: 'ABC')])`。通过 `KoiPreviewRenderer.build()` 可直接上屏看效果。
