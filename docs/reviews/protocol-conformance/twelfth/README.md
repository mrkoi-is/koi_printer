# 第十二批软件符合性跟踪

2026-12-14，macOS。**严格验收仍未通过**。本轮只做软件验证。真机另排，未执行 Windows 验证、全工程与浏览器套件。

## P0 和 P9　统计

[同口径进度](cohort.tsv)沿用第十一批的 86,748 项，新增 2,400 项通过，增幅 2.77 个百分点。纳入 3 个历史待证项后，[新登记表汇总](summary.tsv)为 58,595 / 86,751，约 67.54%。[逐项变化](delta.tsv)包含新增与状态变动。规则等权，只有 PASS 进入分子。未知、待验、失败均保留在分母。旧批次未复跑的项目沿用历史状态。未穷尽分支的范围核查仍在登记表中，不能由这个比例推断产品兼容率。

## P1 和 P3　版本资料及 SGD

[TM-P20 技术参考 Rev. K](https://download4.epson.biz/sec_pubs/bs/pdf/TM-P20_trg_en_revK.pdf#page=60)第 60、63、64 页给出 1.01 ESC/POS 起的蓝牙设置、无线动态状态页二维码、蓝牙状态页差异。[历史记录](history.tsv)区分型号选件和面板能力。未获得各固件对应的原生指令证据，保留 UNKNOWN。

[Zebra 在线手册](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-unpause.html)的恢复打印示例仍指向暂停，[历史手册第 703 页](https://cpws.zebra.com/cpws/docs/zpl/zpl-zbi2-pm-en.pdf#page=703)可支持 DO。缺少独立 SETVAR 依据，2,778 个争议组合保持 UNKNOWN。未将同名指令或旧版 DO 用于放行 SETVAR。

## P2 和 P4　语法与状态

[枚举测试](test/esc_test.dart)覆盖 8 个通用单字节排版表单的原生参数域。ESC !、ESC SP、ESC E、ESC G、GS B 各遍历 256 个值。ESC - 检查 6 个有效值和其余 250 个字节。GS ! 枚举 256 个高低半字节组合，经横纵倍率参数编码，接受 64 个合法组合。ESC @ 无参数。另测缺参、多参、范围外、非数字、导入导出。上述 8 项仅关闭通用语法，机型差异和纸面输出独立待验。

[判定器](check.py)对照输入、字节、拒绝结果、回包提示和通用预览轨迹。只对本批明确列出的字段、查询和设置验证 CPCL 起始符与行模式、ZPL 前缀与分隔符及单位不变。只有组中每条输入都满足预期才关闭。新增 2,392 条规则，涉及 [3,911 个输入](checks.tsv)。解析器累计 19,162 / 20,869，剩余 1,707 组。未把语法字段不变推广为设备状态不变。

## P5 至 P8　编辑器和预览

[Epson ESC !](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_exclamation.html)、[ESC -](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_minus.html)、[GS !](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_exclamation.html)、[ESC E](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_ce.html)、[ESC G](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_cg.html)和 [GS B](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_cb.html)用于核对模式位与倍数。轨迹展示请求属性，不模拟纸面像素。初始化恢复设备默认值，遇到尚未建模的命令后停止沿用已知属性，避免错误外推。编辑器在无打样回调时也展示逐条轨迹。

[界面测试](test/catalog_test.dart)按 [354 组程序](catalog.tsv)覆盖 4,521 个表单、10,549 步。使用历史字节基准，核对序列标题、轨迹与 SDK 一致、复制后重开、模拟打样回调。无网络和真实设备发送。另测非空序列拒绝覆盖、删除后重算、严格模式拦截与兼容模式回调。样例不能证明交互和像素分支全部等价。异常回包与存储恢复仍沿用上批证据。

## 复跑

从项目根目录运行以下命令。需要本地 Flutter、Python 3.10 以上和第十批冻结回放。首行 Output 给出本次目录。使用新目录核查证据，保留以往结果。

```sh
d=docs/reviews/protocol-conformance/twelfth
v=build/quality/tenth/verified
bash "$d/run.sh" "$v"
```

将 Output 路径设为 w 后可运行以下命令。验收结论与测试计数见[记录](acceptance.txt)。只有最后输出 NOT ACCEPTED 且退出 1 才表示正常完成但未达标。核验失败退出 2，其他测试失败会提前中止。

```sh
python3 -B "$d/negative.py" "$v" "$w"
python3 -B "$d/../tenth/audit.py" --compare "$d/../eleventh/ledger.tsv.gz" "$d/ledger.tsv.gz"
```
