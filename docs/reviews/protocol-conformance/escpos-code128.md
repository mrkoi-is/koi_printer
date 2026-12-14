# ESC/POS Code 128 软件验证与迁移说明

本项核对 [Epson GS k 参考文档](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) 中 Function B、`m=73` 的起始码、字符集、控制序列、可读文字及校验规则。2026-12-13 仅做软件验证。GS1-128、自动选集 `m=79`、机型差异及其他一维码另行核对。

## 兼容行为

- 旧模板的无前缀普通数据沿用 Code B。原生 `GS k <m=73>` 仍需要显式起始选择器。结构化 `KoiBarcodeElement.data` 和编辑器可保留 `{A`、`{B`、`{C` 及后续切换，前导零不丢失。编辑器把首个选择器独立显示，正文可继续输入混合序列。
- `{B}` 的右花括号是数据，`{B{{` 表示单个左花括号。旧测试把后者判为错误，迁移后以 `{B{` 验证截断转义。`{C12{Babc` 是合法切换，负例改为 `{C1{Babc`，用未配对的数字验证切换失败。
- 同一字符集的重复选择器（例如 `{B{Babc`）遵循既有原生调用约定，传输时保留原始字节。预览假定重复选择器不产生额外码字。Epson 表格未给出独立的同集切换码字，固件如何处理仍需真机确认。
- Code A 支持 ASCII 0–95，Code B 支持 32–127，Code C 以两个十进制数字编码一个码字。`{S` 临时切换 A/B 一个字符。`{1` 可用于三种字符集，`{2`、`{3`、`{4` 用于 A/B。功能字符、DEL 与其他 ASCII 控制字符在可读文字中各占一个空格，保留两端空格。选择器和 SHIFT 不显示。
- 原生和结构化路径共用 `KoiEscPosCode128.tryParse`。传输长度包含选择器和转义字节，最多 255 字节。主机不会向 `GS k` 追加校验码。预览按实际码字计算模 103 校验和，计入起始码、校验码和 13 模块停止图形，左右静区单独校验。

## 验证证据

- [原生及结构化字节、模块数、长度与非法输入](../../../koi_printer_command/test/escpos_code128_sets_test.dart) 独立断言混合集、重复选择器、SHIFT、FNC1–4、字面花括号、控制字符与校验码。另以 [历史负例](../../../koi_printer_command/test/device_free_wire_contract_test.dart) 检查非法输入零输出。
- [预览组件](../../../koi_printer/test/code128_preview_test.dart) 检查隐藏、上方、下方、上下双排四种文字位置、控制字符空格和条高。[预览像素解码](../../../koi_printer/test/preview_decode_contract_test.dart) 从实际纸面图形读取码字和校验值。
- [编辑器往返](../../../koi_printer_editor/test/protocol_form_roundtrip_test.dart) 检查首个 C 选择器、前导零、修改正文后混合切换和保存重开。

回归命令在仓库根目录使用 Bash 执行。

```bash
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
(cd koi_printer_command && dart test test/{device_free_wire_contract,escpos_code128_sets,epson_native_user_contract,escpos_vendor_regression,capability_contract,native_form_boundaries}_test.dart)
(cd koi_printer && flutter test --no-pub test/{code128_preview,preview_decode_contract,koi_preview,preview_parameters_contract}_test.dart)
(cd koi_printer_editor && flutter test --no-pub test/{protocol_form_roundtrip,inspector_roundtrip}_test.dart)
```
