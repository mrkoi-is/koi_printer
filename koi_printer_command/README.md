# koi_printer_command

[![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/badge/coverage_gate-90%25-brightgreen.svg)](https://github.com/mrkoi-is/koi_printer)
[![Dart](https://img.shields.io/badge/Dart-3.14.0-blue.svg)](https://dart.dev)
[![Version](https://img.shields.io/badge/version-0.3.0-orange.svg)](https://github.com/mrkoi-is/koi_printer)

`koi_printer_command` 是 Koi Printer 生态系统的核心指令模型与渲染引擎包。纯 Dart 实现，无任何 Flutter UI 或平台硬件依赖，可跨平台运行于 Flutter 应用、服务端 Dart 后端或 CLI 命令行工具中。

---

## 核心特性

- **纯 Dart 零平台依赖**：完全解耦物理连接和平台通道，可独立进行单测或在服务器端完成排版渲染。
- **协议编码支持**：
  - **ESC/POS**：热敏小票机通用协议（支持主流爱普生、芯烨、佳博、商米等设备），涵盖切刀、蜂鸣、钱箱、二维码多策略等指令。
  - **TSPL**：工业级标签打印机协议（如 TSC、芯烨标签机等），支持点阵定位、矩形框、反显、条形码、二维码与多级位图二值化。
  - **CPCL**：移动便携面单协议（如 Zebra 斑马、汉印等），支持动态换行、多字体缩放及移动单据排版。
  - **ZPL II** 支持物流标签分页、条码、二维码、PDF417、图形及单色位图。Flutter SDK 可将中文转成位图后交给纯 Dart 渲染器。
- **高级图像二值化**：支持普通灰度阈值二值化（Threshold Dither）与 Floyd-Steinberg 误差扩散抖动算法（Floyd-Steinberg Dither），显著提升热敏照片与图像打印质感。
- **声明式文档模型**：统一的 `KoiTicketDocument`（小票流式布局）与 `KoiLabelDocument`（标签绝对坐标布局）。
- **双向 JSON 序列化**：全套元素支持与 JSON 互相转换，方便从云端直接下发模板格式，支持动态 OTA 排版。

---

## 模块架构

```text
koi_printer_command/
├── lib/
│   ├── koi_printer_command.dart       # 统一导出
│   └── src/
│       ├── model/                     # 核心文档与元素数据模型
│       │   ├── koi_elements.dart      # 小票与标签元素 (Text, Barcode, QrCode, Image 等)
│       │   ├── koi_document.dart      # 文档顶层定义 (KoiTicketDocument, KoiLabelDocument)
│       │   └── koi_types.dart         # 枚举与类型定义 (对齐方式, 字体大小, 纸张宽度等)
│       ├── renderer/                  # 协议字节流渲染器
│       │   ├── koi_command_renderer.dart  # 渲染器抽象接口
│       │   ├── koi_esc_pos_renderer.dart  # ESC/POS 协议实现
│       │   ├── koi_tspl_renderer.dart     # TSPL 标签协议实现
│       │   └── koi_cpcl_renderer.dart     # CPCL 移动协议实现
│       └── serialization/             # JSON 双向序列化
│           └── koi_json_serialization.dart
```

---

## 快速使用

ZPL 标签使用 `KoiZplRenderer().render(labelDoc)`。提供一个首部标签设置，按目标
打印头分辨率配置 203 或 300 dpi。对 Unicode 或加粗文本，先使用 Flutter SDK
的 `koiPrepareZplLabel` 处理已展开标签，或提供预先渲染的单色图片。
[ZPL 元素能力表](../docs/remediation/0.3.0/CAPABILITIES.md#zpl-ii-物流标签)

### 1. 渲染 ESC/POS 小票

```dart
import 'package:koi_printer_command/koi_printer_command.dart';

// 1. 构建小票文档
final doc = KoiTicketDocument(
  paperSize: KoiPaperSize.mm80,
  name: '消费小票',
  elements: const [
    KoiTextElement(
      text: 'Koi Coffee & Tea',
      size: KoiTextSize.size2,
      bold: true,
      align: KoiTextAlign.center,
    ),
    KoiSpacerElement(lines: 1),
    KoiTextRowElement(
      columns: [
        KoiTextColumn(text: '生椰拿铁', ratio: 3),
        KoiTextColumn(text: 'x 1', ratio: 1, align: KoiTextAlign.center),
        KoiTextColumn(text: '¥28.00', ratio: 2, align: KoiTextAlign.right),
      ],
    ),
    KoiDividerElement(),
    KoiQrCodeElement(
      data: 'https://mrkoi.is/pay/123456',
      size: KoiQrSize.size6,
      align: KoiTextAlign.center,
    ),
    KoiCutElement(),
  ],
);

// 2. 使用 ESC/POS 渲染器生成字节流
final renderer = KoiEscPosRenderer();
final result = renderer.render(doc);
result.throwIfInvalid();
final chunks = result.chunks;

// 将 chunks 直接送入连接适配器即可打印
```

### 2. 渲染 TSPL 标签面单

```dart
import 'package:koi_printer_command/koi_printer_command.dart';

// 1. 构建 40mm x 30mm 标签面单
final labelDoc = KoiLabelDocument(
  name: '商品价签',
  elements: const [
    KoiLabelSetupElement(widthMm: 40, heightMm: 30),
    KoiPositionedTextElement(
      text: '优质有机苹果',
      x: 10,
      y: 10,
      font: 'TSS24.BF2',
    ),
    KoiPositionedBarcodeElement(
      data: '6901234567890',
      x: 10,
      y: 50,
      type: '128',
      height: 40,
    ),
    KoiLabelPrintElement(copies: 1),
  ],
);

// 2. 使用 TSPL 渲染器生成字节流
final renderer = KoiTsplRenderer();
final result = renderer.render(labelDoc);
result.throwIfInvalid();
final chunks = result.chunks;
```

### 3. 文档 JSON 序列化与反序列化

```dart
import 'package:koi_printer_command/koi_printer_command.dart';

const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'JSON')]);

// 将文档导出为 JSON 字符串
final Map<String, dynamic> jsonMap = doc.toJson();

// 从服务端接收到的 JSON 反序列化出文档
final KoiPrintDocument restoredDoc = koiPrintDocumentFromJson(jsonMap);
```

---

## 0.1.x → 0.3.0 升级指南

在 0.3.0 版本中：
- 渲染器返回带诊断的 KoiRenderResult；文档读取兼容旧 JSON、保存为 v2，API 变更见迁移说明；
- 项目适配了 Pub Workspace 依赖管理与 Dart 3.14.0 特性；
- 若您使用 `koi_printer` 门面包，标签元素中的 `KoiLabelPrintElement` 拷贝数将由队列统一收敛管理，底层指令渲染保持独立可用。
