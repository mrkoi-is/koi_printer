# 第八批实施和统一验收

2026-12-14，洛杉矶时间。**严格软件验收未通过**。本轮在 macOS 本地使用模拟设备、SQLite、TCP 与 WebSocket 回环。没有连接真实打印机，Windows 和真机另计。工程回归与协议完整性分别记录。

## P0 证据基线

从 `c25a0e3707d663425b111a65cab770baf5c5e578` 及已有 90 行工作区状态继续。变更前 2,663 个文件的校验清单摘要为 `9b14b060ae9c337c0648174d5bdc509e7c77b89c386fd5cd990e7fb88a98ca87`。使用 Flutter 3.50.1、根目录 pubspec.lock 和[锁定手册](../manuals.json)。未把前七批工作区内容还原到提交状态。

[输入摘要](inputs.tsv)固定第七批九组输入和独立预期。[核验程序](audit.py)逐 ID 检查原生和 SDK 结果，在内存中分别删除一项回包预期和一项终态预期，两种均应报错。回放中的手册规则和[无直接回包审查](../second/reply_absence.py)用于区分明确无直接回包、依赖上下文、存在回包声明和未给出判断。声明不能证明响应内容、设备执行成功或物理出纸。保留 25 项依赖上下文的输入。

[六个入口分表](matrix.tsv)中 53,083 个成功输入有 1,614 项语法不变与 111 项语法变化的显式预期。其余 51,358 项没有显式语法终态预期，覆盖不涉及语法状态的命令以及另有专项测试的情况。不得将该数解释为缺陷数或全部待测分支数。每次运行输出的 `expectations.tsv` 可按 ID、文件、行号和手册锚点追查。

## P1–P3 历史与协议

- [TSC 目录记录](tsc-downloads.tsv)从厂商[北美](https://usca.tscprinters.com/en/downloads)、[拉美](https://latam.tscprinters.com/en/downloads)、[印度](https://in.tscprinters.com/en/downloads)等地区目录检索摘要提取 26 组型号、固件字符串和刊载日期。相同厂商的地区站按同源处理，检索摘要仅作候选。没有把系列名展开到同系列各机型，也没有把发布日期当成设备的安装时间。
- [版本验证](test/firmware_test.dart)针对 [TSPL 3.0 第 50 页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=50)的 EXPORT CONFIG 和[第 313 页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=313)的 SET RESPONSE，逐条比较两个模式。对 5 个 V7.08 EZ 输入核实 V7.09 EZ 下限阻断，4 个 A2.12 EZD 输入触发 A2.18 下限阻断，2 个 A2.18 EZD 输入达到该版本下限。其余含后缀、跨系列和不同方言的组合保持未知。达到下限仍不证明机型全部选件可用。
- 已复核 [ZT610 的 15 个构建](../seventh/zt610.tsv)。仅命中明确目标、版本和结构化 SGD 校准键时解除通用原始指令限制。Zebra [Link-OS 产品页](https://www.zebra.com/us/en/software/printer-software/link-os.html)列出 7.7，未获得可按机型逐条核验的 7.4–7.7 完整发行表。Epson [TM-T88VI 指令表](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/tmt88vi.html)含选件差异，未据此将所有固件判为等同。
- 四协议和 SGD 历史回放共 63,849 项，成功 53,083，拒绝 10,766。编辑器 696 组程序重放全部正例。另核对 44,544 次回执声明变异。[225 项字面值](../fourth/endpoints.tsv)复核结果为 29 个 ESC/POS 编码、60 个 TSPL 编码和 136 个 TSPL 拒绝。相关 293 项探针中 130 个正例组成 10 组剪贴板程序。
- SGD 独立审核保留 [411 条发行记录的六种路由](../third/disputes.tsv)。[在线页](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)与[新版手册](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=782)的恢复示例使用暂停键。[2016 年版第 740 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=740)明确列出 DO 恢复键，SETVAR 例仍为暂停键。2,466 个 SETVAR 组合中有 1,176 个仅命中名称标记，1,290 个缺同名机型。全部保留待证，禁止由 DO 推导 SETVAR 或自动交换暂停和恢复。

## P4–P8 可用路径与限制

1. [连接层](../../../../koi_printer_connection/README.md)的两个查询接口现在返回结构化结果。成功收集但无法判定完整性的单条响应在兼容模式告警，严格模式下只保留诊断字节。无法归属的批次没有单条业务值。传输异常仍可能在生成结果前抛出，不能承诺所有中途断线和非法帧都留下完整字节。
2. [原生作业](../../../../koi_printer/lib/koi_native_program.dart)按独立 SGD 封装串行交换。整份标签和 SGD batch 保持一次发送。仅识别单个字面二进制编号字段的限定格式，不能从 [^HV 的 n 参数](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=239)推导所有内容的实际长度。多响应同写暂按无法唯一归属处理，严格模式预拦截。
3. [远程 v2](../../../../koi_printer/lib/src/service/koi_remote_protocol.dart)使用 capabilities、print 或 printStrict、status、cancel、synced 和 reviewed。原生请求提交 program，模板提交 manifest。接收端独立重编译，使用本机策略与发送端较严格的一方。旧 SQLite 表隔离，旧版待处理请求不会恢复。原生程序自身的 JSON 格式版本仍为 1。
4. [接收端](../../../../koi_printer/lib/src/service/koi_remote_file_receipt_store.dart)提交前预留 SQLite 空间，终态和预留释放在事务内完成。默认保留 30 天，未同步回包额外保留 7 天。期限不随查询重置。可能出纸的未知结果过期后仍保留防重身份。编辑器将已同步副本保存在本地偏好存储，用单独的查单键和 8 KiB 预留键应对空间不足，共享底层配额。当前按整条回执补取，真实介质满和断电持久性仍需验证。
5. [编辑器](../../../../koi_printer_editor/README.md)新增原生打样、手动预检绑定、严格导出确认和离线历史。原生程序预览可显示语法变化与回包预期。实际设备行为、任意图形及跨页资源仍有未模拟分支。现有转换仅覆盖已验证的模板场景，未实现所有原生替代方案。
6. [完整软件回环与故障注入](test/cross_layer_test.dart)对照固定 ZPL 字符串，从编辑器客户端经过 WebSocket、队列、TCP 模拟设备和 SQLite。提交后断开客户端，输入分块及相邻两个 FF，重启后按原 ID 查阅，验证第 5 条回包、仅一次打印传输与离线副本。另测预留失败、终态失败后重查、编辑器配额不足、严格导出确认及 1,725 个语法终态。

## P9 复跑与结论

[统一核验输出](acceptance.txt)以状态 1 退出。工程、独立专项和历史样本按各自口径记录，不能相加推算符合率。逐项解除条件见[缺口表](gaps.tsv)。

| 检查 | 结果 |
| --- | --- |
| [工程门槛](quality.tsv) | 1,828 项通过。格式、静态分析、覆盖率门槛、离线 Web 构建通过，检查前后源码摘要一致 |
| 第七批专项重跑 | 262 项通过，含作业 7、原始字节 3、异步路由 31、状态 9、SGD 与校准 18、纸面及图像 194 |
| 追加专项 | 42 项通过，含新跨层与故障 5、TSC 目录 26、历史配置绑定 2、第五批版本和 APG 各 1、第六批版本 1、主机名 6 |
| 编辑器 Web | Chrome 离线回环 11 项通过，观察到 2 个不同的提交 ID 和 8 次查单。原生二进制链路由 Flutter 组件和 TCP 回环另测 |
| 统一软件符合性 | 历史范围、SGD 动词、终态及跨层等价等仍有未决项，不签收 |

本次 637 个历史回放来源文件的清单 SHA-256 为 `5d3e2175f1171ca4ff370b2d6d9ba89dbad52ac120e11f45d2f199d2483947e0`。工程门槛的来源清单摘要为 `15ce741700d0e735dde35e98e01db6d84c387a73be0ec156e25168de77180846`，两种清单范围不同。[附加证据索引](evidence.tsv)保留手册、脚本、夹具和本次运行日志的摘要。

初次连接回归发现握手用例仍直接比较旧列表，已改成核对可用数据。SGD 新夹具尾部多加了换行，按引号帧规则修正。一次历史回放因 SQLite JSON 路径在 Dart 中未转义而中断，修正后从独立目录完整重跑。查单取消测试还发现跳过地址保存导致时序不同，已恢复保存并保留已有查单凭据。

[SQLite 本次采样](bench.jsonl)沿用 8,192 条历史记录和 128 条近期记录的基准，各操作预热 8 次，采样 100 次，取三轮 P95 中位数。与[历史 JSON 样本](../../2026-12-12/receipts/json.jsonl)相比，查单从 152.909 ms 降到 0.350 ms，保存进度从 223.257 ms 降到 1.081 ms，保存终态从 227.809 ms 降到 0.874 ms。各自降幅超过 80%。JSON 未在本次负载下重测，本基准不包含大块原生回包。

使用与[第七批](../seventh/README.md)相同的手册导出和缓存，另需 full-command-reference/tspl.pdf。仓库根目录执行 `bash docs/reviews/protocol-conformance/eighth/run.sh`，输出独立目录。单独重算矩阵可用 `python3 -B docs/reviews/protocol-conformance/eighth/audit.py 输出目录 --matrix`。统一验收在存在未关闭项时以非零状态退出。
