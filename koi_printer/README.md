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
连接支持 ZPL 的设备后，可在 **接收打样** 中选择标签打印机和 ZPL。设备分辨率应与
模板一致。实际出纸、介质定位和扫码结果留待真机验证。 [ZPL 元素能力表](../docs/remediation/0.3.0/CAPABILITIES.md#zpl-ii-物流标签)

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
