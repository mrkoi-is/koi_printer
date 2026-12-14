# 软件验证与复跑记录

> 这里保留第一批的历史数据和当时尚缺的证据。当前进度、已修复项和剩余缺口见[第二批验收记录](../second/README.md)。

[专项结论](../README.md) · [手册定位映射](manual-map.tsv) · [样本结果](sample-results.tsv) · [无参数命令字节](literals.tsv)

## 本轮结果

2026-12-13 洛杉矶时间，四包、示例以及浏览器和移动端程序均在同一份应用源码上执行。[28 项检查](checks.tsv)退出码均为零。测试事件逐文件核对，共 [126 个测试文件](suites.tsv)，1,676 项通过，无跳过和丢失。另有 8 项符合性校验程序测试、10 项覆盖率检查程序测试和 16 项稳定性检查程序测试，单列统计。运行环境为 Flutter 3.50.1、Dart 3.14、Node 22.18、Xcode 27.2。

| 范围 | 测试文件 | 通过 | 可执行行命中 | 行覆盖率 |
| --- | ---: | ---: | ---: | ---: |
| 命令 | 44 | 747 | 11,260 / 11,272 | 99.89% |
| 连接 | 18 | 198 | 1,740 / 1,815 | 95.87% |
| SDK | 32 | 446 | 3,160 / 3,369 | 93.80% |
| 编辑器 | 28 | 253 | 3,093 / 3,271 | 94.56% |
| SDK 示例 | 4 | 32 | 未采集 | — |

命令包另采集代码分支，3,777 / 3,794 命中（99.55%）。这些数据仅说明执行了哪些代码。完整手册语法分支数和上层语义等价仍需独立确认。

- macOS 运行恢复测试 3 笔、短时负载测试 52 笔。短时负载含并发、重试、重连、历史查询和 30 秒连续运行，结束时无待处理回执或残留 TCP 客户端。该工作负载主动注入首单延迟，不用于判断 P95。未把上轮 6 小时 56 分计入本次。
- [Android 15 API 35 和 iOS 26.5](mobile.tsv) 各启动 4 个进程，分别在已传输、已受理未提交和传输中强制终止应用。恢复后查单与重放分别得到已传输、未知、未知，原始输出笔数为 1、0、1。各增加三笔新作业，每端核对 5 次提交及 5 份完整 TCP 数据。未知结果不会自动重打。模拟器连接本机接收端。
- [Web 的 11 项断言](web.tsv)由原脚本在 Chromium 149.0.7827.55 上复跑通过，捕获 2 帧打印、8 帧查单、0 帧取消，外部请求和浏览器异常均为零。输入时序仍有间歇性失败，见文末批次说明。
- [运行产物摘要](runs.tsv)记录原始日志和 JSON 的位置及哈希。主快照 605 个输入，质量检查 401 个，移动端各 300 个。两个移动端的输入完全相同，与质量检查交集为 235 个。四份清单合并后逐文件重算 [611 个 SHA-256](inputs.sha256)，重复路径无差异。可在仓库根目录执行 `shasum -a 256 -c docs/reviews/protocol-conformance/verification/inputs.sha256`。补充脚本和本报告独立复核，不在应用快照中。

## 从原生表单反查证据

[反查表](form-index.tsv)使用[汇总脚本](form_index.py)核对本批锁文件、样本、实际观测和逐表单数量。1,507 个表单中有 1,041 个直接映射到核对清单，158 个由额外样本补上定位，1 个为 SDK 的 ASCII 文字别名，307 个仅按名称推断上级命令。名称推断只用于安排复核。

下表只计算独立 Python 样本和本目录五个核心 Dart 脚本涉及的表单，按协议及 ID 去重。个别样本只测试格式、组合推导或错误拒绝。零样本表示这些脚本未命中，仍须检查包内用例。表单上有一条断言无法证明其全部参数、状态或上层等价性。

| 语言 | 原生表单 | 至少一条脚本样本 | 脚本尚未命中 | 补充样本及复核记录 |
| --- | ---: | ---: | ---: | --- |
| ESC/POS | 295 | 58 | 237 | [61 条观测](escpos_extra.tsv) · [程序](escpos_extra.dart) · [21 组分支](escpos-branches.tsv) |
| TSPL | 430 | 53 | 377 | [12 条观测](tspl_extra.tsv) · [程序](tspl_extra.dart) · [88 组分支](tspl-branches.tsv) |
| CPCL | 514 | 164 | 350 | [125 条观测](cpcl_extra.tsv) · [程序](cpcl_extra.dart) · [25 组分支](cpcl-branches.tsv) |
| ZPL II | 268 | 86 | 182 | [63 条观测](zpl_extra.tsv) · [程序](zpl_extra.dart) · [252 组分支](zpl-branches.tsv) |
| 合计 | 1,507 | 361 | 1,146 | 261 条补充观测与 102 条无参数样本分开归档 |

分支表按协议独立组织。只给出文件名的定位在四包的 test 目录中按文件名搜索，vectors.py 位于 tool/conformance。ZPL 台账中有 111 个命令尚需细分，新增字节样本可作为细分时的依据。表格中未列全的项目仍按待核处理。SGD [独立状态与请求样本](sgd_replies.tsv)由[单独的程序](sgd_replies.dart)生成，不计入四协议表单统计。

## 如何读取证据

本轮核对按版本、手册页或表行、原生表单、功能分支和实际样本分层。TSV 可直接作为文本查阅。索引中的组合命令可能映射到多个表单，也有多个索引位置共享一个表单的情形。映射表只统计同名绑定对应的 Python 独立样本。零表示该绑定没有匹配这组样本。单独的无参数命令、各包测试和 SGD 在各自的记录中计数。

| 步骤 | 可复核产物 | 未通过时的处理 |
| --- | --- | --- |
| 1. 厂商基准 | [版本与哈希](../manuals.json)、[表单差异](../catalog-delta.json)、[970 项映射](manual-map.tsv) | 目录增减、正文冲突、机型及固件条件未解，保留原条目和待核实原因 |
| 2. 独立验证 | [断言摘要](../evidence-lock.json)、[负例](../../../../tool/test_protocol_conformance.py)、[逐表单结果](sample-results.tsv) | 参数、字节、状态或 ID 不符时保留输入和输出，失败批次没有成功标志 |
| 3. 原生与连接 | [无参数命令核验程序](literals.dart)、[校验输出](literals.tsv)、[四协议回环](../../../../koi_printer_connection/test/protocol_loopback_test.dart) | 按语言、会话和请求单列，字节、解码、拆包与延迟分别判断 |
| 4. SGD | [独立复核](../sgd.md)、[逐变量操作表](../sgd-operations.json) | 双入口分别核对，四项冲突未消除，39 项歧义需复核 |
| 5. SDK 与模板 | [旧模板和实际作业](../../../../koi_printer_editor/test/device_free_entry_points_test.dart) | 保留旧输出，未通过预检的任务不得发送 |
| 6. 编辑器 | [保存与重开](../../../../koi_printer_editor/test/protocol_form_roundtrip_test.dart)、[模拟隔离](../../../../koi_printer_editor/test/tspl_counter_workflow_test.dart) | 控件值、保存结果、重开状态和输出逐层检查 |
| 7. 高精度预览 | [图像反解](../../../../koi_printer/test/preview_decode_contract_test.dart)、[设备操作](../../../../koi_printer/test/device_action_preview_test.dart) | 纸面布局、原始字节和物理设备效果分开核验 |
| 8. 软件回归 | [检查入口](../../../../tool/run_quality.py)、[测试事件完整性](../../../../tool/conformance/test_events.py) | 结果与源码快照绑定，失败记录、旧版记录和通过记录分开保存 |

## 修复前的最小反例

以下为修复前实测摘要。[失败日志摘录](before.txt)保留各原始文件的 SHA-256。原始日志在本地 `build/quality/conformance/` 下，表中以相对路径标识。代码或样本变动后须重跑相关测试。

| 复现输入 | 修复前的观测 | 修复和复验 |
| --- | --- | --- |
| ESC/POS 结构化 `{A1Z` | `esc-red.log` 返回无效 | [统一 Code 128 解析和预览](../escpos-code128.md) |
| TSPL 标签 `@1` | `tspl/before.log` 始终写入带双引号文字 | [新增显式表达式](../tspl.md)，旧调用继续输出字面量 |
| CPCL `ML` 加可选排版参数 | `cpcl-red.log` 报需要 7 个参数 | [增加末参](../cpcl.md)，旧调用省略时保留同一行格式 |
| ZPL `^BCN,,N,N,N,A` 和 `^PR4` | `zpl/defaults-red.log` 分别拒绝空条高和单参数速度 | [条高、速度、参数省略与预览](../zpl.md) |
| SGD `setvar file.dir` | `sgd/red-file.log` 返回空响应声明 | [修正为等待响应窗口](../sgd.md)，两个入口分别比对 |

复审还发现并修正了以下问题。

- 编辑器从 Code 128 C 切换为 Code 93 后错误地保留隐藏的 `{C`。回归直接断言 `GS k` 的码制、长度和数据。撤销编辑仍可恢复原字符集。
- 撤销创建标签后 TSPL 模拟值曾残留在新标签中。切换文档类型、语言、机型或重新载入时均清空模拟值。
- 对 12 次、75 ms 的蜂鸣，实际输出按 ESC B 取 9 次、每次 100 ms。预览已显示量化后的值和调整提示。
- 阈值与默认条高曾允许显示无法解析的粘贴文本，同时保留上一次有效的模型值。现在拒绝整次非法粘贴，相关工作流校验界面数字与实际字节。CPCL 编辑器提示自定义 TSPL 间隙不会作为传感器配置发送。
- 复用输出目录时，失败的第二次运行曾可能留下上一轮成功标志。现在先清除标志，完成核验后再原子写入。反例还覆盖重复、跳过、空断言、无效输入和手册缺项。

## 复跑命令

使用项目根目录和新输出目录。厂商文件重新提取见[基准说明](../README.md)。本地模拟按顺序运行，不占用真实打印机。

```sh
set -e
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
D="$PWD/build/quality/verify-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$D"
python3 -B tool/verify_stability.py snapshot "$D/sources.json"
python3 -B tool/run_quality.py --offline --output "$D/gate"
V=docs/reviews/protocol-conformance/verification
dart analyze --fatal-infos "$V"
for name in literals escpos_extra tspl_extra cpcl_extra zpl_extra sgd_replies; do
  dart "$V/$name.dart" > "$D/$name.tsv"
  diff -u "$V/$name.tsv" "$D/$name.tsv"
done
python3 -B "$V/form_index.py" "$D/gate/protocol" > "$D/form-index.tsv"
diff -u "$V/form-index.tsv" "$D/form-index.tsv"
for mode in recovery pilot; do
  (cd koi_printer && dart run tool/stability.dart "$mode" "$D/$mode")
  python3 -B tool/verify_stability.py summarize "$D/$mode/events.jsonl" > "$D/$mode.summary.json"
done
npm ci --prefix tool/web_stability --offline --ignore-scripts --no-audit --no-fund
node tool/web_stability/run.cjs "$D/web"
python3 -B tool/mobile_stability/run.py ios "$D/ios"
python3 -B docs/reviews/protocol-conformance/verification/android_small.py "$D/android"
python3 -B tool/verify_stability.py check "$D/sources.json"
```

本次通过的 Web 批次设置了 `CHROMIUM_EXECUTABLE_PATH`，指向本机已缓存的 Chromium 149 可执行文件。环境准备参见 [Web](../../../../tool/web_stability/README.md) 和 [移动端](../../../../tool/mobile_stability/README.md)。移动端已缓存的 SQLite 制品可通过 `KOI_MOBILE_SQLITE_CACHE` 复用。Android 的 [复跑入口](android_small.py) 只为本轮创建的临时虚拟机配置 4 GB 数据分区，沿用原构建与断言。标准分区空间足够时也可执行 `python3 -B tool/mobile_stability/run.py android "$D/android"`。

## 批次边界

- `gate-01` 运行期间加入新的 ZPL 速度测试，检查器发现此次运行缺少该文件的结果并拒绝验收。
- `gate-02` 期间修正输入框非法粘贴和诊断定位，该批仅用于定位问题。最终计数取同一快照上重新运行的 `gate-03`。
- 早期 Android 和 iOS 批次仅用于调试。最终 Android 初次启动因默认数据分区需 12 GB 而可用空间约 10 GB 失败。保留该次模拟器日志，改用小分区独立复跑。没有清理用户设备或覆盖历史数据。
- iOS 初次运行卡在应用启动命令，45 秒内未完成，尚未进入作业断言。保留失败日志，重新构建后使用原验证程序通过。最终移动端证据取自 `mobile-03/android-small` 和 `mobile-03/ios-retry`。
- Web 默认浏览器缓存缺失。指定本机浏览器后，两次在重开窗口后显示无效地址，未建立握手，零发送。增加焦点观测和等待的诊断运行通过。原脚本在相同 Web 构建上重跑通过，以 `web-03-retry` 为最终成功批次。仍需排查快速输入时 Flutter 控制器和无障碍输入框的同步，现有证据无法判定发生在自动化驱动还是产品端。
