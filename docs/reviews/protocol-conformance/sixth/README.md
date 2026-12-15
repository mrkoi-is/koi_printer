# 第六批固件边界和预览验证

2026-12-14，macOS。**严格软件符合性仍未通过。** 本批把能够复核的 TSPL 固件门槛接入原生程序预检，修复灰阶判定和 CPCL 预览边缘误差。下列统计按证据类型分别列出。样例、表单、机型行、工程测试不能相加后换算成协议完成率。真机、Windows 和移动平台本批未跑。

## 历史固件和 SDK

[门槛表](thresholds.tsv)按 [TSC TSPL/TSPL2 3.0](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf)印刷页码记录 70 行规则。通过 [SDK 预检](../../../../koi_printer/lib/src/service/koi_compatibility.dart)接入 104 个不同原生表单。只在绑定配置匹配时采用固件值，V 系和 A 系不相互推算。指定 EZ、EZC、EZD 的 A 系功能校验对应后缀，缺失或不相符保留未知。GPM 采用补丁级分界，单有 A2.15 不足以证明已达到 A2.15.111。

- [固件测试输入](cases.py)复用已锁定的独立语法夹具，另按手册构造目标条件。DMATRIX 省略形状的两个输入单独移除语法中的 a0。A 系与 V 系的上下界是合成输入，不能据此认定每个版本都实际发行过。
- [逐项结果](versions.tsv)包括 240 个达到门槛、120 个低于门槛、269 个未知。SDK 兼容和严格模式分别检查诊断码与阻止标记。编辑器实际导入 JSON，核对兼容模式的指令索引、复制按钮和字节。已知不支持会禁止复制，未知时保留提示。达到门槛不代表整段程序可以在严格模式下发送，原始数据的完整效果仍有独立限制。
- [设备绑定回归](models_contract_test.dart)用[机型表](../third/tsc.tsv)中 62 行配置标识逐一检查 120 种语法条件。每个条件检查无版本、别的配置绑定、与规则跨系列的版本。两种模式均须报告未知，严格模式同时阻止。[记录](models.tsv)按配置行保存，不能当作 62 项实机版本证明。
- 同一份手册的[完整自检](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=55)和[系统自检](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=56)给出 TDP247、7.00 EZ。相同样机的[版本变量](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=376)仅返回 7.00。三张样图属于同源。对照机型表第 16 页的 TDP-247 V 系列，分别测试裸版本、自检拼写和人工确认后的 V7.00 EZ。SDK 不自动推断缺失的系列，不把样机版本作为其他同型设备的默认值。

## Zebra 与 SGD

[27 个历史关联](zebra.tsv)取自 [Link-OS 7.3 原件](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.3-ReleaseNotes.pdf#page=6)中九张发行表，24 个也能在[前版](../third/link-os.tsv)复核。第 5 页概览的 ZT630 Plus 与九个版本表不一致。结合 [Zebra ZQ600 Plus 支持页](https://www.zebra.com/us/en/support-downloads/printers/mobile/zq600-plus.html)和[7.0 版历史表](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.0-ReleaseNotes.pdf#page=21)，这九个 V100 构建采用 ZQ630 Plus。保留原概览记录，未把两个名称注册为全局别名，也未将 ZQ630 无 Plus 机型的能力外推。这是对已有关系的复核。

[Zebra 知识库 000035225](https://support.zebra.com/zh-CN/article/000035225)和[000035294](https://support.zebra.com/fr/article/000035294)记录了 Link-OS 7.6 起主机名的行为变化。[主机名回归](hostname_contract_test.dart)依据 P1134473-11EN Rev A 第 1270–1271 页，测试两协议的三种 SGD 封装，检查 GETVAR、SETVAR 长度 0 至 64、全部 ASCII 字符分别位于首中尾，以及四种非 ASCII 输入。通过项核对完整字节及 JSON 往返。7.6 的行为说明不足以确认指令最早支持版本。[社区记录](https://www.gettillforge.com/toonbank)给出 7.7 的 V93.21.53Z 线索，未取得可逐型号复核的完整厂商构建表，未写入已确认规则。

**恢复打印的 SETVAR 仍待证。** [官方在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-device-unpause.html)与 [2013 年手册转引](https://www.servopack.de/support/zebra/ZPLPROG2013.pdf#page=715)均将恢复的写入示例指向暂停键。[历史手册第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703)与[官方知识库](https://support.zebra.com/article/000034877)支持恢复时使用 DO。[编辑器测试](sgd_contract_test.dart)覆盖 CPCL 与 ZPL 三种封装，验证导入包含冲突 setter 的程序时前面的暂停操作也不被保留，随后可以导入正确程序。分别检查默认、空参数和 now，以及明确暂停的两种动词。保留第五批的具名拒绝、通用 CPCL 诊断，不自动替换用户操作。

## 图像与纸面

- **灰阶边界**。修复前，灰度 1 在阈值 1 下因浮点权重相加被判成黑点，首字节得到 C0，预期 80。改为整数加权和白纸合成后做一次除法。[灰阶测试](gray_contract_test.dart)穷举 256 × 256 组灰阶与阈值，检查预览 PNG、ESC/POS 光栅、TSPL 两种位极性、CPCL 的 CG 和 EG、ZPL 的 GFA 数据。保留旧阈值常量数值，修正文档中调高调低的效果说明。
- **透明度与抖动**。[分数计算](dither.py)按传入误差独立计算 9 × 5 彩色图，包含透明、半透明、不透明和字节边缘补白。[组件测试](dither_contract_test.dart)对四协议、256 个阈值和两种抖动组合检查预览组件的 PNG 与输出图形数据。2,048 个组合仅对应这张测试图。
- **裁剪与二维码**。40 mm、203 dpi 的 CPCL 标签使用 320 点的整数纸宽。原预览以小数点数缩放，右下角 4 例偏移。改为整数网格后，二维码的平滑插值使两个样例解码失败，现已禁用二值图的平滑插值。[54 个裁剪样例](edges_contract_test.dart)逐点检查 320 × 320 的实际纸面，含横线、竖线、贴边、越界一点及完全越界。TSPL 和 ZPL 另测偏移和反向。仅 18 个贴边正例断言原生指令，越界图只核对裁剪。重新运行第五批的 48 个二维码解码、72 个条码扫描和 11 个 Epson 配置测试。

## 尚缺证据

历史机型、固件构建和硬件选件未穷尽。手册冲突仍缺针对 SETVAR 的独立动词证据。未识别的原始数据、跨指令状态、回包时序、字体、其他分辨率及远程双方状态变化缺少逐分支证明。尚无完整适用分支分母。

## 本次校验结果

- [工程测试](quality.tsv)共 1,804 项通过。格式、静态分析、覆盖率门槛、离线 Web 构建通过，工程检查前后源码摘要一致。Chrome 回环 11 项通过，确认两个不同的提交和八次查单。
- 211 项独立运行的测试通过，含 194 项图像和纸面、12 项 SGD、2 项机型与绑定及 3 项批量导入。批量导入包括第五批的 10,779 个 Epson 输入、80 个 TSPL 样例和本批的 629 个 TSPL 样例。部分测试复用前批，未全部计作新增。
- 63,849 个唯一输入回放与旧表一致，含 53,083 个成功输入和 10,766 个拒绝输入。成功输入另经 696 组编辑器程序复跑。工程检查中的 51,033 条双路径输入、354 个程序和 10,549 条指令与历史回放有交集。

## 复跑

从仓库根目录执行 `bash docs/reviews/protocol-conformance/sixth/run.sh`。脚本使用新的本地临时目录，执行工程检查、Chrome 离线回环、独立测试和历史回放。失败时先看对应日志。完成后[统一校验](check.py)会比对源码、固定夹具、实测结果和第二批的四份记录，再生成三张结果表。本次实际分组运行了这些命令，脚本另做了 Bash 语法校验。

复跑需要 FVM 工具链、离线依赖、Chrome、Web 测试依赖和本地手册缓存。手册原件与中间文件位于被 Git 忽略的 build 目录。请保留以下原版资料及 PDFKit 导出文本。导出方式为 `build/quality/full-command-reference/extract.swift`，校验脚本会拒绝摘要不符的版次。

- `build/quality/full-command-reference/tspl.pdf` 及 `tspl.txt`，TSC 3.0。
- `build/quality/full-command-reference/zpl.txt`，Zebra P1134473-11EN Rev A。
- `build/quality/third/link7.3.txt`，Link-OS P1105470-21EN Rev A。

可用 `pdftoppm -png -scale-to 960 -f 55 -l 56 build/quality/full-command-reference/tspl.pdf /tmp/tsc-sample` 检查自检图。另将页码改为 376 查看版本变量。原件摘要核对后仍需人工阅读图片中的型号和固件字段。

脚本复用第五批版本测试入口和纸面捕获方法。前者默认仍检查原 80 个样例，第六批单独要求 629 条。后者使用相同的纸面尺寸和取样方式，没有放宽解码、颜色、位置或码值断言。原 CPCL 宽度断言改用 40 mm 纸张在 203 dpi 下的 320 点作为独立期望值。
