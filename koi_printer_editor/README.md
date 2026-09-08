# koi_printer_editor

[![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/badge/coverage-90.27%25-brightgreen.svg)](https://github.com/mrkoi-is/koi_printer)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.2-blue.svg)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13.2-blue.svg)](https://dart.dev)
[![Version](https://img.shields.io/badge/version-0.2.0-orange.svg)](https://github.com/mrkoi-is/koi_printer)

`koi_printer_editor` 是 Koi Printer 生态系统的所见即所得（WYSIWYG）零代码可视化模板设计器组件。提供面向业务和运营人员的完整设计工作台，支持小票流式排版与标签绝对坐标排版，并具备数据字段绑定、撤销/重做、双模式实时预览及远程真机打样能力。

---

## 核心功能

### 1. 三栏工作台布局
- **左侧面板（LeftPalette）**：
  - **组件库**：涵盖文本、多列文本行、分割线、一维条码、二维码、间距块、切刀、矩形框、直线、反显块、图片等全套打印元素；支持小票与标签模式防呆拦截。
  - **图层树**：实时展示当前画布中的元素树结构，支持点击选中、快速定位与拖拽重排。
  - **数据源面板**：定义当前模板依赖的业务字段（`KoiTemplateField`，如订单号、金额、商品列表），供排版组件直接绑定。
- **中央画布（CenterCanvas）**：
  - 小票模式：流式垂直布局，与热敏打印纸宽度（58mm / 80mm）严格等比映射；
  - 标签模式：支持自由绝对坐标拖拽、尺寸吸附与网格辅助线；
  - 支持画布缩放（Zoom In / Out）与选中状态高亮。
- **右侧属性检查器（RightInspector）**：
  - 内置 23 种独立的属性检查器，根据选中的元素类型动态呈现专属编辑面板（字号、加粗、下划线、对齐、反显、条码码制、图片阈值与二值化模式等）。

### 2. 数据绑定与动态渲染
- 通过 `DataBindingField` 组件，任何文本或条码内容既可以填写静态内容，也可通过双花括号语法绑定业务字段（如 `{{orderId}}`、`{{totalAmount}}`）；
- 支持列表容器（`KoiTicketForEachElement` / `KoiLabelForEachElement`），可视化设计商品明细行的动态展开。

### 3. 双模式预览系统
- **设计态（Edit Mode）**：显示占位符与布局锚点，方便精确调整对齐与间距；
- **预览态（Preview Mode）**：注入真实或模拟的 Mock JSON 业务数据，通过 `KoiTemplateEngine` 实时编译并在屏幕上 1:1 显示热敏出纸效果。

### 4. 命令模式与撤销/重做（Undo / Redo）
- 所有针对画布、元素属性、增删操作均封装为继承自 `EditorCommand` 的命令对象；
- 提供完整的历史记录栈，支持快捷键及工具栏随时撤销（Undo）与重做（Redo）。

### 5. 远程真机即时打样
- 内置 `RemotePrintDialog` 与 `CloudSyncService`；
- 通过 WebSocket 直连移动端真机或后厨打印机，在桌面端编辑排版时，可一键发送至物理设备打样验证。

---

## 快速集成

在 Flutter 项目中将编辑器作为 Widget 嵌入页面：

```dart
import 'package:flutter/material.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:provider/provider.dart';

class MyTemplateEditorPage extends StatelessWidget {
  const MyTemplateEditorPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => EditorState(),
      child: Scaffold(
        body: Column(
          children: [
            // 顶部工具栏 (含保存、导入、导出、撤销、重做、模式切换)
            const TopToolbar(),
            // 主编辑区 (左组件面板 + 中间画布 + 右属性检查器)
            Expanded(
              child: Row(
                children: const [
                  SizedBox(width: 280, child: LeftPalette()),
                  VerticalDivider(width: 1),
                  Expanded(child: CenterCanvas()),
                  VerticalDivider(width: 1),
                  SizedBox(width: 320, child: RightInspector()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

---

## 0.1.x → 0.2.0 升级指南

- 本包已升级并适配 Pub Workspace 单一工作区与 Flutter 3.47.2 / Dart 3.13.2；
- 依赖的底层指令模型和连接层已更新至 0.2.0；
- 模板数据结构、JSON 序列化契约与远程打样协议与 0.1.x 保持完全兼容，无需修改历史模板文件。
