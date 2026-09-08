# koi_printer 生态系统 (Ecosystem)

![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)
![Coverage](https://img.shields.io/badge/coverage-92.97%25-brightgreen.svg)
全新架构的 V4 打印机聚合防腐层门面包。彻底替代旧版 `xii_bluetooth`。

当前版本为 0.2.0，基于 Flutter 3.47.2 / Dart 3.13.2。连接层使用
`universal_ble` 2.3.0、`flutter_classic_bluetooth` 1.2.0 和结构化 TCP
`host + port` 配置；USB 仍未实现。

## 架构组成

- **`koi_printer_command`** (纯 Dart): 打印指令集、数据模型 (`KoiPrintElement` / `KoiPrintDocument`)、以及各协议渲染器 (`ESC/POS`, `TSPL`, `CPCL`) 和 JSON 序列化功能。
- **`koi_printer_connection`** (Plugin): 硬件通信聚合层，支持 BLE (`KoiBleAdapter`)、Classic Bluetooth (`KoiClassicBtAdapter`)、局域网 (`KoiNetworkAdapter`) 以及全局扫码枪键盘监听 (`KoiKeyboardScanner`)，自带 MTU 分片、单输入流响应协调和可取消重连。
- **`koi_printer`** (当前包): 面向业务开发的终极门面。

## 核心能力 (Phase 1-6)

- [x] **双机独立管理**: 无论您连接多少台设备，体系内支持 `ticket` (小票) 与 `label` (面单) 两个通道独立执行与管理。
- [x] **模板驱动 (`KoiPrintTemplate`)**: 支持直接构建复杂的响应式联单(如客户联/存根联)和 1D/2D 面单，全部采用 `sealed class` 隔离。
- [x] **设备能力库 `PrinterProfile`**: 内置市面主流设备 (芯烨/芝科/佳博/通用等) 能力模型，自动适配最佳打印指令和速率 `DelayProfile` 曲线。
- [x] **所见即所得的预览 `KoiPreviewRenderer`**: 流式结构 (`ESC`) 和绝对坐标空间结构 (`TSPL/CPCL`) 可以在屏幕上以 Flutter Widget 1:1 展示。
- [x] **~97% 测试覆盖**: 全生态 4 包逾 445 项核心边缘覆盖单元组件与逻辑测试 (全部高于 90%)，保障金融与仓储等级稳定性。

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
// 1. 获取服务器下发的 JSON 模板 (可以实现在线 OTA 更新排版)
final String jsonStr = await fetchTemplateFromJson('SENDER_TICKET');
final KoiTicketDocument templateDoc = koiPrintDocumentFromJsonString(jsonStr) as KoiTicketDocument;

// 2. 将真实业务数据喂给模板引擎，替换 ForEach 内的 {{name}} 等占位符
const engine = KoiTemplateEngine();
final KoiTicketDocument finalDoc = engine.expandTicket(templateDoc, {
  'items': [
    {'name': '商品A', 'count': '2'},
  ],
});

// 3. 安全打印并进队列
await manager.printTicketDocument(
  finalDoc,
  config: const KoiPrintConfig(),
);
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

开发和调试时，可以直接把文档渲染到屏幕上：

```dart
// 在 Widget 的 build 方法中直接预览
@override
Widget build(BuildContext context) {
  return KoiPreviewRenderer.build(
    document: finalDoc,
    paperWidthPx: 380,
  );
}
```

## 0.1.x → 0.2.0 迁移指南

1. 四个包统一升级到 `0.2.0`，并从 Pub Workspace 根目录执行一次 `flutter pub get`。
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
