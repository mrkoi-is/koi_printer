# ESC/POS 第二批逐指令复核

按 [Epson TM 命令索引](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/commands.html)和[首轮固定的 252 个行号](../manuals.json)定位。行号是命令表中的顺序，部分功能共用一个选择指令。295 个 SDK 表单全部有独立输出期望，238 个带参表单均有预期拒绝的输入。57 个无参表单以字节核对为主。这里的计数不代表某一台打印机包含所有功能。

| 检查 | 结果 |
| --- | ---: |
| [基础集合](../../../../tool/conformance/second/escpos.py) | 8,721 |
| [补充集合](../../../../tool/conformance/second/escpos_negative.py) | 146 个拒绝和 29 个成功输入 |
| 两组合并去重 | 8,896 |
| 成功字节 | 5,912 |
| 参数拒绝 | 2,984 |
| 其中另有回执声明断言 | 96（含 62 条[补查](reply.md)） |

## 本轮修复

[后续补查](escpos-more.md)又加入 215 个成功输入。统一检查共 9,111 条，其中 6,127 个成功，2,984 个拒绝，311 条含回执断言。已修正 FS ( E 功能 64 的开关范围。

第 115 行 [GS ( E 功能 7 英文版](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn07.html)及[日文版](https://download4.epson.biz/sec_pubs/pos/reference_ja/escpos/gs_lparen_ce_fn07.html)的源区和目标区取十进制 30、31，字节是 1E、1F。旧表单只接受 48、49，四个字体双向复制共 8 个正例均被拒。现在两种编号分别接受，拒绝相同区和混合编号。旧模板原参数仍发原字节。例如输入 12、30、31 发送 `1D 28 45 04 00 07 0C 1E 1F`，输入 12、48、49 则仍发送 `1D 28 45 04 00 07 0C 30 31`。见[实现](../../../../koi_printer_command/lib/src/native/koi_esc_pos_user_commands.dart)和[回归](../../../../koi_printer_command/test/epson_native_user_contract_test.dart)。

## 补证与校正

第一组独立脚本有 176 个表单缺少拒绝输入。逐项复核后 30 个没有参数，146 个加入范围、记录长度、字形、图形列宽、缺失载荷、终止符或选择器检查。首轮补证中有 21 个拒绝假设不能成立，复查见下。保留合法或未限定的取值，不用单一机型的表格缩小公用入口。

- [GS ( K 功能 50](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ck_fn50.html) 描述表列到 17 档，[功能 97](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ck_fn97.html) 描述表含 3、51。按不同机型取值的并集检查编码，另验 18 和 5 被拒绝。[功能 48](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ck_fn48.html) 也有多个控制模式。
- [GS ( N 字符颜色](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cn_fn48.html)和[背景颜色](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cn_fn49.html)包含 50、51。另核对阴影开关和颜色的组合。
- 第 10、22、112、114、129、161–163、252 行有机型相关参数，此处仅以单字节不可表示 256 检查越界。第 198、203 行按双字节宽度检查 65,536。第 45 行旋转值 2 与第 239 行重复数 255 不能用作拒绝依据。
- 第 137 行 GS ( K 功能 49 的十进制前缀与 ASCII、十六进制前缀不一致，按后两者采用 1D 28 4B。第 83 行 FS ( L 功能 80 采用标题及十进制表一致的功能号 80，保留十六进制列的冲突。均不能从统一编码推出具体机型的解释。

[补证明细](escpos-negative.tsv)列出每个表单的理由及稳定用例 ID。独立运行 `python3 -B docs/reviews/protocol-conformance/second/escpos_negative.py`，统一门禁的 `all` 已合并两组。仍需逐机型复核取值表、实时和自动回包交错、字库与页面模式、计量单位、非易失存储状态及预览中的设备差异。
