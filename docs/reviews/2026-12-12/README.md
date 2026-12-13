# Koi Printer 整改与回归记录

本轮以 `35d3926` 和开始实施时工作树中的未提交文件为起点。旧版本在单独副本中通过原有 1,397 项测试。针对审查结果新增断言后，六个问题均在修复前复现。

## 六个缺陷的复现与验收

| 场景 | 旧实现的可观察结果 | 修复后的断言 |
| --- | --- | --- |
| [等待偏好写入时关闭窗口](../../../koi_printer_editor/test/remote_print_dialog_test.dart) | 关窗仍产生一个打印请求 | 恢复保存或握手后发送零次。请求已交给 WebSocket 时关窗不会取消，重开仅查询原 ID。 |
| [等待过程中切换机型](../../../koi_printer_editor/test/remote_print_dialog_test.dart) | 作业混用原模板和新机型 B | 模板、协议、机型 A 和中文栅格化设置都来自点击时刻。 |
| [端口绑定期间关闭接收器](../../../koi_printer/test/remote_server_lifecycle_test.dart) | 关闭完成后本机仍可连接 | 等待期间的重复关闭均完成，旧端口拒绝连接，可重新启动。 |
| [TCP 重连被拒绝](../../../koi_printer/test/service_session_contract_test.dart) | 连接仍就绪，机型却变成空值 | 保留原机型与二维码策略，使用原机型 ID 可提交。 |
| [TSPL 默认服务接收 CPCL 请求](../../../koi_printer/test/service_session_contract_test.dart) | 显式 CPCL 请求失败 | 本次生成 CPCL 字节，后续默认作业仍使用 TSPL。机型不支持或注入渲染器冲突时零写入。 |
| [80 mm 小票配 384 点打印头](../../../koi_printer_editor/test/device_free_entry_points_test.dart) | 预览没有显示 SDK 的超宽错误 | 预览、直打和远程入口报告相同位置和属性，直打和远程均零写入。 |

## 架构与集成

- [共享预检](../../../koi_printer/lib/src/service/koi_document_preflight.dart)负责快照、模板展开、有效协议、纸宽、标签 DPI 与逐页准备。队列保留会话、份数、裁切时机和传输控制。[四协议对照测试](../../../koi_printer_editor/test/device_free_entry_points_test.dart)比较同输入下的诊断和输出字节。
- [命令包](../../../koi_printer_command/lib/src/native/koi_native_reply.dart)从参数生成回复描述。[连接包](../../../koi_printer_connection/lib/src/transport/koi_native_reply_framing.dart)用该描述选择帧校验器，保留显式规则、原始字节和专用握手。验证覆盖 [CPCL 条件回复、ZPL 自定义语法、分片和超时](../../../koi_printer_connection/test/native_reply_framing_test.dart)及 [BLE 单次读取与通知](../../../koi_printer_connection/test/koi_ble_adapter_test.dart)。
- [SQLite 存储](../../../koi_printer/lib/src/service/koi_remote_file_receipt_store.dart)在独立 Dart isolate 内完成数据库操作。预留事务在提交队列前结束，更新时匹配请求 ID、内容指纹、预留时间和未决状态。终态默认保留 7 天，过期未决继续防重，不占近期 4,096 条名额。
- [示例回环](../../../koi_printer/example/test/print_workflow_test.dart)通过默认数据库入口发送请求，接单后在读取确认前断开，在原作业完成后重启并查单。接收端身份保持不变，适配器只写一次。另有 [ZPL 模板经 WebSocket 到 TCP](../../../koi_printer/example/test/zpl_proofing_test.dart) 的字节验证。
- 旧 JSON 只作为[基准测试输入](receipts/json_store.dart.txt)保留。SDK 不读取、导入或双写旧记录。传入已有 JSON 文件会报错并保留文件内容。新库查不到旧 ID 时需人工核对出纸。

## 复测方法

从工作区根目录使用仓库固定的 Flutter 3.50.1 和 Dart 3.14.0。质量脚本会重建覆盖率文件，每次使用新的输出目录。性能测试单独运行，避免与编译、覆盖率或模拟器启动重叠。

```bash
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
python3 tool/run_quality.py --repeat 3 --output build/quality/recheck
(cd koi_printer && dart run tool/receipt_process_test.dart)
python3 tool/benchmarks/receipts.py build/quality/receipt-recheck
```

[双进程验证](../../../koi_printer/tool/receipt_process_test.dart)让两个独立进程同时竞争同一文件中的同一请求 ID。必须恰好一次创建成功、另一次复用已有记录，两个进程退出后仍能按原接收端身份查到已过初始保留期的未决请求。

[基准脚本](../../../tool/benchmarks/receipts.py)核对冻结的 JSON 源码摘要，顺序运行新旧实现。每档额外放入 128 条近期活跃记录，每轮每项从同一份种子文件的独立副本开始。命中查询轮换历史和近期 ID，进度及终态写入改变实际内容并在重开后抽查。计时包含保存完成，排除准备数据和校验开销。

每项主操作先预热 8 次，再采样 100 次，取从小到大第 95 个读数。每档运行 3 轮，比较各自 3 个 P95 的中位数。只有 8,192 条历史未决记录下的三项分别达到至少 80% 降幅才通过。未命中、新建预留、打开已有库、双连接争用另行记录，每轮各 5 个样本，供排查使用。

## 实测结果

三轮各通过 1,432 项测试。格式、静态分析、覆盖率、SDK 示例和编辑器 Web 构建均通过。见[各项退出码与用时](checks.json)。

主机在第二轮编辑器测试期间重启。恢复时核验了 346 个文件摘要及 26 项已完成检查的退出码，随后整包重跑第二轮编辑器测试，按原命令完成剩余步骤。中断的部分结果未计入通过数。最后再次核验源码摘要。

| 模块 | 第一轮 | 第二轮 | 第三轮 | 最低行覆盖率 |
| --- | ---: | ---: | ---: | ---: |
| `koi_printer_command` | 635 | 635 | 635 | 99.98% |
| `koi_printer_connection` | 175 | 175 | 175 | 95.21% |
| `koi_printer` | 353 | 353 | 353 | 92.95% |
| `koi_printer_editor` | 237 | 237 | 237 | 93.78% |
| `sdk-example` | 32 | 32 | 32 | 单独运行测试 |

### 8,192 条历史未决记录和 128 条活跃记录

| 操作 | JSON P95（毫秒） | SQLite P95（毫秒） | 降幅 |
| --- | ---: | ---: | ---: |
| 查单命中 | 152.909 | 0.312 | 99.80% |
| 保存进度 | 223.257 | 1.308 | 99.41% |
| 保存终态 | 227.809 | 1.194 | 99.48% |

三项均达到 80% 目标，四档测量均无失败。数字表示同一台 Mac 上存储操作的耗时，不包含网络传输、排队和打印机出纸时间。

测试时本机还有其他构建任务，未能独占主机。为了检查负载波动是否改变结论，另将[整改前第一组 JSON 数据](receipts/initial-json.jsonl)中**最快一轮**的 P95 与最终 SQLite **最慢一轮**的 P95 比较。查单、保存进度、保存终态的降幅依次为 99.02%、97.99%、96.49%。初测只轮换近期查询 ID，最终对照同时轮换历史和近期 ID，这组额外比较只用于检查结论对波动的敏感性。

[测量环境与源码摘要](receipts/environment.json) · [全部档位及辅助操作](receipts/summary.json) · [JSON 原始样本](receipts/json.jsonl) · [SQLite 原始样本](receipts/sqlite.jsonl)

### 验证边界

macOS 上使用真实 SQLite、独立进程、本机 WebSocket 和 TCP 回环验证查单、去重和传输。双进程复测的结果为一次新建、一次复用，重新打开后预留仍在。

Android arm64 与 iOS 模拟器仅在临时最小应用中验证原生库打包。Android 使用本机 Build Tools 37.0.0 的 `aapt2`。iOS 构建使用了较早的存储快照，之后调整了保存方法的泛型标注和内存存储的终态保护。

移动设备上的加载和重开、Windows 跨进程并发、实体打印机出纸及固件响应尚未验证。
