# SDK 和编辑器的原生指令序列

[KoiNativeProgram](../../../../koi_printer/lib/koi_native_program.dart)按命令 ID、原始参数和初始会话语法重建序列，适合保存、编辑和离线检查。[编辑器窗口](../../../../koi_printer_editor/lib/widgets/native_command_dialog.dart)的标题栏提供复制与导入。剪贴板内容包含参数原文。只有用户点击导入时才读取，不自动连接设备或发送数据。

通过模板中的普通文字与变量、ZPL 条码高度继承等行为仍受原有模板 API 控制。指令程序采用单独的版本号，不改变历史业务模板的格式。

## 使用示例

将下列内容从剪贴板导入空的目标序列。初始分隔符为逗号，第一条指令将其改为竖线，第二条在序列内沿用这一设置。

```json
{"version":1,"protocol":"zpl","sgd":null,"syntax":[94,126,44,"dots"],"commands":[["^CD",["7c"]],["^FO",["25","40"]]]}
```

复制序列 JSON 保存原始参数，复制指令字节用于检查最终输出。点选一行会回填参数，修改后可追加为新指令。删除上游指令时会重新计算后续语法。遇到无效输入、目标已有内容或不能混排的单独发送命令，会保留原序列。不同指令集不能混在同一份程序内。

```dart
import 'dart:convert';
import 'package:koi_printer/koi_printer.dart';

void main() {
  final program = KoiNativeProgram(
    protocol: KoiCommandProtocol.zpl,
    instructions: [
      ('^CD', ['7c']),
      ('^FO', ['25', '40']),
    ],
  );
  final reopened = KoiNativeProgram.fromJson(jsonDecode(jsonEncode(program)));
  assert(ascii.decode(reopened.bytes) == '^CD|^FO25|40');
}
```

## 验证分层

| 路径 | 实际检查 | 证据 |
| --- | --- | --- |
| SDK 程序 | 重开保留输入值、顺序、起始语法、封装及原生字节。拒绝未知版本或字段、额外语法和单独发送命令混排 | [15 项测试](../../../../koi_printer/test/native_program_test.dart) |
| 编辑器操作 | 复制、重开、导入失败不改状态、参数回填、再添加。覆盖省略尾参、小写计量单位和打包用户变量 | [11 项组件测试](../../../../koi_printer_editor/test/native_program_test.dart) |
| 逐表单工作流 | 将独立正例组成程序，通过模拟剪贴板触发导入、导出及复制，核对原参数、分行字节和批量整帧 | [独立输入与判断](../../../../tool/conformance/second/editor.py)、[Flutter 操作](../../../../koi_printer_editor/tool/verify_native_program_test.dart) |
| 预览 | 字节查看与纸面预览分别检查。编程指令窗口不会执行设备副作用 | [独立像素和模拟值](preview.md) |

程序的步骤保留原始输入。回填使用与编码器共用的参数展开逻辑，避免把省略的 ZPL 字段替换为示例值。SGD 批量与空格封装应读取整份程序的 bytes，各步骤的请求保留逐行封装和各自回执声明。

[编辑器逐项记录](editor-proof.tsv)为每个核心表单检查一个正例，SGD 在两个入口各检查 CR/LF、空格和批量三种封装，按共同起始状态组装，改变状态的指令单独核对。多步状态链另外用手写用例验证。SDK 全表单通道能保留原命令，不足以证明每种能力都已经具有独立结构化元素、模拟状态或高精度纸面显示。未逐个枚举每一个参数的编辑、切换机型和图形布局组合。
