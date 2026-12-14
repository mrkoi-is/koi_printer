# TSPL / TSPL2 设备变量、对齐与预览专项记录

2026-12-13 的软件验证覆盖本页列明的分支。TSPL 目录现有 430 个原生命令表单，表单数和手册索引条目数都无法证明全语法符合性。仍需补齐其他适用分支的独立证据。真机另行验收。

## 基准与复现

使用 [TSC TSPL/TSPL2 Programming Manual 3.0](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf)，修订记录截至 2026-04-30。PDF 哈希见 [manuals.json](manuals.json)。以下页码使用手册页脚，PDF 页序号另加 18。

在基线 `c694dd5` 复现了 [PRINT 示例第 31 页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=49) 的差异。输入坐标 10、10，字体 3，旋转 0，倍率 1、1，内容 `@1`。原生 `TEXT`、`TEXT <bytes>` 输入 `4031` 和结构化定位文字均发送 `TEXT 10,10,"3",0,1,1,"@1"`，设备收到字面量。要读取计数器，最后的 `@1` 必须省略双引号。旧表单继续保留文字语义。

新增原生 `TEXT <expression>`，输入列表 `['10', '10', '3', '0', '1', '1', '', '@1']`。可选的第七项是对齐方式。结构化路径使用 `KoiPositionedTextElement(x: 10, y: 10, font: '3', text: '@1', tsplDeviceExpression: true)`。两条路径现在都发送 `TEXT 10,10,"3",0,1,1,@1` 并以 CR LF 结尾。旧 JSON 省略新字段时，输出和再次序列化保持原义。

## 证据与边界

| 手册页 | 已核对的行为 | 自动化证据 |
| --- | --- | --- |
| 31、41、269–270 | `@0` 至 `@60` 各自读取、赋值、步长正负边界和零、101 字节 ASCII 初值边界。支持 `+`、带引号的文字、重复引用及嵌入引号转义。拒绝越界、残缺引号、控制字符和额外语句。 | [命令与结构化渲染](../../../koi_printer_command/test/tspl_counter_contract_test.dart) |
| 334–335、349–358 | `@LABEL`、7 个 TSPL2 时钟字段和 `_MODEL$`、`_SERIAL$`、`_VERSION$`。时钟逐字段核对上下限和位数，`@DAY` 为 1 至 7，周日为 1。 | 同一命令测试另设时钟、打印计数和设备信息用例 |
| 114–119 | `tsplAlignment` 省略、0 和 1 左对齐、2 居中、3 右对齐。字面量及变量覆盖四个旋转角度、JSON 往返、平移、显式清除和越界。主机中文位图随旋转调整锚点。1–8 号字体使用 TSPL2 标称点阵，修正 6、7 号字体的主机段落行高为 19 和 27 点。 | [点阵、位图与锚点](../../../koi_printer/test/tspl_resource_preview_test.dart) |
| 92–95 | 单条 `PUTBMP`、`PUTPCX`、`PUTPNG` 可按精确文件名提供可解码的本地替代图。字体可映射为已注册的 Flutter 字体。缺少文件、替代字体和未执行的原始指令在纸张外提示。 | 同一资源测试对照未提供、已提供、移除映射三次预览 |
| 跨层 | 编辑器切换表达式、预览、清空、重载、跨协议与对齐。直接队列、远端重放和冲突、后续文档无效时整批零发送、混合主机文字。 | [编辑器](../../../koi_printer_editor/test/tspl_counter_workflow_test.dart) 与 [模拟适配器](../../../koi_printer/test/tspl_counter_preflight_test.dart) |

`KoiPreviewRenderer.build` 的 `tsplPreviewValues` 可传入 `{'@1': '0007'}`。模拟值不会参与模板绑定、序列化、主机光栅化、远端请求或实际命令。缺少任意引用值时，预览保留未知提示。编辑器模拟值只随当前视图保存，载入模板时清空。`tsplResources` 的字体与图片只用于构造显示组件。预览不会访问打印机、读取磁盘资源路径或设置设备变量。

## 复验

在仓库根目录以 Bash 执行，使用项目锁定的 Flutter 和 Dart 工具链。断言使用手册给出的字段与预期字节，测试不会连接打印机。

```bash
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
(cd koi_printer_command && dart test test/{tspl_counter_contract,tspl_basic_contract,tspl_native_peripheral_contract,koi_json_serialization,element_transform_contract,tspl_native_label_contract,tspl_spec,native_wire_structure,native_form_boundaries}_test.dart)
(cd koi_printer && flutter test --no-pub test/{tspl_counter_preflight,tspl_resource_preview,preview_parameters_contract,label_host_text,koi_preview}_test.dart)
(cd koi_printer_editor && flutter test --no-pub test/{tspl_counter_workflow,inspector_roundtrip,editor_workflow,device_free_entry_points}_test.dart)
```

以上回归集分别通过 139、68、74 个测试，包括原有和跨协议回归。专项涉及的 18 个 Dart 文件通过 `dart analyze --fatal-infos`。本地临时日志在 `build/quality/conformance/tspl/`。

## 待补证据

- `TEXT <expression>` 目前接受上述设备变量与 ASCII 文字组合。BASIC 用户变量、函数嵌套和任意程序执行尚未纳入这条结构化表达式路径。结构化 TEXT 的倍率仍为整数，原生 TrueType 小数磅值尚未实现上层等价。
- 模拟值是当前快照。多份打印时计数器递增、跨重启保留、日历联动及走时尚未模拟。`@51` 至 `@55` 依赖 V6.37 EZ，`@56` 至 `@60` 依赖 V6.74 EZ。设备能力、实时时钟及出厂序列号需按机型核实。
- 预览按 TSPL2 标称字格估算单字节可打印 ASCII。TSPL 旧机型字距、设备真实字形、非 ASCII 字宽、位深和灰阶仍有差异。本地图形是 SDK 提供的替代数据，编辑器尚无资源导入面板。多语句脚本、下载和删除等设备操作只提示，预览不会执行。
- 其余命令语法、机型差异、独立负例和跨层效果仍需按分支登记与验证。此次结果不足以给出全量通过结论。
