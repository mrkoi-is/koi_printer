# 回执声明独立补查（ZBI 修改前）

下表保留首次补查时的数量。后续修正了 3 项 ZBI 声明，新增样本与最终回执复核见[分层记录](results.md)和[社区方案](community.md)。

[补查入口](reply_proof.py)为 38 个表单新增 92 条声明断言，原生请求与 SDK 序列均通过。[逐样本记录](reply-proof.tsv)给出输入、预期、两处实测、判据和手册正文链接。这 92 项已通过[独立规则](../../../../tool/conformance/second/replies.py)并入统一检查，复用原正例。基础断言含 CPCL 新增的 13 个坐标正例，以及 ESC/POS 和 ZPL 在单正例专项补入的 216 个回执断言。

| 入口 | 基础断言 | 补查 | 合计 | 仍缺独立依据的空值 |
| --- | ---: | ---: | ---: | ---: |
| ESC/POS | 249 | 62 | 311 | 5,816 |
| CPCL | 461 | 12 | 473 | 2,336 |
| TSPL | 24 | 18 | 42 | 6,601 |
| ZPL | 427 | 0 | 427 | 11,610 |
| CPCL 的 SGD | 6,558 | 0 | 6,558 | 0 |
| ZPL 的 SGD | 6,558 | 0 | 6,558 | 0 |
| 合计 | 14,277 | 92 | 14,369 | 26,363 |

基础断言包含有依据的空值。另有 26,363 条成功输入未指定回执，两个入口都返回空值。脚本检测这些输入今后是否出现待审的非空声明，保留未审标记。不能仅凭观察为空就断言手册规定设备无输出。

## 逐指令依据

- ESC/POS 的 30 个表单按 [Epson 命令索引](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/commands.html)所指的逐功能说明核对，包括历史指令。例子包括 [FS g 2](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lg_2.html) 的返回字节数、[GS ( E 功能 14](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn14.html) 中仅蓝牙名称参数 65 需要握手，以及 [GS ( C 的 NAK](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cc.html) 在握手过程中请求重发。`GS I` 此处只核对 [n 为 1 的机型标识](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_ci.html)。[处理标识](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ch_fn48.html)绑定输入值，设备可能合并通知。
- CPCL 的 3 个表单按 [DUMP-IMAGE](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=265) 和 [TYPE](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=325) 核对。图像输出需要标签会话，读取文件需要工具会话，部分扩展名无返回。这里只检查声明，不模拟会话或文件状态。
- TSPL 的 5 个表单按 [OUT 和 OUTR](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=233)、[LABELRATIO](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=285)、[UHF](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=401) 和 [HF 读取](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=414)核对。PDF 页码比正文印刷页多 18 页。`OUT` 可选不同端口，`OUTR` 仅走 RS-232，HF 读取需先设置位置。`responseWindow` 是 SDK 为可变输出选定的接收方式。手册未保证所有输出都能从当前连接读回，也未定义统一的时间窗。

## 复核方法

在仓库根目录运行以下命令。参数是包含第二批原始观察文件的质量检查目录。

```sh
python3 -B docs/reviews/protocol-conformance/second/reply_proof.py build/quality/second/accept/gate-03
```

脚本使用[冻结摘要](evidence-lock.json)核对输入文件，按运行记录核对两个观察文件的摘要。每组 ID 必须唯一且集合相等。预期取自原始显式断言或手写的文档规则，按命令、参数和参考页匹配。两条路径分别与预期比对。本次另在内存中逐项删除观察、删除声明字段、将值改为空、将值替换为错误标签。两条路径合计 736 次篡改均被检测。上述核对范围限于请求中声明的回执类型与选择字段，未验证实际响应内容、超时、异步分包或设备输出。
