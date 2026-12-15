# 第十三批软件符合性验证

2026-12-14 · macOS · **统一严格验收未通过**。软件模拟及定向回归，未重跑全工程和 Web，真机另排。

## P0、P9　进度和复核

[第十二批](../twelfth/summary.tsv)原始登记表中 ESC/POS 是 821 / 2,044（40.17%），第十一批为 813 / 2,041（39.83%）。以文件重算为准。

[同一批规则](cohort.tsv)通过数从 58,595 提升至 59,934，共 86,751 项。新增 1,328 条解析器终态证明和 11 个 ESC/POS 原生语法证明。[扩展统计](summary.tsv)加入 3 个历史待证项后为 59,934 / 86,754（69.08%）。另有 23,798 项待验、3,022 项未知。未复跑项目沿用历史状态，登记范围没有穷尽全部适用分支。测试次数不参与加权。

[完整登记表](ledger.tsv.gz)和[逐项变化](delta.tsv)使用原有规则 ID。比较命令可复算全部差异。[专项验收记录](acceptance.txt)含 106 个通过的测试，10 份删行、缺少成功标志等损坏证据被拒绝。[输入摘要](inputs.tsv)及[输出摘要](proof.tsv)供复核。审计阶段退出 1 且末行 NOT ACCEPTED 代表仍有缺口，退出 2 表示证据失效。运行脚本若提前中止须检查失败日志。

## P1、P3　历史资料与 SGD

Epson [TM-P60II 第 59 页](https://download4.epson.biz/sec_pubs/bs/pdf/TM-P60II_trg_en_revL.pdf#page=59)和[带剥离器版本第 67 页](https://download4.epson.biz/sec_pubs/bs/pdf/TM-P60II_peeler_trg_en_revL.pdf#page=67)分别给出动态状态页的 5.14 和 6.14 门槛。[普通版第 55 页](https://download4.epson.biz/sec_pubs/bs/pdf/TM-P60II_trg_en_revL.pdf#page=55)另列 iOS 蓝牙设置条件。与[第九批版本资料](../ninth/epson.tsv)对照，保留[三个独立候选](history.tsv)，面板功能和原生指令之间仍缺逐构建等价证据。

[Zebra 当前恢复打印说明](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)两个示例仍使用暂停名称，[旧版第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703)可支持 DO。SETVAR 缺独立直接证据，保留 2,778 个争议组合。

## P2、P4　语法和设备状态

[判定器](check.py)重放 68,382 条输入，复核 1,707 个待验规则对应的 [2,988 条输入](checks.tsv)。对命令作用域明确的字段、设置及查询，核对 CPCL 起始符和行模式、ZPL 前缀、分隔符、单位及显示终态。每组全部样本通过才更新。剩余 [379 条规则](pending.tsv)覆盖 770 条输入，其中 CPCL 42 组、ZPL 19 组、两种 SGD 入口各 159 组。格式调用、重置、解释器切换及动态命令等仍需独立状态预期。

[页模式测试](test/state_test.dart)枚举 11 个表单的参数和错误输入。参考 [ESC L](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_cl.html)、[ESC S](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_cs.html)、[ESC V](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_cv.html) 和 [CAN](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/can.html)。24 组序列验证模式、方向、暂不生效的设置、页缓冲操作、FF 别名及初始化。状态是基于请求的模拟，未探测实际行首和机型能力。未知指令会中断连续推断。仅关闭通用语法项。

## P5 至 P8　回包、存储、编辑器和像素

回包及存储仍继承前批证据。新增[编辑器交互](test/catalog_test.dart)分三组串行运行，覆盖[354 个程序](catalog.tsv)、4,521 个表单、10,549 步。复核导入、标题、显示轨迹、复制后重开及模拟回调。无绑定目标时严格模式禁止发送，取消导出不写剪贴板，确认后导出的字节须匹配历史基准，且打样仍被禁用。没有发送到真实设备。完整设备选件、每个参数组合与全部交互仍待验。

[像素测试](test/pixels_test.dart)以独立坐标函数生成黑白点阵，交叉 7 个宽度、7 个高度、3 种图像模式和 2 种抖动方式，逐点核对归一化预览图的 RGBA、尺寸及无插值设置，同时独立组装列式、光栅、图形字节并比对。覆盖 7 行分片、8 位和 24 行边界。未验证屏幕最终合成、字体、灰度全域及实物。

## 复跑

依赖本机 Flutter、Python 3.10 以上及第十批冻结输入。从项目根运行，取首行 Output 的绝对路径作为 z。

```sh
d=docs/reviews/protocol-conformance/thirteenth
v=build/quality/tenth/verified
bash "$d/run.sh" "$v"
python3 -B "$d/negative.py" "$v" "$z"
python3 -B "$d/../tenth/audit.py" --compare "$d/../twelfth/ledger.tsv.gz" "$d/ledger.tsv.gz"
```
