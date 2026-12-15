# 第三批软件符合性复核

2026-12-14，起点为本地提交 `c25a0e3`。**严格验收仍未通过。** 已知样本数、版本命中数、机型表标记数均不能作为适用分支总数。Windows 和真机单列，不计入本轮。

## 阶段记录

| 阶段 | 已验证范围 | 尚未解决 |
| --- | --- | --- |
| P0 基线 | 复核 63,849 个唯一输入与 696 组编辑器序列。旧边界清单 313 行已重算 | 旧清单只记录字面值，不能代表合法性 |
| P1 版本 | Epson、TSC、Link-OS 逐表建索引，见下文 | 厂商历史全集、停产型号、固件分支、旧版官方 SDK 与驱动仍缺完整对照 |
| P2 适用性 | 计数器 40 个版本判断、两项 SGD 冲突和一组跨来源操作，校验删行、错绑和错误版本 | 同名、同页和相同数字都不能单独证明多个版本等价 |
| P3 原生 | 原生编码和 SDK 序列重开复跑 53,083 个成功与 10,766 个拒绝，逐组摘要与第二批一致 | 样本未穷尽状态、设备选件、参数组合和异步返回 |
| P4 SGD | 两个入口各 1,506 个已注册操作，三种封装。复核有争议的动词和历史通用入口 | 候选操作仍有 2 项无精确正例，另有[历史与值域问题](../second/sgd.md) |
| P5 SDK | 两种策略、会话固件绑定、设备读数优先、旧版计数器整单拦截 | 设备读数由调用方提供。尚无通用自动探测、持久绑定或覆盖每条指令的版本判断 |
| P6 编辑器 | 远程打样可选择严格模式。对满足条件的票据二维码提供本次转换、另存、取消 | 仅处理顶层 UTF-8 文本二维码。原始二进制、其他编码和其他指令均未证明可转换 |
| P7 预览 | 共用预检，严格模式下 TSPL 结构化设备字体有差异提示。确认后校验原始输出不变 | 字库、资源、条码解码、裁剪、跨页状态尚缺逐机型独立像素和状态对照 |
| P8 远程 | 客户端请求与接收端下限取严格策略，拒绝跨模式复用同一请求 ID。查单沿用原 ID | 尚缺不同代际接收端、全部设备变化与重连场景的联测 |
| P9 复核 | 见[执行记录](results.md)及下方复现步骤 | 历史全集、独立预期与未决冲突仍阻止整体签收 |

## 资料与版本判定

- [Epson 适用机型表](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/applicables.html)按[原手册索引](../second/manual-proof.tsv)的 ESC/POS 行号保存[252 行、54 列](epson-models.tsv)。两种勾分别记 X 和 v，共 8,636 和 290 格。其余 4,682 格记为短横线。保留原符号，不推断具体固件和参数范围。
- [TSC 3.0 第 16 至 18 页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=16)按页图核对[62 行](tsc.tsv)，含 195 个不同型号字符串。保留 DH240T 重复、PE-X1161 拼写和 PEX-2000 跨页行。A、V 为版本族。可维护性字段不能决定命令支持。[TE 系列下载页](https://apac.tscprinters.com/en/products/te-series-4-inch-performance-desktop-printers)还列出 TE210、TE241、TE310 等型号，不能由手册 TE200 行推断全部成员。A2.19_EZD 等版本与 V6.xx EZ 不作数值比较。
- [Zebra P1105470-20EN Rev B](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.2-ReleaseNotes.pdf)按[127 个发布日期](release-index.tsv)定位，候选取同页前七行，保留相邻原文，缺失或冲突须看原页。[411 条记录](link-os.tsv)含 57 个不同名称，其中 183 条来自单栏，228 条按[双栏页图](link_columns.py)校对。第 79 页只给构建尾号，保留斜线分隔，不补造中间段。
- [P1105470-21EN Rev A](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.3-ReleaseNotes.pdf#page=4)列出[63 条分支关系](branch-index.tsv)。其第 10 页复印的 7.2 表与上版一致，不能算第二独立来源。[增补表](supplement.tsv)另含 7.3 原件 25 条和 [7.4 转引件](https://manuals.plus/m/c280c00a31cf6cce152a4fa2f8e83768ddf2a11067ef5c2a92f37895f9f5682b.pdf#page=6) 25 条。7.3 第 5 页 ZT630 Plus 与第 6 页 ZQ630 Plus 不自动归并，ZD4、ZD6 系列后缀及 ZR300 Plus 同样待核。[厂商产品页](https://www.zebra.com/us/en/software/printer-software/link-os.html)已列 7.7，7.4 原件及 7.5 至 7.7 逐机型发行表仍需补齐。
- [手册版本索引](firmware-index.tsv)对第二批资料的 PDFKit 文本定位到页、行和摘要。TSPL 156 行、Zebra ZPL 与 SGD 合卷 176 行、CPCL 5 行。正则会匹配示例和占位符，也会漏掉跨行版本。同页起始命令只供反查，不能替代正文判定。

## 证据与反例

[边界表](bounds.tsv)的分类保留原始重算结果。62 项已直接命中。17 项数字等值经[专项测试](native_contract_test.dart)确认定宽报文，涵盖 ZPL 传感器、时钟和 TSPL MAXICODE、TLC39。未证明不补零的输入也应接受。3 项定义已变化，包括 FS q 单图横向上限和两种列图功能 113 的颜色编号。剩余 231 项未直接命中，其中 CPCL 两种 SETFF 零偏移和 ESC/POS 功能 49 四个矩形端点已有拒绝测试。其余 29 项 ESC/POS 和 196 项 TSPL 仍须按机型和条件复核，详见[历史判据](../second/other-limits.md)。不能为清零而生成超出设备能力的正例。

[CPCL 手册](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=44)第 44 页将 Aztec 结束符写成 ENDQR，第 47 至 50 页专门说明和示例使用 ENDAZTEC。沿用后者，测试重开与完整行尾，历史机型另核。[TSC 第 269 印刷页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=287)按 @51–55 和 @56–60 分别要求 V6.37 EZ 与 V6.74 EZ。[计数器表](counter.tsv)只计固件条件，SDK 另测 @50 对照组。

[SGD 名称交叉表](../second/sgd-models-operations.tsv)有 17,654 个标记、14,385 个空格和 8,677 个未匹配位置。两项[争议明细](disputes.tsv)限定在上述 411 条记录，交叉两个入口和三种封装得到 4,932 条候选，全部待证。2,352 条有同名标记，2,580 条无法精确匹配机型。未匹配不表示设备不支持。

- [wlan.region_code](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-region-code.html)的读取示例使用另一个键 wlan.country_code。写入示例不能证明读取。
- [device.unpause](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)的写入示例指向 device.pause。保留 do 的独立证据，不据此新增 setvar。[旧无线指南](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/wirelessconfig-h1-en.pdf#page=21)中的 wlan.international_mode 另测 CPCL 通用入口。
- [Link-OS 6.3 第 67 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.2-ReleaseNotes.pdf#page=67)与[编程指南第 756 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=756)共同支持复核 device.reset_button_enable。[126 个关联](reset-button.tsv)复用 18 种与机型无关的编码预期，限同版列出的 7 个机型。无同名标记也可以有正文证据。设备重启、默认值保持和实际读写仍待证。

## 复现

在项目根目录准备独立的空输出路径。PDF 需为前述版次，`ref` 目录中保留第二批的 tspl、cpcl、zpl 原件与同名文本。采用相同版本的 PDFKit 导出文本，摘要不一致时复查原件、行号与表格。下列脚本不连接打印机。

```sh
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
d="$PWD/docs/reviews/protocol-conformance/third"
ref="$PWD/build/quality/full-command-reference"
v="$PWD/build/quality/third"
swift "$ref/extract.swift" "$v/link.pdf" "$v/link7.3.pdf"
dart "$d/../second/field_inventory.dart" > "$v/fields.jsonl"
python3 -B "$d/recheck.py" "$v/current"
python3 -B "$d/reply.py" "$v/current"
python3 -B "$d/inventory.py" "$v/current" "$v/fields.jsonl" "$v/link.pdf"
python3 -B "$d/supplement.py" "$v/link7.3.pdf"
python3 -B "$d/firmware.py" "$ref"
python3 -B "$d/matrix.py"
python3 -B "$d/branches.py"
(cd "$d" && python3 -B -m unittest test_matrix)
(cd koi_printer && flutter test --no-pub -r expanded "$d/native_contract_test.dart")
python3 -B tool/run_quality.py --offline --output "$v/validation"
CHROMIUM_EXECUTABLE_PATH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" node tool/web_stability/run.cjs "$v/web"
python3 -B "$d/android.py" "$v/android4"
python3 -B "$d/../second/ios_retry.py" "$v/ios"
python3 -B "$d/retry_apk.py" "$v/android4" "$v/android5"
python3 -B "$d/evidence.py" "$v/validation" "$v/web" "$v/android5" "$v/ios" "$v/current"
```

`recheck.py` 从第二批独立生成器建立新观察，逐组比较基线，不覆盖历史文件。编辑器每批最多 120 组，再检查复制内容和输入 ID。运行中不要修改源码与测试。机型表和争议表只用于离线审计，尚未用作运行时通用能力库。
