# 第四批四协议与 SGD 软件符合性记录

2026-12-14，macOS。**严格全量验收未通过。** 本批补齐了第三批列出的 225 个参数字面值的双路径测试。保留跨机型及固件、状态、原生语法和上层等价性未证分支，不按样本通过率推算完成百分比。Windows 与真机不计入。没有向打印机发送作业。

## P0 至 P2　历史范围和适用条件

- [历史关联表](legacy.tsv)从 [Zebra P1105470-20EN Rev B](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.2-ReleaseNotes.pdf)提取明确列名、初版说明及跨页条目。本次新增 225 个机型与固件组合，覆盖 44 种机型拼写和 93 个发布日期记录。[127 条日期记录](release.tsv)的新增数为零只表示本批未新增。第 85 页保留原构建拼写，第 86 页只记构建尾号。两个服务包跨页取标题，不将概览系列展开为机型。
- [SGD 机型核对](sgd.tsv)合并旧表 411、新表 225、7.3 原件 25、7.4 转引件 25 条记录。686 条记录分别核对两个操作，共 1,372 项。802 项有同名标记，570 项无精确名称匹配。两者都不能证明特定固件支持相应动词。未把两个协议入口和三种封装重复计为设备支持证据。[7.7 产品页](https://www.zebra.com/us/en/software/printer-software/link-os.html)不能代替 7.4 至 7.7 的官方逐型号发行表。
- [Epson 端点和机型](epson.tsv)将 29 个端点关联到[现行命令表](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/applicables.html)的 54 列，保留 X、v 和横线。[历史范围表](apg.tsv)核对 [APG 10.13 转引件](https://www.novopos.ch/client/EPSON/TM-T88V/APG/Guide_Roll%20Paper%201.0st_10.13.pdf#page=302)中 18 个端点在特定机型上的 66 条越界记录。18 个独立图形编码对照输入另测各历史上限及其后一值。通用编码器按字段容量输出，未自动套用历史机型限制。
- [APG 10.05 第 264 页](https://epson.manymanuals.com/print-scan/tm-j2000/specifications-18300/264)及 10.13 第 302 页均列 FS q 的 J2000/J2100 高度字段上限 576，T90、T88IV 为 288。TM-T70 在旧表排除，在新版表给出 288，现行表标 v。缺少变更固件号，不能确定设备分界。10.13 第 446 页同一参数 n 出现两次，未将第二个 n 擅改成 t。第 433 页的停止蜂鸣参数不能证明任意模式可用。两份转引件属同一厂商文档系列。
- [TSC 机型与版本](tsc.tsv)将 62 行机型与 5 项规则交叉，保留 200 个待核实具体 EZ 版本的条件和 110 个不可与 EZ 直接比较的 A 系条件。型号表未提供逐台运行时版本。

## P3　端点及倍率

[端点清单](endpoints.tsv)固定第三批原表摘要，按入口、命令、槽位、目标和值定位 225 个不同输入。ESC/POS 29 项编码。TSPL 60 项编码、136 项拒绝。引用列沿用旧语法样例的手册页或 Epson 行号。每个正常输入核对全字节，拒绝输入核对参数错误类别。错误类别不单独证明报错原因。组合约束包括条宽比例、固定字库倍率和几何容量。例如 PDF417 的一个模块已需 2 × 7 点，区域宽或高 1 点不可能容纳，另测 600 × 600 正例。

[测试生成器](endpoints.py)另含 66 个条码倍率及 2 个 PDF417 对照，共 293 个输入，124 个编码、169 个拒绝。原生与 SDK 程序路径观察一致。依据 [TSPL/TSPL2 3.0 第 58 至 59 页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=76)，修正只检查比例导致的超限放行，POST 默认改用 1 点。33 个标识含别名。对手册未列倍率的标识保留原比例检查。[补充倍率测试](ratios.py)针对 9 个标识的 1 比 2 与 2 比 5 分别检查低一档、最高档和超一档，共 54 例。别名继承、未列倍率、打印区域、内存及设备选件仍需逐版本核实。

## P4　SGD 勘误裁定

1. **getvar wlan.region_code 限定为历史语法证据。** [V68.18.7Z 第 111 至 113 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.2-ReleaseNotes.pdf#page=113)在 QNx 802.11n 语境中并列给出地区与国家查询。五条指令的下划线旁都有排版空格，表头和正文使用连续键。结合[地区键文档](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-region-code.html)及[厂商知识库](https://support.zebra.com/article/000014662)，采用连续键名，保留独立 country 查询。现行示例仍写 country，不据此认定所有设备均支持 region。两入口各 1,507 个操作。三种封装分别测试读取字节、回执键和多余参数拒绝。历史文档只直接展示 U1，另外两种是通用封装软件测试。
2. **setvar device.unpause 待证。** [当前章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)示例实际使用 device.pause。[V72.18.2Z 第 141 至 142 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.2-ReleaseNotes.pdf#page=142)仅列键名，无法证明写入动词。保留已有 do，不替换成 pause，不生成未经证实的 setter。

## P5 至 P8　SDK、编辑器、预览与远程

SDK 新增 ELLIPSE V6.91、指定 EFT/FNT 字体 V6.80 和文本对齐 V6.73 的 EZ 版本检查。BLOCK 仅检查非默认对齐。版本解析允许紧邻 EZ 和数字补丁段，按主次版本比较。已确认低版本两模式拦截，未知版本兼容模式警告、严格模式拒绝。预检汇总兼容性诊断后再终止，以保留后续元素的差异提示。

编辑器显示条码上限，验证切换 UPC-E 至 Code 39、超限拒绝和恢复有效值。[剪贴板核对](clipboard.tsv)以 10 组程序验证 124 个正常输入及 6 个地区查询，逐项复核导入、导出及复制。大图形输入在本机整组耗时约 62 秒，未做交互性能验收。

[条码测试](scale_contract_test.dart)验证 9 个结构化类型的编码上限及超限拒绝。ITF、Code 39、Codabar 在三种宽窄比下用独立序列核对黑条左边界、宽度、间隔与总宽。未覆盖真实字库、所有图像像素、设备状态及异步回包。第三批的自动探测、转换范围与跨代远程限制仍存在。

## P9　验证和复现

[分包结果](quality.tsv)共 1,788 项通过，另跑 33 项专项测试和 11 个浏览器场景。格式、静态分析、覆盖率门禁、Web 构建通过。Web 回环 2 个请求各打印一次，查单 8 次，无取消。Android、iOS 本批未复跑，第三批结果仅作历史记录。首次检查因新增目录项及分析提示中断，修正后全量重跑。目录变更期间的回放已作废。

冻结回放 63,849 个唯一输入、53,083 个正例的 696 组编辑器序列和回执核对均与第二批一致。现行门禁另计 51,033 个输入、4,521 个多余参数探针及 10,549 条编辑器指令。不同集合有重合，不能相加。专项报告使用本机 build/quality/fourth，历史输入沿用[第三批导出方式](../third/README.md)。下载 APG 10.13 至本机 apg.pdf，SHA-256 为 eff8a2ab12b23265652e41d0bb8fb8bd63f3f2c6d236f884120403fdbd9ad75f。使用新的输出目录，保持源码不变。

```sh
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
d="$PWD/docs/reviews/protocol-conformance/fourth"
v="$PWD/build/quality/fourth"
swift "$PWD/build/quality/full-command-reference/extract.swift" "$v/apg.pdf"
python3 -B "$d/history.py" "$v/../third/link.txt"
python3 -B "$d/endpoints.py" "$v/endpoints"
python3 -B "$d/ratios.py" "$v/ratios"
python3 -B "$d/clipboard.py" "$v/endpoints"
python3 -B "$d/scope.py"
python3 -B "$d/apg.py" "$v/apg.txt" "$v/apg"
(cd koi_printer && flutter test --no-pub "$d/scale_contract_test.dart" "$d/../third/native_contract_test.dart")
python3 -B "$d/../third/recheck.py" "$v/replay2"
python3 -B "$d/../third/reply.py" "$v/replay2"
python3 -B tool/run_quality.py --offline --output "$v/quality3"
CHROMIUM_EXECUTABLE_PATH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" node tool/web_stability/run.cjs "$v/web"
python3 -B "$d/verify.py" "$v"
```
