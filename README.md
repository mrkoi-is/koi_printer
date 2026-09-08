# Koi Printer 打印机生态系统

[![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/badge/coverage->90%25-brightgreen.svg)](https://github.com/mrkoi-is/koi_printer)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.2-blue.svg)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13.2-blue.svg)](https://dart.dev)
[![Version](https://img.shields.io/badge/version-0.2.0-orange.svg)](https://github.com/mrkoi-is/koi_printer)

Koi Printer 是专为 Flutter / Dart 生态打造的现代化、工业级打印解决方案。致力于解决多协议兼容繁琐、连接碎片化、打印阻塞与数据撕裂、排版模板无法在线更新等行业痛点。

---

## 核心特性

- **模板与指令完全解耦**：采用声明式设计，业务层只需维护打印数据模型，渲染器负责转换为目标指令字节流。
- **多协议全覆盖**：原生支持热敏小票协议 **ESC/POS**、标签面单协议 **TSPL** 以及便携式移动面单协议 **CPCL**。
- **工业级传输适配**：支持低功耗蓝牙（**BLE**）、经典蓝牙（**Classic Bluetooth SPP / iOS MFi**）与局域网网络打印（**TCP/IP RAW**）。
- **双通道独立调度**：小票机（Ticket）与标签机（Label）独立并发队列控制，互不影响；内置 `waitUntilIdle` 屏障与任务取消机制。
- **所见即所得零代码编辑器**：提供面向运营与业务人员的可视化模板设计器，支持拖拽排版、数据字段动态绑定、双模式预览与真机打样。
- **极高稳定性保障**：核心单测覆盖率 >90%，严格防御并发竞争、重连交错与打印份数重复计算等边缘场景。

---

## 架构组成

Koi Printer 采用分层与模块化的 **Pub Workspace** 架构，包含四个核心子包：

```mermaid
graph TD
    UI[业务应用 / 客户端] --> EDITOR[koi_printer_editor<br/>可视化模板编辑器]
    UI --> FACADE[koi_printer<br/>打印管理门面 & 模板引擎]
    EDITOR --> FACADE
    EDITOR --> CMD[koi_printer_command<br/>指令集模型与渲染器]
    FACADE --> CMD
    FACADE --> CONN[koi_printer_connection<br/>硬件传输聚合与扫描]

    style FACADE fill:#45b7d1,stroke:#333,stroke-width:1px
    style CMD fill:#4ecdc4,stroke:#333,stroke-width:1px
    style CONN fill:#ff9f43,stroke:#333,stroke-width:1px
    style EDITOR fill:#a29bfe,stroke:#333,stroke-width:1px
```

| 子包 | 类型 | 说明 |
| :--- | :--- | :--- |
| [`koi_printer_command`](./koi_printer_command) | 纯 Dart 包 | 打印抽象元素、文档模型、JSON 序列化以及各协议（ESC/POS、TSPL、CPCL）指令渲染器。 |
| [`koi_printer_connection`](./koi_printer_connection) | Flutter 插件 | 硬件连接适配器层（BLE、经典蓝牙、TCP 网络），内置扫描器、全局扫码枪键盘劫持与统一异常体系。 |
| [`koi_printer`](./koi_printer) | Flutter 包 | 面向业务的上层管理门面：双机独立管理、打印任务队列调度、模板编译引擎、设备能力库与持久化存储。 |
| [`koi_printer_editor`](./koi_printer_editor) | Flutter 包 | 所见即所得的可视化模板设计器组件，支持画布拖拽、属性检查器、数据绑定与真机打样。 |

---

## 开发与快速开始

本项目依赖已锚定至 **Flutter 3.47.2 / Dart 3.13.2**，全仓库共享根目录单一 `pubspec.lock`。

### 1. 环境准备与依赖安装

在仓库根目录下执行依赖解析：

```bash
# 若使用 FVM (推荐)
fvm use 3.47.2
fvm flutter pub get

# 或使用全局 Flutter SDK
flutter pub get
```

### 2. 配置本地 Git Hooks

为确保代码规范及 CI 顺利通过，请在克隆项目后配置 Git 预提交钩子（自动执行 `dart format` 与 `flutter analyze`）：

```bash
git config core.hooksPath .githooks
```

### 3. 运行完整测试套件

```bash
# 验证代码格式与静态分析
flutter analyze --no-fatal-infos

# 运行各包单元测试
flutter test --concurrency=1
```

---

## 快速使用示例

### 1. 业务端快速打印小票

```dart
import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 1. 初始化持久化存储并创建管理器
final prefs = await SharedPreferences.getInstance();
final manager = KoiPrinterManager(
  storage: KoiPrinterStorage(prefs),
  ticketAdapter: KoiBleAdapter(),
  labelAdapter: KoiNetworkAdapter(),
);

// 2. 连接小票打印机 (以 BLE 为例)
await manager.connectTicketPrinter(
  const KoiBleConnectionConfig(
    deviceName: '前台热敏小票机',
    deviceId: '00:11:22:33:AA:BB',
  ),
);

// 3. 构建声明式小票文档并发送打印
final ticketDoc = KoiTicketDocument(
  name: '结账单',
  paperSize: KoiPaperSize.mm80,
  elements: const [
    KoiTextElement(
      text: '欢迎光临 Koi 体验店',
      size: KoiTextSize.size2,
      bold: true,
      align: KoiTextAlign.center,
    ),
    KoiDividerElement(),
    KoiTextRowElement(
      columns: [
        KoiTextColumn(text: '商品名称', ratio: 2),
        KoiTextColumn(text: '数量', ratio: 1, align: KoiTextAlign.center),
        KoiTextColumn(text: '金额', ratio: 1, align: KoiTextAlign.right),
      ],
    ),
    KoiDividerElement(),
    KoiCutElement(),
  ],
);

// 任务自动加入队列，安全并发执行
final result = await manager.printTicketDocument(
  ticketDoc,
  config: const KoiPrintConfig(copies: 1),
);

if (result is KoiPrintSuccess) {
  print('打印成功，共发送 ${result.bytesWritten} 字节');
}
```

---

## 路线图与版本规划

关于当前项目各阶段完成度、能力差距分析及后续规划，请参阅 [ROADMAP.md](./ROADMAP.md)。

## 开源协议

本项目采用 [MIT License](./LICENSE) 授权许可。
