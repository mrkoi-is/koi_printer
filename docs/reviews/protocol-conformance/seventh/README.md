# 第七批软件验证与整改

2026-12-14，macOS。**严格软件符合性尚未通过。** 本批保留历史未知项，新增机型规则、原始字节编辑、状态与回包验证。真机另排，未执行 Windows、移动端构建和长稳测试。

## ZT610 与 SGD

[发行表](zt610.tsv)记录 2019 年 11 月至 2025 年 3 月的 16 条发行记录、15 个不同构建。每行给出原件页码、发行名称、日期和小标签增强校准的判断。[提取脚本](release_table.py)检查手册摘要，按带日期的标题定位版本。6.8.1 和 6.8 Release 2 的页眉都写 6.8，6.7 Release 2 和 Release 3 共用 V80.20.27Z。

- [Link-OS 7.3 第 6–7 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.3-ReleaseNotes.pdf#page=6)和 [Zebra 000031692](https://support.zebra.com/de/article/000031692)明确说明 ZT610 新增此 SGD。[前一版发行表](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/release-notes/Link-OS-v7.2-ReleaseNotes.pdf)复核此前的 14 个构建。[000028204](https://support.zebra.com/ru/article/000028204)另证 V80 与 V96 的系列切换。早期构建的不支持结论来自功能引入时间，未逐台实测。
- [编程手册第 883 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=883)和[在线格式](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-media-small_label-enhanced_length_calibration.html)给出不含尾空格的键名。发行示例中有一处尾空格，在线值说明还误提 IPP。按 PDF 正文和发行说明判为标签校准，默认 disabled。保留用户原始输入，不把带空格的键名自动归一化。
- [SDK](../../../../koi_printer/lib/src/service/koi_compatibility.dart)仅在绑定配置匹配且明确提供 model 为 ZT610 时采用构建结论。V96.21.38Z 消除这条版本限制，其他 14 个已确认旧构建在两种模式下均拦截。缺型号、同系列其他型号、版本不完整、绑定错配和仅有转引的新版均按未知处理。兼容模式提示，严格模式阻止。独立的原始指令限制仍生效。
- [原生与编辑器测试](calibration_test.dart)对两协议、三种封装、读及两种写入、21 种目标条件逐项核对。SDK 覆盖两种模式，编辑器核对兼容模式下切换目标后的提示、复制开关与字节。[作业与预览](job_test.dart)另测 CPCL 文档的 90 个固件与操作组合、设备读数优先、会话失效和 ZPL 字段中形似指令的文字。ZPL 文档仍要求完整格式，单独的 SGD 程序走原生入口。
- **恢复打印仍有一项动词冲突。** [在线章节](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)将恢复示例写成暂停键。[历史版本第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703)和[厂商操作示例](https://support.zebra.com/article/000034877)支持 DO。未找到可独立验证 SETVAR device.unpause 的示例。沿用具名入口拒绝，增加独立原始文本诊断。兼容模式提示改用 DO，严格模式拦截，不自动改写。在未识别的多指令文本中不做关键字搜索。
- [历史争议表](../third/disputes.tsv)中此 SETVAR 对应 411 条发行记录、两个协议入口和三种封装。核验脚本重新检查第 1631、1655、1678 页及全部 2,466 行。1,176 行仅在名称表有 X，1,290 行缺同名机型。名称表没有区分动词，全部继续保留待证。

## 原始字节、编辑器和预览

- 小票原始组件改用字节元素，支持连续十六进制或空白分隔的整字节输入。非法输入不进入模板。导入校验 0–255 并保存不可变副本，导出返回副本。[组件回归](../../../../koi_printer_editor/test/widgets/left_palette_test.dart)检查非法输入、全部 256 个字节值、撤销重做、模板往返和输出。
- 预检按输出顺序拼接相邻字节块，错误定位到指令起始元素和块内偏移。[原始测试](raw_test.dart)枚举一条 7 字节越界指令的全部 64 种分块，在两种模式下验证预览和模拟队列。按 [Epson ESC *](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_asterisk.html) 的 4 种密度及 GS v 0 的 8 种模式，核对图像载荷内的伪指令、机型支持和不支持两类结果。未识别前缀和残帧仍保留未核实提示。
- 预览明确提示原始效果未模拟。重置命令三个切分点的文字纸面逐像素核对，另复跑既有的灰阶、抖动、标签裁剪、条码及纸面测试。此处没有证明任意原始图像、字体、持久资源或多页状态的实际打印效果。

## 状态与异步回包

[状态测试](status_test.dart)经 SDK 查询接口及模拟适配器运行。状态位的组合用于验证软件，不代表每台机器都能产生这些组合。

| 范围 | 预期与证据 |
| --- | --- |
| CPCL | [第 242 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=242)的 ESC h 全部 256 个字节。位 4 单独报告 resetPending，连续读取不代发 ESC N |
| TSPL | [第 147–148 页](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=147)的 10 种活动码和三个六位字段，合计 2,621,440 种。保留的告警位仅报通用警告。V6.29 EZ、A2.08 EZD、V7.01 EZ 分别对应查询、耗材预警和打印头错误的手册说明，未跨固件系列推算 |
| ESC/POS | 离线原因 256 个字节，需要详情的 8 种首字节各测 256 个详情值。非法详情不抹去已确认的故障 |
| ZPL | [第 228–229 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=228)的错误和警告各取无标志或 64 个单独位，交叉 4,225 组。格式错误的完整帧和重复帧不再误报为超时 |

[回包测试](router_test.dart)对四协议、SGD 及自定义前缀的二进制验证帧逐切分，覆盖写入完成前后、空块、复用缓冲区、重复帧、超时、关闭与非法字节。失败后排队操作不得再写。另测四协议在首包以及 ESC/POS 在第二包时更换会话，旧包不得改变新会话结果。

[ZPL 第 239 页](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/zpl-zbi2-pg-en.pdf#page=239)的 ^HV 在现有可变长解析下存在歧义。若数据末字节与结束标记相同，丢失最后的标记仍可能形成合法短帧。测试保留了两个可接受前缀，不能由此断言无截断。仍需按字段实际长度、标签份数和响应模式补独立依据。

## 复跑和验收

先准备仓库 Flutter 缓存、Web 回环依赖，以及 build/quality 下的 third/link7.3.txt 和 full-command-reference/{cpcl,tspl,zpl}.txt 原始导出。在仓库根目录运行以下命令。

```sh
bash docs/reviews/protocol-conformance/seventh/run.sh
```

[运行脚本](run.sh)写入独立目录。[核验脚本](check.py)检查资料摘要、发行表、专项日志、工程结果、源码摘要、历史基线和 Web 回环。测试数量按来源分别统计，不折算成协议符合率。

### 本次结果

- [工程测试明细](quality.tsv)共 1,811 项通过。格式检查、静态分析、覆盖率门槛、离线 Web 构建通过，工程检查前后源码摘要相同。Chrome 离线回环 11 项通过，观察到两个不同的模拟打印提交和八次查单。
- 另行运行的 262 项测试全部通过。其中新增 62 项，包含固件与编辑器 12 项、作业 7 项、原始字节 3 项、硬件状态模拟 9 项、异步回包 31 项。另复用暂停与恢复 6 项、图像与纸面 194 项。分步执行并用同一核验脚本汇总。
- 63,849 个历史输入的回放结果与基线一致，包括 10,766 个拒绝样例。53,083 个有效输入通过 696 组编辑器程序复核。工程检查另有 51,033 个双路径样本和 354 组程序，与历史输入重叠。
- 剩余缺口包括所有历史型号及构建的完整清单、SETVAR 动词依据、二进制字段长度与多帧归属、跨指令状态迁移，以及逐机型的编辑器操作和预览等价性。没有覆盖全部适用分支的分母，当前证据不足以签收 100%。
