# 第五批历史能力与上层等价性验证

2026-12-14，macOS。**100% 软件符合性未通过。** [第四批](../fourth/README.md)的 225 个参数端点继续作为历史基线。本批检查有明确手册依据的目标限制、编辑器导入与复制、预览纸面输出。各组输入有交集，不能累加为分支覆盖率。真机另行安排，本批未运行 Windows、Android 或 iOS 测试。

## 历史资料与 SDK 预检

- [Epson APG 10.13](https://www.novopos.ch/client/EPSON/TM-T88V/APG/Guide_Roll%20Paper%201.0st_10.13.pdf#page=302) 的 11 个机型通过 `KoiPrinterProfile.escPosCapabilities` 显式选择，例如 `KoiEscPosCapabilities(apg1013: KoiEpsonApg1013.t70)`。只在确认手册适用时设置。[10.05 的第 264 页](https://epson.manymanuals.com/print-scan/tm-j2000/specifications-18300/264)与 10.13 对 TM-T70 的 FS q 支持情况不同。手册版次不能代替固件版本，也不按别名推定。
- [66 条机型参数记录](limits.tsv)由[上一批表格](../fourth/apg.tsv)和[独立夹具](probes.py)生成。42 个选择参数遍历语法层可编码的单字节值，24 个尺寸参数核对上限及后一值。共 10,779 个输入，273 个通过目标参数检查，10,506 个命中限制。另检查 GS v 0 和 FS q 的机型排除项。光栅分段遵循设备与用户限制中较小的行数，不把 GS v 0 行数套到 GS ( L。
- [TSPL/TSPL2 3.0](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf) 的[80 个版本输入](versions.tsv)包括 27 个符合阈值、27 个低于阈值和 26 个未知。两条 SIZE 单宽规则共享一个未知输入。分别比较 A 与 V 系列，V6.98 EZ 缺少补丁号时不能据此认定达到 V6.98.7。GAP 和 BLINE 超过 25.4 mm 的传感器参数另检 V6.21 EZ。
- [SDK 回归](../../../../koi_printer/test/historical_target_test.dart)包括后续文档不兼容时首包零写入。已知不支持时两种模式均阻止发送。未知固件在兼容模式告警、严格模式阻止。原生程序用 `checkTarget` 获取诊断，直接读取 `bytes` 不做设备授权。ESC/POS 原始数据只在已知包边界解析，遇到未知或截断后缀停止，不扫描图像负载。严格模式仍拦截未经完整验证的原始数据。兼容模式无法保证识别未知前缀之后的所有限制。

## SGD 冲突裁定

[复核脚本](sgd.py)锁定 P1134473-11EN Rev A 原文摘要。第 737 页暂停和第 791 页恢复对应不同动作，后者两条例子都写了暂停键。[在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)也有这一问题。

- [旧版第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703)与[另一版第 740 页](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=740)给出了空参数的恢复 DO，[Zebra 知识库](https://support.zebra.com/article/000034877)给出了 now。CPCL 和 ZPL 各测三种 SGD 封装及两种参数，核对完整字节。
- **SETVAR 仍待证。** 旧版的写入示例也指向暂停键。具名程序拒绝有歧义的写法并提示用户选择 DO，不替换操作。通用 CPCL 输入保留历史字节并给出诊断，严格模式阻止。现有资料不能证明该 setter 可用，也不足以判定所有固件均不支持。

## 编辑器和预览

[机型测试](target_contract_test.dart)与[版本测试](version_contract_test.dart)实际导入 JSON，检查复制按钮、指令索引、告警和完整字节。机型输入同时检查两种模式的预览预检。版本测试向对话框显式提供固件，工具栏只传当前预览配置。未证明设备自动发现和远程双方的全部组合。

[图像测试](pixel_contract_test.dart)在 11 个配置下组合三种图像模式与两种抖动选项，使用 9 × 25 二值图和 7 行分段。60 组逐点核对 PNG 和输出字节，6 组按机型限制拒绝。二值输入不能证明灰阶抖动在所有阈值上的效果。

[纸面测试](paper_contract_test.dart)抓取实际预览组件。72 个 TSPL 样例覆盖 ITF、39、CODABAR 的四个角度、三种宽度比和两个方向，核对三条扫描线上条与空的位置及边缘补白。48 个二维码样例覆盖四协议，在 ZXing 解码后核对内容、纠错级别和方向。仍缺其他内容、字体、裁剪、设备状态迁移和全语法分支的等价性证据。历史机型与固件对应关系也未全部取得，尤其是[第四批列出的 Zebra 和 TSC 空缺](../fourth/README.md)。

## 复跑和证据

[工程结果](quality.tsv)共 1,803 项通过，四个包与 SDK 示例的测试分别为 798、198、507、268、32。另有 133 项专项测试，其中两个批量测试分别执行上述 10,779 和 80 个输入。63,849 个旧输入回放及编辑器和应答记录与第二批表格逐字节相同。Chrome 离线回环 11 项通过，两个不同作业、八次查单。命中行是行覆盖指标，未据此推算协议符合率。

在仓库根目录复跑，使用已准备好的 Flutter 离线缓存、Chrome 和 Web 测试依赖。使用全新输出目录。文档对照另需原版 PDFKit 文本，缺少时单独记录该项未复核。最后一步校验输入与观测摘要、逐行比对、软件源码及回环结果，重建本目录的三个 TSV 文件。

```sh
set -e
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
d="$PWD/docs/reviews/protocol-conformance/fifth"
v="$(mktemp -d "$PWD/build/quality/fifth-XXXXXX")"
python3 -B "$d/sgd.py" build/quality/full-command-reference/zpl.txt
python3 -B "$d/probes.py" "$v/all"
python3 -B "$d/version_cases.py" "$v/all"
(cd koi_printer_editor && KOI_TARGET_PROBE="$v/all" flutter test --no-pub -r expanded "$d/target_contract_test.dart") >"$v/all/target.log" 2>&1
(cd koi_printer_editor && KOI_TARGET_PROBE="$v/all" flutter test --no-pub -r expanded "$d/version_contract_test.dart") >"$v/all/version.log" 2>&1
(cd koi_printer && flutter test --no-pub -r expanded "$d/paper_contract_test.dart") >"$v/paper.log" 2>&1
(cd koi_printer && flutter test --no-pub -r expanded "$d/pixel_contract_test.dart") >"$v/pixels.log" 2>&1
python3 -B "$d/../third/recheck.py" "$v/replay"
python3 -B "$d/../third/reply.py" "$v/replay"
python3 -B tool/run_quality.py --offline --output "$v/quality"
CHROMIUM_EXECUTABLE_PATH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" node tool/web_stability/run.cjs "$v/web"
python3 -B "$d/verify.py" "$v"
```
