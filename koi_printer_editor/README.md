# koi_printer_editor

[![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/badge/coverage_gate-90%25-brightgreen.svg)](https://github.com/mrkoi-is/koi_printer)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.1-blue.svg)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.14.0-blue.svg)](https://dart.dev)
[![Version](https://img.shields.io/badge/version-0.3.0-orange.svg)](https://github.com/mrkoi-is/koi_printer)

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
  - 标签模式：支持按打印点坐标拖动与撤销；尺寸吸附和网格辅助线尚未实现；
  - 支持画布缩放（Zoom In / Out）与选中状态高亮。
- **右侧属性检查器（RightInspector）**：
  - 内置 23 种独立的属性检查器，根据选中的元素类型动态呈现专属编辑面板（字号、加粗、下划线、对齐、反显、条码码制、图片阈值与二值化模式等）。

### 2. 数据绑定与动态渲染
- 通过 `DataBindingField` 组件，任何文本或条码内容既可以填写静态内容，也可通过双花括号语法绑定业务字段（如 `{{orderId}}`、`{{totalAmount}}`）；
- 支持列表容器（`KoiTicketForEachElement` / `KoiLabelForEachElement`），可视化设计商品明细行的动态展开。选中标签循环后，新组件会加入循环。可在右侧编辑或删除子项，点击“退出循环，添加顶层组件”恢复普通添加。循环内的绝对坐标不会自动平移。

### 3. 双模式预览系统
- **设计态（Edit Mode）**：显示占位符与布局锚点，方便精确调整对齐与间距；
- **预览态（Preview Mode）**：注入真实或模拟的 Mock JSON 业务数据，通过 `KoiTemplateEngine` 展开完整文档并按纸宽、DPI 预览；打印机原生字体和机械出纸存在模拟差异。

### 4. 命令模式与撤销/重做（Undo / Redo）
- 所有针对画布、元素属性、增删操作均封装为继承自 `EditorCommand` 的命令对象；
- 提供完整的历史记录栈，支持工具栏撤销（Undo）与重做（Redo）。

### 5. 远程打样与原生调试
- 编辑器与接收端须同时升级到 v2。旧版作业不会恢复或自动补打。独立保存的原生程序 JSON 仍使用格式版本 1。
- 在工具栏选择“配置原生指令”，可编辑、导入和复制序列。选择预检机型后可在原生窗口核实固件。发送前会显示预览差异，实际接收端重新检查目标与策略。
- 严格模式允许保存未知指令的 JSON 草稿，导出字节需再次确认。发送限制独立生效。
- 在局域网打样窗口选择“历史与回包”，可离线展开已同步的原始字节。逐条检查是否已传输、未发送或结果未知。整批回包不拆分到单条指令。“仅保留前缀”表示异常回包超过了 2 MiB 的诊断上限。严格拒绝的回包仅供诊断。若空间不足，保留原 ID 查单，恢复后再同步。
- 选择“保留查单，另开作业”可暂存当前记录，随后从历史窗口恢复查单。此操作不会再次发送原来的打印内容。
- 内置 `RemotePrintDialog` 与可注入的 `KoiTemplateRepository`，默认存入本地模板库；
- 通过 WebSocket 连接 SDK 示例的“接收打样”页面。点击发送时固定模板、数据、协议、机型和中文栅格化设置。
- 请求发送前关窗会停止提交。请求发送后关窗只停止等待，已发送的作业继续执行。重开窗口后按原请求 ID 查单。“停止查单”保留原作业，“取消作业”才会请求接收端取消打印。
- 首次回执丢失时，请用原主机地址查询，可以更新端口。已记录接收端身份后，查单结果必须来自同一接收端。信息不完整的成功回执不会清除待查记录。
- 多个浏览器标签页共享同一来源下的待查作业。在支持 Web Locks 的环境中，保存、绑定接收端和清除记录均按顺序执行。复跑方法见[浏览器回归](../tool/web_stability/README.md)。
- 结果未知、接收端身份变化或可能部分出纸时，先查单并核对打印结果。核对后可选择“已核对出纸，解除限制”。解除限制不会自动补打。
- 打开内置物流模板，在工具栏选择 **ZPL** 后查看中文和条码预览。远程打样沿用该协议。接收端先绑定明确支持 ZPL 的标签打印机，并以 ZPL 模式启动接收。 [SDK 设备设置](../koi_printer/README.md#zpl-物流标签)

---

## 从源码首次运行（无需打印机）

0.3.0 当前为本地工作版本，尚无可直接安装的 hosted 版本。在仓库根目录执行 `flutter pub get --enforce-lockfile` 后：

```bash
cd koi_printer_editor
flutter build web --no-pub --target example/lib/main.dart
python3 -m http.server 8080 --bind 127.0.0.1 --directory build/web
```

打开 `http://127.0.0.1:8080`，加载内置模板并配置 Mock Data，即可切换预览。首次验证不必连接打印机或发送打样。工作台采用桌面三栏布局；本轮浏览器检查使用 1440×1000，窄窗口适配尚未验收。

## 快速集成

宿主应用需在自己的 `pubspec.yaml` 设置 `flutter.uses-material-design: true`，并声明示例直接导入的 `provider` 和 `material_ui: ^1.11.1` 依赖。

在 Flutter 项目中将编辑器作为 Widget 嵌入页面：

```dart
import 'package:material_ui/material_ui.dart';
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

## 0.1.x → 0.3.0 升级指南

- 本包已升级并适配 Pub Workspace 单一工作区与 Flutter 3.50.1 / Dart 3.14.0；
- 依赖的底层指令模型和连接层已更新至 0.3.0；
- 历史模板按旧格式规则读取，保存时写入 Manifest v2；历史未保存的字段无法恢复时会显示迁移诊断。
- 公开 API 和局域网打样协议已有破坏性调整，客户端与接收端需同步使用 0.3.0，不能将“旧模板可读”理解为旧协议完全兼容。

## 0.3.0 升级

Manifest v2 保留稳定元素 ID、物理纸张、分组和示例数据，继续读取旧模板。本地存储不提供跨设备云同步。详见工作区 `docs/remediation/0.3.0/MIGRATION.md`。

## Bundled font and application notices

The editor and SDK use the same unmodified Sarasa Mono SC Regular 1.0.37 from the SDK's shared assets. See the [font provenance and attribution](../koi_printer/assets/fonts/README.md), [license](../koi_printer/assets/fonts/OFL.txt), and [verified upstream hashes](../koi_printer/assets/fonts/PROVENANCE.json).
