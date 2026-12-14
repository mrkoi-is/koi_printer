# CPCL 多行文本与介质传感器

## 原生多行文本

[Zebra CPCL for Link-OS P1073699-001 Rev A，第 124–126 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=124) 的格式及示例涉及两种换行位置，结束命令可以写为 `ENDML` 或 `ENDMULTILINE`。原生 `ML` 和 `MULTILINE` 对应位图字体、字体组、TrueType、缩放和适配区域五种写法。每个表单追加可选末参。旧调用沿用同一行的文字指令和长结束命令。

| 末参 | 首行 | 末行 |
| --- | --- | --- |
| 省略或 `ENDMULTILINE` | `ML 24 TEXT 7 0 40 20` | `ENDMULTILINE` |
| `ENDML` | 同上 | `ENDML` |
| `NEWLINE + ENDMULTILINE` | `ML 24`，下一行从 `TEXT` 开始 | `ENDMULTILINE` |
| `NEWLINE + ENDML` | 同上 | `ENDML` |

[多行原生回归](../../../koi_printer_command/test/cpcl_multiline_syntax_test.dart) 独立计算各行结束符，覆盖空行、短别名、两种结束命令和不同会话行模式。[编辑器往返](../../../koi_printer_editor/test/protocol_form_roundtrip_test.dart) 直接比较序列生成的原始字节。原生多行会话和结构化段落排版还有差异，不能从这些编码测试推定两者完整等价。

## 结构化标签与兼容

[第 212 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=212) 和 [第 216 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=216) 分别描述反射与透射传感器。旧模板省略 `cpclSensor`，继续使用设备状态。显式指定时在每个标签会话的 `PAGE-WIDTH` 后写入选择命令。设置会影响后续标签，预览在纸面外显示提示。没有自动写入永久配置。

```dart
const setup = KoiLabelSetupElement(
  widthMm: 50,
  heightMm: 25,
  cpclSensor: KoiCpclSensor.bar,
  cpclSensorThreshold: 0,
);
```

- `bar` 生成 `BAR-SENSE`，`gap` 生成 `GAP-SENSE`。阈值范围 0–255，零值显式发出。省略时不补数值。阈值不等同于黑标高度。带自定义间隙的 TSPL 模板切至 CPCL 时，编辑器会提示这些高度由设备传感器配置决定。
- 编辑器切换传感器时清除旧阈值。无传感器的孤立阈值、超范围和跨协议使用均在预检时报错，禁止提交。
- [独立样本](../../../tool/conformance/vectors.py) 枚举标签会话及 `! U1` 工具会话的阈值和邻近越界值。另有 [JSON 与发送前验证](../../../koi_printer_command/test/cpcl_sensor_contract_test.dart)、[直接与远程作业](../../../koi_printer_editor/test/device_free_entry_points_test.dart)、[预览与无副作用](../../../koi_printer/test/device_action_preview_test.dart)。
- [TCP 模拟端](../../../koi_printer_connection/test/protocol_loopback_test.dart) 用日期回执核对重连与迟到数据隔离。实物标记、传感器校准、不同固件的持久化和字体外观尚待真机验证。

## 仍缺的软件证据

会话状态与行模式交叉组合、文件会话长度与校验、复合条码、设备字体和完整查询分帧仍需逐条关联到手册分支、独立样本和上层等价性测试。旧索引第 44 页和第 78 页的 `ENDQR` 分属不同上下文，核对时保留两个定位。
