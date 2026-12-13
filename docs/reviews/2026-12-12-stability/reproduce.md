# 跨平台软件验证复跑清单

在仓库根目录依次运行。使用项目锁定的 Flutter、Dart 和依赖版本，所有输出写入新目录。构建、模拟器、性能测量和连续运行串行执行，避免混入编译与模拟器启动带来的资源峰值。命令中的 `RUN` 在整个批次内保持不变。

## 准备和试跑

```sh
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
export RUN="$PWD/build/quality/stability-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$RUN"
flutter pub get --offline --enforce-lockfile
python3 tool/generate_coverage_loaders.py
python3 tool/generate_readme_compile_test.py
python3 tool/verify_stability.py snapshot "$RUN/sources.json"
(cd koi_printer && dart run tool/stability.dart pilot "$RUN/pilot")
python3 tool/verify_stability.py summarize "$RUN/pilot/events.jsonl"
```

试跑验证三个故意错误的样本、30 个作业、5 次并发重试、6 次断线重连、5 次服务启停、近期未决容量和 30 秒连续负载。连续段的第五笔作业额外阻塞 4.5 秒，检查随后两单按时发出。确认测试能识别漏单、重复输出、回执错配和发单中断，再做正式验收。正式负载禁用该延迟注入。

仅复验心跳采样、错误恢复与 30 分钟负载时，按[工程收尾复跑步骤](closeout/README.md)执行即可。

## 全量回归与平台验证

```sh
python3 tool/run_quality.py --repeat 3 --offline --output "$RUN/regression"
python3 tool/verify_stability.py check "$RUN/sources.json"
(cd koi_printer && dart run tool/receipt_process_test.dart)
(cd koi_printer && dart run tool/stability.dart recovery "$RUN/recovery")
python3 tool/verify_stability.py summarize "$RUN/recovery/events.jsonl"
```

浏览器回归使用上一步生成的编辑器产物。按[浏览器说明](../../../tool/web_stability/README.md)准备 Node 依赖与 Chromium。按[移动端说明](../../../tool/mobile_stability/README.md)准备本机模拟器和缓存。移动脚本使用临时工程副本，实际加载示例应用的接收页面和原生数据库。

```sh
node tool/web_stability/run.cjs "$RUN/web"
python3 -B tool/mobile_stability/run.py android "$RUN/android"
python3 -B tool/mobile_stability/run.py ios "$RUN/ios"
python3 tool/verify_stability.py check "$RUN/sources.json"
```

## 定量压力、存储性能与连续运行

```sh
(cd koi_printer && dart run tool/stability.dart stress "$RUN/stress")
python3 tool/verify_stability.py summarize "$RUN/stress/events.jsonl"
python3 tool/benchmarks/receipts.py "$RUN/receipts"
python3 tool/verify_stability.py check "$RUN/sources.json"
(cd koi_printer && dart build cli -t tool/stability.dart -o "$RUN/aot" --depfile="$RUN/stability.d")
(cd "$RUN/aot/bundle" && shasum -a 256 bin/* lib/* > "$RUN/aot.sha256")
"$RUN/aot/bundle/bin/stability" pilot "$RUN/aot-pilot"
python3 tool/verify_stability.py summarize "$RUN/aot-pilot/events.jsonl"
caffeinate -i "$RUN/aot/bundle/bin/stability" soak "$RUN/soak"
(cd "$RUN/aot/bundle" && shasum -a 256 -c "$RUN/aot.sha256")
python3 tool/verify_stability.py summarize "$RUN/soak/events.jsonl"
python3 tool/verify_stability.py check "$RUN/sources.json"
```

- **独立计数。** Dart 工具使用真实 WebSocket 接收端、SQLite、请求去重和 ZPL 渲染器。固定 ID 和故障顺序，无随机抽样。每批最多八个客户端，提交数在控制器调用 `submit` 时计数。测试适配器按提交顺序向一条本机 TCP 连接写入，模拟端按完整的 `^XA` 与 `^XZ` 格式解析唯一标记，同时校验单份指令和实收字节数。SDK 生产队列另由示例应用和队列回归覆盖。
- **二次校验。** 保留每组 `events.jsonl` 与同目录 SQLite 文件。`summarize` 以只读方式打开数据库，逐条核对实际响应、作业 ID、接收端和未决标记，并检查心跳间每五个 ID 的顺序和时间。可单独运行 `python3 -m unittest tool.test_verify_stability` 检查异常样本。
- **故障注入。** `recovery` 在真实数据库写入后、回包前终止测试子进程。独立的 TCP 接收端保持计数。重启后查单、原文重试、改份数冲突和新单接收分别断言。`stress` 另外覆盖首回复未读与最终回复未读时的断链。
- **存储测量。** 10 万条历史回执验证查单、防重与容量。性能测试单用冻结的 JSON 实现，同机先后采集各档样本。在 8,192 条历史未决加 128 条近期记录下，查单、进度和终态各自三轮 P95 的中位数均须降低至少 80%。
- **连续运行。** 在 macOS 上保持接电、开盖并留出完整 8 小时。预先打开 12 个 WebSocket 客户端，向同一接收端每 2 秒提交一单，每单取得终态后按原 ID 查单。每 10 秒记录心跳。每笔实际发单须落在自己的两秒窗口内，从发单到核对结束须在 20 秒内完成。发单不等待前单查完，不能漏发或事后补发。连续运行须有 14,400 个唯一 ID 和含起点的 2,881 条心跳。核对同一进程、同一数据库、单调时钟、真实时间跨度、响应分布、内存、连接和文件描述符。处理完最后一单后检查未决记录及资源释放。
- **结果保留。** 任何命令失败均保留首份日志。诊断环境或产品原因后，在新目录独立复验。出现休眠、接收器重启或负载中断时，重新连续运行 8 小时。仅更新说明文档不影响应用程序摘要。更改文档中的 Dart 示例后先重新生成示例编译测试，再检查版本。
