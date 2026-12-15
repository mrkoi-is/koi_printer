# 四协议与 Zebra SGD 软件符合性复核

当前进度见[第十三批设备状态、编辑器和像素验证](thirteenth/README.md)。已登记检查项通过 59,934 / 86,754（69.08%），严格验收仍未通过。

前批记录见[第十二批 ESC/POS、解析器与编辑器验证](twelfth/README.md)。已登记检查项通过 58,595 / 86,751（67.54%），严格验收仍未通过。

上批对照见[第十一批整改及证据变化](eleventh/README.md)。已登记检查项通过 56,195 / 86,748（64.78%），严格验收仍未通过。

历史对照见[第十批登记表与验收结论](tenth/README.md)。已登记检查项通过 53,063 / 86,745（61.17%），完整软件符合率仍缺穷尽分母。上批对照见[第九批复核](ninth/README.md)。

> 这里保留第一批的历史数据和当时尚缺的证据。[第二批验收记录](second/README.md)保存逐指令基线。[第三批复核](third/README.md)记录历史固件、双模式预检、独立测试和剩余缺口。[第四批实施记录](fourth/README.md)核对 225 个参数端点、历史固件、SGD 冲突和条码预览。[第五批实施记录](fifth/README.md)列出已接入 SDK 的历史规则、SGD 裁定、编辑器操作和实际预览图像验证。[第六批实施记录](sixth/README.md)补充 TSPL 固件规则、Zebra 历史交叉核对、四协议灰阶和纸边预览验证。[第七批实施记录](seventh/README.md)汇总 ZT610 构建规则、原始字节编辑与预览、状态及异步回包验证。[第八批实施记录](eighth/README.md)涵盖结构化回包、原生打样、远程 v2、历史验证和统一验收缺口。

2026-12-13，洛杉矶时间。基线为 `c694dd533db71edf7f54731856d5b09cdacff635`，开始时没有已跟踪文件差异。原先未跟踪的历史归档留在原位。开始时 570 项文件清单与[上轮工程收尾清单](../2026-12-12-stability/closeout/sources.json)一致，文件 SHA-256 为 `d5f8a86e5c01d7d01e36a46a7276cd4083921e78d3104d1bbf3cbc05d5752afd`。

**严格全量验收仍未通过。** 本轮完成所列功能整改、独立样本和跨层回归。手册目录、命令表单、独立样本、分支覆盖率是四种不同的统计。部分参数表、机型条件、状态迁移与上层等价关系尚缺逐分支独立证据。未固定全部适用分支的分母，不给出协议完成百分比。真机和 Windows 另行安排。

[手册到表单的 970 条映射](verification/manual-map.tsv) · [独立样本结果明细](verification/sample-results.tsv) · [复核与复跑记录](verification/README.md)

[软件回归](verification/README.md)中四包和示例 1,676 项测试全部通过，macOS 回环、Android 与 iOS 模拟器、Web 复跑均通过。Web 重开后快速填写地址出现过两次校验失败，原因待复核。

[1,507 个原生表单反查](verification/form-index.tsv)显示，Python 与五个独立 Dart 脚本按 ID 去重后涉及 361 个表单。其余 1,146 个仍需逐项复查包内用例或补样本。其中有些表单已有功能回归，不能据此判定功能未实现。完整性审核还须检查已有样本未触及的分支。建议优先逐项核对仅按名称匹配的 307 个变体，并解决下述冲突。

## 文档与差异

索引来源、版次、定位规则、PDF 哈希、规范化摘要与目录差异见 [manuals.json](manuals.json)。已重新取回三本官方 PDF，与[原索引](../../remediation/0.3.0/public-command-index.json)记录的文件摘要一致。在线表使用提取日期、URL 和规范化表行摘要，未取得网页原始响应体哈希。此基准只包括核对日可访问的厂商资料。

| 参考 | 复核结果 | 定位与待核实项 |
| --- | --- | --- |
| [Epson TM ESC/POS](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/commands.html) | 252 行相同 | 按网页命令表行定位。跨机型取值并集不能代表单一机型的能力 |
| [TSC TSPL/TSPL2 3.0](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf) | 242 行相同 | 目录按印刷页码，PDF 页序需加 18。固件条件见 [TSPL 记录](tspl.md) |
| [Zebra CPCL Link-OS](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf) | 245 行相同，另核对 7 个正文项 | 页 125 的两种结束命令和页 183、184、237、291、292 的控制字节。保留旧目录同名不同页的条目 |
| [Zebra ZPL II](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf) | 223 行相同，另核对 1 个正文项 | 目录指向的正文页逐项核对。页 306 新增 `~JK`。页 181、318 的格式行 `~DV`、`^PL` 与示例冲突，保留示例写法并登记待核实 |
| [Zebra SGD](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands.html) | 901 节，按编号和动词展开 1,490 项候选 | [独立报告](sgd.md) 分开登记在线资料、历史兼容入口、39 项样例歧义和 4 项标题冲突 |

旧目录 962 行加上 8 个补充定位，共 970 个检查入口。完整性仍依赖正文审查。原生层支持多个别名、子功能及扩展写法，同一个表单可以映射多个定位。[表单差异](catalog-delta.json) 来自基线和本轮两个版本的 SDK 导出，只用于识别接口增减。核心表单从 1,505 到 1,507，新增 `TEXT <expression>` 与 `~JK`。SGD 在 CPCL 和 ZPL 两个入口均从 1,482 到 1,504。未删除旧 ID。

## 四协议分层验证

| 协议 | 主要修复与回归 | 仍需独立验证 |
| --- | --- | --- |
| [ESC/POS](escpos-code128.md) | 原生和结构化 Code 128 统一校验，支持 A/B/C、切换、转义、SHIFT、FNC。预览核对图案、校验和及可读文字位置。切换到 Code 93 清除隐藏选择器 | 机型的代码页与功能号组合、其他码制、图形下载及查询状态机。重复选择器保留线上字节，预览按不增加码字处理 |
| [TSPL](tspl.md) | 字面 `"@1"` 和变量 `@1` 分开，支持 72 种引用、连接、对齐、只读预览和资源差异提示。切换协议或机型、撤销标签创建后清空模拟状态 | 尚未模拟计数器跨份递增和时钟推进。BASIC 完整表达式、TrueType 小数参数、文件与位图分支仍待补齐 |
| [CPCL](cpcl.md) | 多行文本首行与结束命令、传感器和阈值省略、旧模板沿用设备设置。编辑器与预览显示有效值 | 会话参数、文件、复合条码、字体和查询组合，原生多行文本与结构化段落等价性 |
| [ZPL II](zpl.md) | 文字、条码与设备命令参数省略。九种一维码继承 `^BY` 条高。三种速度可按需写入 `^PR`。单独发送 `~JK` | 两个格式冲突，其他指令语义、单位与前缀状态组合、图形下载和条件回包 |
| [独立 SGD](sgd.md) | [操作表](sgd-operations.json) 1,447 项语法明确，39 项样例需复核，4 项冲突。前两类共 1,486 项在两入口各跑 2,032 组独立请求和回包声明检查 | `setvar device.unpause`、`setvar usb.mirror.path`、`getvar wlan.region_code`、`getvar rfid.antenna_sweep` 保持冲突。未穷尽值域、固件限制、混合批量二进制回执和设备状态 |

### 可独立复跑的原生样本

[样本规则](../../../tool/conformance/vectors.py) 从官方格式与参数域写入预期，单独的 [Dart 观察程序](../../../tool/conformance/observe.dart) 只接收输入。计数包括正确拒绝的无效参数与损坏回包。测试样本按参数枚举，不能把笛卡尔积大小当作语法覆盖率。

| 协议 | 原生表单数 | 本组独立样本涉及表单 | 有效请求 | 非法请求 | 有效回包 | 非法回包 | 合计 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| ESC/POS | 295 | 21 | 1,822 | 2,484 | 0 | 0 | 4,306 |
| TSPL | 430 | 23 | 386 | 2 | 30 | 17 | 435 |
| CPCL | 514 | 17 | 1,043 | 8 | 0 | 0 | 1,051 |
| ZPL II | 268 | 5 | 10,601 | 10 | 1 | 21 | 10,633 |
| 合计 | 1,507 | 66 | 13,852 | 2,504 | 31 | 38 | 16,425 |

其中 ZPL `^PR` 7,220 个速度组合涵盖留空及机型限定代号，`^BC` 3,375 个组合取代表性高度及各方向、标志、模式取值。独立 Dart 测试还核对其他命令，但未全部逐项归入上表。表单自带示例的非空检查不计入独立样本。SGD 与各软件包测试单独计数，避免重复累加。

第二次从格式行反查 [102 个无参数样本](verification/literals.tsv)，含 ESC/POS 14 个、TSPL 18 个、CPCL 36 个、ZPL II 34 个，按命令上下文保留重复定位。预期和实测逐字节一致。部分与上表重合，单独记录。运行 `dart docs/reviews/protocol-conformance/verification/literals.dart` 即可复查。

另外对照 [261 条扩展样本及四协议分支表](verification/README.md)，按字节、输入拒绝或回包值逐条核对。以下边界仍影响判定。

- ESC/POS 对照 [GS ( C 握手](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cc.html)、[GS ( L 密度](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn49.html)、[GS ( M 设置](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cm_fn1.html)和[实时蜂鸣格式](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_dc4_fn3.html)。蜂鸣参数和存储区只验证格式。ASCII 文字按库提供的便捷入口计。
- TSPL [通用表达式限制](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=13)的 2,048 字节是否适用于 TEXT 仍需核实。[历史边界测试](../../../koi_printer_command/test/tspl_counter_contract_test.dart)允许 8,191 字节。第 187 页列出 EXITFOR 但文字限制提前退出。GPI 和 KEY 的 7 条组合推导单列标记。
- CPCL [第 288 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=288)的 VCHECKSUM 会话限制与工具会话示例不一致，只确认示例字节。
- ZPL [第 652–653 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=652)与 CPCL 第 314–315 页涉及 CISDFCRC16。对非零数据验证 CRC 和省略简单校验和的写法，简单校验和的宽度、符号仍需澄清。

### 从手册到上层

- [真实 TCP 回环](../../../koi_printer_connection/test/protocol_loopback_test.dart) 对四种查询分别制造拆包、超时、重连、迟到终止字节及旧帧，按新连接的实际回包值断言。[SGD 回执](../../../koi_printer_connection/test/sgd_reply_contract_test.dart) 独立测试。
- [编辑器、SDK 和远程打样](../../../koi_printer_editor/test/device_free_entry_points_test.dart) 导入新旧模板，经过序列化与重新打开，对本机 WebSocket 收发和 SDK 队列捕获的输出分别检查手册字节。包含纸宽、错误定位和未通过预检时零发送的反例。
- [预览像素解码](../../../koi_printer/test/preview_decode_contract_test.dart) 从实际纸面截取图形，独立读取 Code 128 条空与校验值，使用 ZXing 解码 QR。四协议基础样本加 ESC/POS 控制字符和文字位置共 52 项。未推断所有载荷、旋转、分辨率均可扫码。
- [设备动作](../../../koi_printer/test/device_action_preview_test.dart) 在纸面外按顺序显示。ESC B 蜂鸣显示实际量化值。TSPL 的寄存器模拟值与可替代字体、设备图形仅供预览，未解析的设备资源保留提示。

## 复跑和判定

项目根目录执行下列命令。使用新的结果目录，并保留失败批次。

```sh
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
OUT="$PWD/build/quality/protocol-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
dart tool/check_command_coverage.dart "$OUT/catalog.json"
python3 -B tool/protocol_conformance.py --catalog "$OUT/catalog.json" --output "$OUT/protocol"
python3 -B -m unittest tool.test_protocol_conformance
python3 -B tool/run_quality.py --offline --output "$OUT/quality"
```

- [质量入口](../../../tool/run_quality.py) 由 [CI](../../../.github/workflows/ci.yml) 调用。内置校验检查文档、样本和表单摘要变化，发现未审查的目录差异或重复 ID 即失败。跨包检查前后核对源码摘要。每个 `*_test.dart` 都须有可见的成功结果，跳过、丢失测试文件、事件未结束和失败都会被拦截。自动检查无法证明每条 Dart 断言都独立正确。
- `protocol/manual-to-forms.json` 给出手册定位到表单、逐表单的独立样本数和 SGD 双入口登记。按同一批次 `cases.jsonl` 及 `observations.jsonl` 的 ID 对照输入、手册页、预期和实测。完成标志 `vectors.json` 仅在匹配后原子写入。各包 `*-events.jsonl`、`*-tests.json` 与 `checks.json` 记录用例、退出码及时间。锁文件更新必须附变更理由、历史对比和独立预期，禁止从生产输出反填。
- macOS 复核厂商快照时，将三本 PDF 分别保存为 `tspl.pdf`、`cpcl.pdf`、`zpl.pdf`，将 Epson 官网页面命令表按顺序提取为 `escPos.json`，元素为从 1 开始的行号和命令名二元数组。本轮原件保留在本机 `build/quality/conformance/sources/`。执行下列命令重新比对。PDFKit 版面变化、标题冲突和源文档变动需要复核。

```sh
SRC="$PWD/build/quality/conformance/sources"
swift tool/conformance/pdf_text.swift "$SRC"/{tspl,cpcl,zpl}.pdf
python3 -B tool/protocol_conformance.py --snapshot "$SRC"
python3 -B tool/sgd_reference.py "$SRC/zpl.pdf" "$SRC/zpl.txt"
```

## 分开验收的实物项目

| 环境 | 软件中已观察的对象 | 后续真机要核对的差异 |
| --- | --- | --- |
| Epson 机型与固件 | 原生字节、错误输入、预览图案 | 代码页、条码重复选择器、切刀、蜂鸣、纸宽与真实扫码 |
| TSC 不同 EZ 固件 | 变量选择、模拟值隔离与资源占位 | 计数器支持范围、断电保持、时钟、字体、位图和实物标签 |
| Link-OS CPCL | 会话、阈值、迟到回复隔离 | 传感器与走纸、实际校准及换行模式 |
| Zebra ZPL II 与 SGD | 省略位、顺序、双入口请求及模拟回应 | 实际条高、速度与分辨率，配置生效、重启保持与固件差异 |

未向打印机发送指令。上轮连续运行的 6 小时 56 分按原记录保留，与本次不同快照的软件测试分开统计。
