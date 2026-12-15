# 第九批四协议与 SGD 软件符合性复核

2026-12-14 · macOS · **统一严格验收未通过**。本批仅用软件模拟、环回网络、临时 SQLite 数据库和本机浏览器。真机另行安排，Windows 不在本轮范围。完整适用分支和历史版本清单仍不具备可验证的分母。

## P0　基线与复跑

从仓库根目录运行 `bash docs/reviews/protocol-conformance/ninth/run.sh`。需要既有 Flutter 缓存、Chrome 和[第八批](../eighth/README.md)所列手册导出。脚本先复跑旧门禁，只有旧门禁明确报告未关闭事项或全部通过才继续。任何测试失败或输入漂移均中止。已有相同源码的完整第八批输出时，可依次运行 `bash docs/reviews/protocol-conformance/ninth/additional.sh 输出目录` 和 `python3 -B docs/reviews/protocol-conformance/ninth/audit.py 输出目录`。

[审计脚本](audit.py)复核源码快照、历史刺激集、[新增输入摘要](inputs.tsv)、独立生成的关联表、测试日志与逐行 ID。缺失补充证据、旧门禁未过、[未关闭项](gaps.tsv)任一存在时均以非零退出。不能用删除用例、版本记录或待证行的方式通过验收。

## P1　机型与固件

- 从 [TSC 亚太](https://apac.tscprinters.com/en/downloads)、[北美](https://usca.tscprinters.com/en/downloads)、[印度](https://in.tscprinters.com/en/downloads)和[拉美](https://latam.tscprinters.com/en/downloads)等地区目录检索摘要提取 [41 条记录](tsc.tsv)，同一厂商的不同语言站点按同源处理。逐一与[手册机型表](../third/tsc.tsv)和[第八批记录](../eighth/tsc-downloads.tsv)比对。共 [80 个候选关联](targets.tsv)，涉及 77 种型号拼写。其中 21 个名称和固件族精确匹配，33 个关联名称，2 个选件，20 个无同名表项，2 个固件族疑点，1 个名称冲突及 1 个别名疑点。9 行与前批的型号、固件及日期三元组重复。TDP-244CE 没有映射为 TTP-244CE。期望列表示显式传入该型号和版本时的程序行为，不能推定具体机器已经安装。
- 对 MB240、MB340、MB240T 和 MB340T，目录列出 A2.17_EZD，[TSPL 3.0 第 17 页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=17)确定 A 系列。[经销商资料](https://datamark.com.au/tsc-resource-centre/)可辅助核对拼写，可能来自同一厂商。SDK 只为这四个精确型号接受该拼写，仍检查绑定的配置 ID。其他带下划线的构建没有统一改写。[480 组双模式检查](test/targets_test.dart)分别应用第 50 页 A2.18、第 313 页 V7.09 EZ 和第 321 页 A2.17 EZD 门槛。首轮预期把 A1.87 EZ 的 EXPORT CONFIG 误判为未知，复核第 50 页不要求 EZD 后改为版本过低。
- [Link-OS 候选表](link-os.tsv)收录 [7.4 发行说明镜像第 6 页](https://manuals.plus/m/c280c00a31cf6cce152a4fa2f8e83768ddf2a11067ef5c2a92f37895f9f5682b.pdf#page=6)的 25 条和 [SOTI 兼容记录](https://pulse.soti.net/support/soti-connect/certified-device-list/?v=latest)中的 30 条 7.6 构建。46 条在旧表中有同名同分支记录，9 条没有。精确构建仍缺独立佐证。7.5 和 7.7 未取得完整逐机型表。对 55 条候选的 330 个入口与封装组合，双模式分别验证争议动词和小标签校准的读取、启用、停用。没有把 ZT610 V96.21.38Z 的校准结论推广到后续构建或相邻型号。
- [Epson 版本和指令依据](epson.tsv)区分 [TM-P60II 的剥离器机型和其他机型](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/history.html)。6.11、6.14 与 5.14 是参考文档收录节点。TM-U220 的 GS ( E 功能 5、6 有更新记录但未注明精确构建号。

## P2–P4　语法、回包与状态

[独立测试](test/epson_test.dart)核对 Epson [功能 5](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn05.html)长度进位、21,844 组记录上限和非法尾部。6 组回包反例在修复前暴露了过长零填充未被拒绝的问题。现在按[功能 6](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn06.html)、[功能 12](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn12.html)、[功能 16](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn16.html)区分编号宽度和设置值宽度。功能 12 的表列出 1 至 5 位，并引用允许 115200 的[功能 11](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn11.html)。对串口项目 1 保留这一明确速率的六位例外。没有推断所有机型支持这一速率。

[Zebra 在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-device-unpause.html)及缓存手册第 791 页在恢复章节中使用了暂停键名。[旧版第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703)、[2016 版第 740 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=740)与[官方支持示例](https://support.zebra.com/article/000034877)能支持 DO 的恢复语义。SETVAR 仍缺独立证据。原 411 条发行记录乘 6 种入口及封装仍有 2,466 项待证，新增的 330 项候选场景分开记录。对完整独立文本序列和批次逐条定位冲突，严格模式拦截，兼容模式告警，保留原文。结构化 SGD 不开放该争议写法。没有把字段中的相似文本当成操作，也没有自动改写动词。

[多字段和状态测试](test/branches_test.dart)覆盖单标签内多个唯一编号的字面量、可选尾部 ^FS、重复编号、未定义引用及长度上限。多个标签、外部存储格式、动态数据和不唯一引用仍不能推定长度。模拟轨迹区分暂停、解除暂停和未知，不表示已确认打印机状态。

[传输测试](test/transport_test.dart)覆盖经典蓝牙、BLE 通知与单次读取。另有 TCP 分片、超时、超长、断开测试。失败时保留原会话、所有者和诊断字节，禁止当作业务结果和盲目重发。异常数据最多捕获前 2 MiB，超长明确标记截断。这个上限不能计为任意长度完整存储。

## P5–P7　远程作业、存储与编辑器

v2 新帧在摘要内绑定作业代次和指令列表，校验步骤顺序、单条或整批归属、长度、截断标记与拒绝结果。历史 v2 帧仍按原有证据强度校验。回执嵌套结构不可变。原生作业的历史记录区分已传输、未发送、结果未知、完整回包、不确定回包、诊断回包、缺失回包和整批回包。没有按标签内部的查询序号擅自拆分一次写入。

人工核对回执与释放预留空间在同一事务内完成。测试包括生产写入路径触发 SQL 中止后重开、[独立进程在三个事务时点非正常退出](test/recovery_test.dart)、重新查单和防重、错误代次、回包错序、编辑器持久化失败后立即离线读取与恢复同步。辅助进程直接操作临时数据库，不能等同于真实整机断电。编辑器写入失败后重新加载持久层，避免展示未落盘副本。

[SQLite 样本](bench.jsonl)沿用 8,192 条历史记录基准，每轮 100 次、三轮 P95 取中位数。与[历史 JSON 样本](../../2026-12-12/receipts/json.jsonl)相比，查单 152.909 → 0.391 ms，保存进度 223.257 → 1.081 ms，保存终态 227.809 → 1.300 ms，降幅分别为 99.74%、99.52%、99.43%。JSON 未在本轮并行负载下重测，基准未覆盖大块回包。

## P8　独立语法预期

[语法验证](test/syntax_test.dart)按 CPCL 手册第 40–42 页的 B、VB、BARCODE、VBARCODE 及 ZPL 第 64–65、124–125、326–327、431–433 页的 ^B0、^BO、^PR、^RLM 登记不改写解析语法的分支。默认及自定义语法均对照字节、直接编码、原生程序、序列化重建与预览轨迹。CPCL 的开始键和行终止模式、ZPL 的两个前缀、分隔符和单位与打印状态分别核算。

[按 ID 去重的矩阵](matrix.tsv)在原有 1,725 个显式终态预期之外增加 8,742 个。53,083 个成功输入中共有 10,467 个具备上述语法证据，另有 42,616 个未登记显式语法预期，包含可能不适用的项目。没有把它们统称为缺陷，也没有用语法不变推断设备状态、字体、像素、纸面或 RFID 数据不变。

## P9　验收记录

[工程测试统计](quality.tsv)合计 1,835 项通过。既有专项 304 项和本批 36 项通过，另有 11 项 Web 回归通过。工程套件、专项及浏览器场景有交叉，不能相加推算覆盖率。225 项既有参数边界已复核，含 136 项 TSPL 拒绝、60 项 TSPL 编码和 29 项 ESC/POS 编码。扩展端点输入共 293 条。

63,849 个唯一输入含 53,083 个编码成功和 10,766 个预期拒绝。696 组编辑器程序复核所有成功输入。四张结果表与冻结的历史基线一致。6 份刻意破坏的补充证据均被[反向验证](negative.py)拦截。首轮验证期间修复了 Epson 长度校验，旧快照失效。最终全部工程检查和重放使用独立目录，源码摘要复核通过。

[统一验收输出](acceptance.txt)退出码为 1。第一段的 51,358 是原始矩阵缺少显式语法预期的输入数，叠加本批不重复的 8,742 条后余 42,616。历史证据、语法、争议动词、会话、接收端、存储、编辑器、预览及独立预期仍有缺口。尚不能宣称 100% 软件符合性。
