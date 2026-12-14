# 第二批分层回归记录

2026-12-13，洛杉矶时间。**软件严格验收未通过。** 原生编码与 SDK、编辑器交互、预览、模拟器及真机各自验收。各层结果按实际运行的源文件区分。

## ZBI 修改后的验证

- [社区方案与官方条款](community.md)促成 ZBI 回执修复。交互启动的控制台头进入响应窗口，关闭交互的启动仍不请求读取。已运行 209 项命令测试、16 项 Python 契约测试、8 项社区方案专项测试、8 项 Aztec 测试、150 项预览相关测试、30 项连接及回环测试和 26 项上下文测试。分别计数，不作为手册分支总数。
- [重放](replay.tsv)与 [TSPL 追加组](tspl-replay.tsv)共 63,849 个输入，原生和 SDK 两条路径都符合预期。53,083 个正例中，16,703 个已有声明预期，30,812 个沿用先前手册规则，5,543 个经新增规则核对，25 个依赖上下文。后两类共 44,544 次篡改全部被识别。仅代表这批输入的声明核对。
- [上下文测试](context_contract_test.dart)包含一项集合检查及 25 项逐输入测试。1 个 ACK 检查末块和续块，22 个 CPCL 调用和 2 个 TSPL 调用分别验证发送与显式指定回复长度。模拟文件行为未覆盖任意脚本执行。

本次重放的源文件清单含 631 个文件，SHA-256 为 2698b4f42bb7406e33236da3d0075310f7c909b45f73565308ef38bcd7c6433a。[编辑器逐条索引](positive-editor.tsv)记录 696 组序列的 53,083 条正例，全部通过实际导入、导出与模拟剪贴板比对。未把拒绝样本计作编辑器成功导入，也未用剪贴板结果推断所有可视化控件的功能等价。

## 前一轮 Epson 修复

- [Epson FS q](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lq.html) 的横向尺寸限 1–1023 字节。单图和多图记录现在逐幅检查，完整载荷下也会拒绝宽度 1024 的第二幅图。纵向仍依赖机型。
- [Epson 功能 113](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl_fn113.html) 的列图颜色编号限定在 49–51，覆盖 2 字节及 4 字节长度头。功能 112 保留独立规则。
- 此前已按 [画线说明](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cq_fn48.html) 和 [矩形说明](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cq_fn49.html) 修复斜线、零长线及矩形坐标关系，保留反向水平和竖直线。把旧基线中三个错误的斜线正例改为横线，同时更新由该输入派生的一条越界反例。补测中另保留原斜线作为拒绝样本。Zebra 编程指南第 298–299 页支持只设置维护提醒单位，已补足中间空槽及尾部省略。
- 末次 Epson 修改后，escpos_vendor_regression_test.dart 与 native_commands_test.dart 共 75 项通过，修改的两个实现文件与厂商回归测试静态分析通过。用[重放脚本](replay.py)从手写预期重新生成数据，用两次独立 Dart 进程分别调用原生请求和 SDK 序列。脚本核对源文件前后摘要、用例 ID 唯一性、完整输入锁及两路结果。重放不运行剪贴板和模拟器。

## 不计入最终全量通过的运行

1. 编辑器 C02 旧测试用固定睡眠判断异步写入是否完成，出现过一次失败。已改成等待实际写入启动，再检查 TimeoutException 的持续时间。真实计时单测与[可控时钟探针](write_clock_test.dart)均通过。后者核对排队 50 毫秒、写入后 1999 和 2000 微秒、迟到写完成和会话失效次数。未放宽产品超时。
2. 在最后两处 Epson 修复前，统一流程通过静态检查、51,021 个主输入、4,519 个额外参数探测和 354 组剪贴板序列。扩展编辑器复验完成的首两组共 15,129 个正例，目标为 52,660 个。发现需要再次修改实现后停止旧版质量检查与扩展编辑器运行。没有把未跑完的步骤或早期快照的数字算为最终通过。
3. 较早快照完成过 Android 与 iOS 的中断恢复、查单和冲突重放。上一轮外层 zsh 收集脚本错误使用只读变量，Android 原始记录和退出码经单独复核。最近一次 iOS 运行和清理退出码均为 0，延长的仅是宿主机冷启动与启动应用的期限。[小分区重试](android_retry.py)强制重建后构建成功，模拟器仍要求 7,372.80 MB，当时可用 4,576.77 MB，未进入应用测试。最终版本仍需重新执行全量质量检查、Web 及各平台回归。未验证 Windows 或实体设备。

## 本地复核

在仓库根目录使用本项目 Flutter 和已缓存依赖。每次使用新的输出目录。重放记录按输入计数，多路径通过仅计一次。

~~~sh
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
F=docs/reviews/protocol-conformance/second
V="$PWD/build/quality/second/fresh"
mkdir -p "$V"
python3 -B "$F/replay.py" "$V/replay"
python3 -B "$F/tspl_replay.py" "$V/replay" "$V/tspl-replay"
python3 -B "$F/direct_reply.py" "$V"
python3 -B "$F/positive_editor.py" "$V" --replay
python3 -B "$F/positive_editor.py" "$V" --replay --check
export KOI_CONTEXT_INPUTS="$V/context-inputs.json"
(cd koi_printer_connection && flutter test --no-pub --concurrency=1 -r expanded "../$F/community_contract_test.dart" "../$F/context_contract_test.dart" test/koi_network_adapter_test.dart test/router_error_regression_test.dart test/sgd_reply_contract_test.dart test/protocol_loopback_test.dart)
(cd koi_printer_command && dart test -r expanded "../$F/aztec_contract_test.dart")
(cd koi_printer && flutter test --no-pub --concurrency=1 -r expanded test/*preview*test.dart test/tspl_counter_preflight_test.dart test/zpl_label_preparation_test.dart)
python3 -B -m unittest tool.test_protocol_conformance tool.test_second
(cd koi_printer_command && dart test --concurrency=1 -r expanded test/*zpl*test.dart test/native_commands_test.dart test/native_reply_contract_test.dart)
(cd koi_printer_command && dart test test/escpos_vendor_regression_test.dart test/native_commands_test.dart --concurrency=1 -r expanded)
python3 -B tool/verify_stability.py snapshot "$V/final.json"
python3 -B tool/run_quality.py --offline --output "$V/gate-03"
dart "$F/arguments.dart" > "$V/arguments.tsv"
dart "$F/field_inventory.dart" > "$V/fields.jsonl"
python3 -B "$F/audit.py" "$V/gate-03" "$V/arguments.tsv"
python3 -B "$F/sgd_audit.py" "$V/gate-03"
python3 -B "$F/reply_proof.py" "$V/gate-03"
python3 -B "$F/more.py" "$V" additional
python3 -B "$F/fields.py" "$V"
python3 -B "$F/choices.py" "$V" extras
python3 -B tool/verify_stability.py check "$V/final.json"
~~~

字段清单和补证脚本会重新生成同目录的 TSV。原[端点反查](other-limits.md)及[缺口清单](bounds-open.tsv)保留的是触发最后两处 Epson 修复时的快照。后续重建须按新范围重新审核，不能原样套用旧统计。
