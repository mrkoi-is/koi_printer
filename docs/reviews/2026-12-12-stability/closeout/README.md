# 第一阶段工程收尾

本阶段只修改本地回环压测和离线校验。原长测沿用[已采纳的 6 小时 56 分钟](../evidence/accepted-window.json)，不追加其他批次的时长。真机验收另排，Windows 不在本轮范围内。

## 最终验收通过

2026-12-13 洛杉矶时间 06:09:07 至 06:39:07，单进程连续运行 30 分钟。Dart 格式和静态分析通过，16 项校验器自测通过，[试跑](pilot.summary.json)核对 52 单。[最终短测](short.summary.json)记录如下。

| 检查 | 实测结果 |
| --- | --- |
| 作业与回执 | 900 次提交、900 次完整 TCP 输出、900 次按原 ID 查单与 SQLite 逐笔一致 |
| 心跳 | 181 次，最大间隔 10.004 秒。第 5 单后注入一次 EBADF，第 10 单后恢复，180 个有效描述符样本 |
| 发单至查单完成 | P95 为 5.186 毫秒，最大 22.113 毫秒 |
| 收尾 | 待处理、取消、残余 TCP 连接均为零，压测和离线校验均返回 0 |

## 复现与修复

[第七次中断](../evidence/interrupted-07.json)发生在 macOS 枚举文件描述符时。运行 [repro.dart](repro.dart)，一个 isolate 循环开关本地套接字和文件，另一个连续枚举 /dev/fd。6 秒内成功 63,103 次，捕获 9,431 次文件系统异常，[首次异常](repro.log)为 /dev/fd/9 的 EBADF。编号随进程变化。此实验复现了同类竞态，不能据此确定历史进程关闭了哪个连接。

- [压测入口](../../../../koi_printer/tool/stability.dart)增加 short 模式。原 pilot 和 soak 持续时间不变。
- [连续负载](../../../../koi_printer/tool/stability/workloads.dart)只在文件描述符采样处捕获 FileSystemException。该心跳保留 UTC、作业计数与其他指标，fds 为 null，sampleError 记录指标、错误码、原因和注入标记。系统没有提供错误码时标为 filesystem。
- [回环接收端](../../../../koi_printer/tool/stability/loopback.dart)在关闭连接后、正常返回路径上检查未认领输出。首次人为制造查单错配时，清理阶段报错遮住了原始异常。调整检查顺序后保留原始失败原因，成功路径仍须通过全部输出检查。
- [离线校验器](../../../../tool/verify_stability.py)按心跳独立重算结果。采样全部有效为 complete。孤立缺失且下次恢复为 recovered。连续两次缺失或最后一次仍缺失为 incomplete，即使后续恢复也不消除连续缺失记录。压测和校验均以退出码 2 表示资源验证不完整。缺失值不参与最小值和最大值计算。发单、查单、输出和 SQLite 对账仍须全部成功。
- [校验器自测](../../../../tool/test_verify_stability.py)新增四项，覆盖注入、恢复、缺失、错误数据和持续失败。另在首轮试跑日志副本上构造[六个反例](offline.json)，持续缺失及尾部缺失返回 2，伪造通过、回执字节数错误、隐藏异常和混入失败事件均返回 1。

在独立的 10 秒工具副本中做了[三项故障测试](controls.json)。把采样路径指向不存在的目录，两个心跳均记录错误码 2，五单完成且未决为零，进程返回 2。分别篡改查单返回的字节数和在发送处抛出套接字异常，进程均记录 fail 并返回 255，可分别定位到 steady-0 查单不一致和发送错误。故障测试不计入正式负载。

## 版本与复跑

对比[此前长测清单](../evidence/sources-soak.json)和[本次清单](sources.json)，570 项中仅上述五个文件变化。SDK、应用和依赖均未改动。原[软件验收清单](../evidence/sources.json)、长测清单、[早期时间线](../evidence/earlier-timeline)和[后续时间线](../evidence/timeline)均与本地批次一致。七次中断的逐单日志和数据库 SHA-256 均匹配原摘要。原始数据保留在 build/quality/stability-1212/，本次数据在 build/quality/closeout-1213/。其中 final/ 为修正异常遮盖后的独立批次，根目录的首次短测仅供排查。

在仓库根目录运行以下命令。复现实验依赖 macOS，触发次数会变化。short 使用 12 个 WebSocket 客户端和一个本地 TCP 接收端，按两秒间隔提交，10 秒一次心跳。仅在第 5 单后注入一次 EBADF。

```sh
set -eo pipefail
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
C=docs/reviews/2026-12-12-stability/closeout
D="$PWD/build/quality/closeout-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$D"
dart "$C/repro.dart"
python3 -B tool/verify_stability.py check "$C/sources.json"
(cd koi_printer && dart analyze --fatal-infos tool/stability.dart tool/stability)
(cd koi_printer && dart run tool/stability.dart pilot "$D/pilot")
python3 -B -m unittest tool.test_verify_stability
python3 -B tool/verify_stability.py summarize "$D/pilot/events.jsonl" > "$D/pilot.summary.json"
(cd koi_printer && dart build cli -t tool/stability.dart -o "$D/aot")
caffeinate -i "$D/aot/bundle/bin/stability" short "$D/short" 2>&1 | cat > "$D/short.log"
python3 -B tool/verify_stability.py summarize "$D/short/events.jsonl" > "$D/short.summary.json"
python3 -B tool/verify_stability.py check "$C/sources.json"
```
