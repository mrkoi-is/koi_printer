# Zebra SGD 独立复核

> 这里保留第一批的历史数据和当时尚缺的证据。当前进度、已修复项和剩余缺口见[第二批验收记录](second/sgd.md)。

2026-12-13 复核。**严格验收仍有未决项。** 以操作为单位，1,486 项在 CPCL、ZPL II 两个入口均通过了至少一个独立输入的命令字节和回执声明检查。其中 39 项的手册样例存在歧义。另有 4 项标题与实际指令目标冲突，单独保留，未计入通过。设备状态、机型限制、固件反应和全部参数组合尚不能据此认定一致。

## 依据与计数

- [Zebra ZPL Programming Guide P1134473-11EN Rev A](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf) 为 2026 年 7 月版。本次获取的 PDF 与旧快照的 SHA-256 相同，均为 `b1f83b0822f176bb20b7cfe14a37ea33fb552c3d6bcf05da1b4c2704ad3aaa0c`。旧索引为 901 节、1,465 个展开操作。独立提取以第 613–1564 页的标题和操作小节为准，另计第 631 页没有独立小标题的 do 格式，对连接编号和密钥编号分别展开。
- [Zebra 在线 SGD 目录](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands.html) 中三个 SGD 分类可抽取到 889 个不同的带点名称，与 PDF 重合 888 个。线上独有 `device.serial_number.option_board_date`，PDF 第 769 页为 `device.serial_numbers.option_board_date`，两者均保留。PDF 独有的 13 个名称可用下文命令列出。
- [独立操作清单](sgd-operations.json) 每行记录页码、操作、变量、判定和输入数组。`null` 表示线上没有第二个参数，空字符串表示必须发送双引号。清单由 [提取脚本](../../../tool/sgd_reference.py) 读取手册生成，脚本不读取 Dart 注册表或产品编码器。输入来自手册示例、默认值、选项、范围或人工解析的占位符。产品目录仅作为受测对象。
- 旧目录每入口 852 个读取、584 个写入、46 个执行。新增 11 个读取、7 个写入、4 个执行后，每入口 863 + 591 + 50 = 1,504 项，双入口共 3,008 个表单。两入口复用同一套 SGD 实现，独立于 CPCL、ZPL II 核心命令计数。

| 统计单位 | getvar | setvar | do | 合计 |
| --- | ---: | ---: | ---: | ---: |
| 展开候选 | 850 | 591 | 49 | 1,490 |
| 冲突未认定 | 2 | 2 | 0 | 4 |
| 已测请求 | 848 | 589 | 49 | 1,486 |
| 额外兼容、分支及正文示例 | 15 | 2 | 1 | 18 |

其中 `syntax` 有 1,447 项、1,980 个输入，`review` 有 39 项、52 个输入。每入口合计 2,032 个输入，两入口测试 4,064 次请求。标为 `review` 的条目依据小节语义和通用格式，在示例动词错误、前缀残缺或历史写法不同处保留复核标记。对额外 18 项逐项验证字节，包含第 608 页的 `ip.telnet.enable`、632 页的日志异名、1742 和 1750 页的分支查询。正文中疑似拼写错误的写入示例（如第 1100 页将模式写向状态变量）没有单凭示例新增写入路径。

## 四处目标冲突

| 页码与官方在线章节 | 仍待证实的操作 | 已验证的字节目标及交叉证据 |
| --- | --- | --- |
| [791](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-device-unpause.html) | `setvar device.unpause` | 示例写向 `device.pause`。[旧手册第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703) 写入目标相同，但另有 `do device.unpause ""`。[英文支持文档](https://support.zebra.com/article/000034877) 使用 `"now"`，原有空参数列表继续发送此值。显式传入空字符串可选旧格式。[西语版](https://support.zebra.com/es/article/000034877) 翻译了命令词，未用作字节依据。 |
| [1058](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-usb-mirror-path.html) | `setvar usb.mirror.path` | 示例写向 `usb.mirror.appl_path`。[旧手册第 943 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=943) 同样如此。[西语机型手册](https://docs.zebra.com/la/es/printers/desktop/bm-zd620-and-zd420-desktop-printers-user-guide-ditamap/c-zd620-420-usb-host-port-and-link-os-usage-examples/t-zd410d-ug-exercise-1-copying-files-to-a-usb-flash-drive-and-performing-usb-mirror.html) 的示例是应用目录，未证实根目录写法。 |
| [1486](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-region-code.html) | `getvar wlan.region_code` | 示例及[旧手册第 1279 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=1279) 查询 `wlan.country_code`。未找到可独立确认另一读法的官方译本。 |
| [1527](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-rfid-commands-/r-sgd-rfid-antenna-sweep.html) | `getvar rfid.antenna_sweep` | 示例查询 `rfid.adaptive_sweep`，[旧手册第 868 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=868) 为 `rfid.adaptive_antenna`，两种读法均保留。未找到可独立确认标题读法的官方译本。 |

四项都已断言手册实际印出的目标。没有把暂停操作当作恢复，也未将不同设置直接视为等价。消除这些差异仍需官方勘误或区分机型、固件的独立记录。

## 实施与验证边界

- 第 607–608 页的 SGD 封装由 `KoiSgdFraming` 处理，支持逐条 CR/LF、逐条空格、批量 `! U … END ` 加 CR/LF。沿用带类型的参数校验，拒绝混用协议与普通打印指令。编辑器按入口保留格式选择，复制和预览使用相同字节。批量 API 按指令顺序保留回执声明，未实现任意混合二进制批量回复的自动切分。
- 第 622 页清空日志允许任意可编码字符串，旧空调用仍输出空引号。第 831 页 `setvar file.dir` 改为等待响应窗口。第 903 页补齐两个 MQTT 地址的 TLS、主机、端口和长度校验。另按页码直接测试 64 个整数区间上下界及越界值、4 个 Kerberos 字段长度、7 组内联选项。参数范围尚未逐字段穷尽。
- 连接层独立覆盖 849 个普通名称的带引号响应、空值、未知值、嵌套引号、截断和非法字节，另测目录分支、枚举结束标志、文件原始响应。专用状态与 RFID 日志沿用现有分帧测试。未在打印机上执行任何命令。
- 编辑器目录遍历校验 3,008 个表单的搜索和编码绑定，属于集成回归。独立字节断言来自命令层表格和编辑器手写批量示例。编辑器对 SGD 预览的是设备命令字节，不据此推断已模拟所有设备状态。

[独立回包脚本](verification/sgd_replies.dart)与[逐项结果](verification/sgd_replies.tsv)另核对 236 个 SGD 状态输入，72 个有效、164 个应拒绝。涉及第 1097–1099 页的 18 个错误位、12 个警告位、引号、组合、截断和标志冲突。另有 CPCL 和 ZPL 各 12 项请求与响应声明。260 项均符合预期。声明只检查等待方式，实际解码仅指前述状态输入。独立脚本与既有测试可能重叠，不相加作为覆盖率。

## 复现

在仓库根目录运行，使用项目 Dart 与 Flutter。以下三组分别通过 93、12、8 个测试，包含既有回归。

```sh
(cd koi_printer_command && dart test test/sgd_manual_contract_test.dart test/zebra_sgd_additional_settings_test.dart test/native_reply_contract_test.dart test/native_commands_test.dart test/native_wire_structure_test.dart test/native_form_boundaries_test.dart)
(cd koi_printer_connection && flutter test --no-pub test/sgd_reply_contract_test.dart test/native_reply_framing_test.dart --name 'SGD|default device query')
(cd koi_printer_editor && flutter test --no-pub test/native_command_catalog_widget_test.dart test/editor_workflow_test.dart test/sgd_session_test.dart --name 'SGD')
dart tool/check_command_coverage.dart
```

以上测试读取已锁定的清单，无需联网。需要从源文件复核时，将官方 PDF 保存为 `build/quality/full-command-reference/zpl.pdf`，在 macOS 运行以下命令。可选的 `--html` 指向已保存的在线目录网页。只有手工审核过差异后才使用 `--write` 重建表格并复核证据锁。

```sh
ref=build/quality/full-command-reference
swift tool/conformance/pdf_text.swift "$ref/zpl.pdf"
python3 -B tool/sgd_reference.py "$ref/zpl.pdf" "$ref/zpl.txt"
```
