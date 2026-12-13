# Web 编辑器打样回归

本轮使用编辑器 0.3.0 的 Flutter Web 示例，在同一 Chromium 配置、同一页面来源操作打样窗口。浏览器访问本机静态服务，由独立 WebSocket 夹具控制握手、回执、异常断线和接收端身份。脚本读取实际浏览器存储，逐帧核对请求类型、原 ID 和接收端身份。这里的提交次数按接收端收到的 `print` 帧计，SDK 队列入队及完整 TCP 作业数由独立回环用例验证。

## 复现与整改

以下路径以 `build/quality/stability-1212/web/` 为根目录。首次复现使用原有 Web 包，`inspect/baseline-sha256.txt` 保留应用脚本、关键源码和依赖摘要。

| 编号 | 级别 | 复现条件及实际影响 | 处理位置与复验标准 | 修复前证据 |
| --- | --- | --- | --- | --- |
| WEB-01 | P1 | 禁用外网后打开打样窗口。Inter 和 Noto 加载失败，中文按钮、说明及状态显示为方框。 | `example/lib/main.dart` 明暗主题回退到随 SDK 打包的 SarasaMono，`lib/widgets/center_canvas.dart` 改用内置循环图标。离线截图能读出中文，外部资源请求为零。 | `inspect/offline-dialog.png` |
| WEB-02 | P1 | 两个标签预先打开同一打样窗口。A 提交并关闭后，B 按缓存的空记录再次发送。夹具收到相同模板的两个请求，B 的 ID 覆盖了 A。 | `lib/services/remote_print_history.dart` 在同源 Web Lock 内重读 SharedPreferences，再比较和写入。B 应切换到查询 A，不新增 `print`。 | `inspect/stale-tab.json` |
| WEB-03 | P1 | 无首个 ACK 时按原 ID 查单。仅回复原 ID 和 `transferred` 即显示已传输 `null bytes`，并清除待查 ID。 | `lib/services/remote_print_client.dart` 在分发回执前验证 v1 版本、身份、传输计数、状态、阶段、确认级别及原单记录。缺失关键证据时保留原单。 | `inspect/malformed-receipt.json` |
| WEB-04 | P1 | 两个标签同时查询未绑定身份的原单。A 先收到 receiver-A 的 ACK 并停止查单，B 随后收到 receiver-B 的成功回执，仍显示已传输并解除了限制。 | `remote_print_history.dart` 在绑定时比较已记录的身份，`lib/widgets/remote_print_dialog.dart` 在清单前处理绑定错误。B 必须拒绝终态并保留 A 的身份。 | `run4/events.jsonl`、`run4/failure-1.png` |

`build1.log` 记录第一轮构建。首轮脚本 `run1/summary.json` 中 9 项通过，两个 ID 共两次发送、七次查单、零次取消。追加并发查单后，`run2`、`run3` 分别遇到 Flutter 输入框切换焦点导致地址未更新、地址为空，均为夹具超时。改用真实键盘输入并等待值生效后，`run4` 复现 WEB-04。上述记录只供追溯故障。

## 整改后复验

第二次构建使用 `--no-wasm-dry-run`，日志见 `build2.log`。在 2026-12-12 08:52 太平洋时间运行 [Chromium 脚本](../../../tool/web_stability/run.cjs)，退出码 0，**11 项断言组通过**。11 个 WebSocket 连接均已关闭，未出现页面异常或外部资源请求。该次记录供整改复验，最终验收需对全量回归生成的包另跑一轮。

| Web 场景 | 预期与实测 | 证据位置 |
| --- | --- | --- |
| 发送前关窗、阻塞 HTTP 升级后关窗 | 恢复握手后接收端零帧，浏览器没有待查记录 | `run5/events.jsonl` 的 `closed-before-send` |
| 首个 ACK 缺失、另一标签持有过期缓存 | 原 ID 留存，第二标签切换为查询，未发第二个作业 | `stale-tab-rejected`、`run5/stale-tab.png` |
| 更改原主机、原单未命中、残缺成功回执 | 非原主机未连接，未命中未绑定身份，残缺回执未清单 | `rejected-other-host`、`run5/unknown.png`、`run5/malformed.png` |
| 两标签并发查单、停止查单、重试 | 拒绝后来返回的 receiver-B，仍保留 receiver-A。原接收端确认已传输 137 字节后清单 | `stopped-lookup`、`stale-receiver`、`confirmed` |
| 收到首个 ACK 后关窗、重载页面 | 零取消，重新查询携带原 ID 与身份。另一接收端的成功回复未解除限制 | `detached-after-ack`、`run5/wrong-receiver.png` |
| 查单断线、未知结果、人工核对 | 断线及已传 31 字节的未知回执均保留原单。人工核对后未发新增打印 | `connection-lost`、`interrupted-transfer`、`manually-confirmed` |
| 离线中文、缺少 Web Locks | 打样窗口汉字可读，页面未发起外部资源请求。旧标签重新读到待查记录 | `run5/dialog.png`、`no-web-locks`、`run5/summary.json` |

表内单独列出的快照名可在 `run5/events.jsonl` 按 `name` 检索。接收端逐帧日志中，`proof_340639e324b227fbc363302ce6b7ac01` 收到一次打印、五次查单，`proof_7fa798b87afaa31873a95d71ad3f7137` 收到一次打印、三次查单。两单合计两帧 `print`、八帧 `status`、零帧 `cancel`。源码、依赖、脚本和 Web 包摘要见 `run5/verified-sha256.txt`。

另在 `koi_printer_editor` 运行下列组件测试，37 项通过，含 11 种异常回执、并发身份绑定反例及四协议离线一致性用例。测试、静态分析退出码均为 0，分别见 `test-remote.log` 和 `analyze.log`。

```sh
../.fvm/flutter_sdk/bin/flutter test --no-pub --concurrency=1 --reporter=expanded \
  test/remote_print_client_test.dart test/remote_print_dialog_test.dart test/device_free_entry_points_test.dart
../.fvm/flutter_sdk/bin/dart analyze --fatal-infos \
  lib/services/remote_print_{client,history,lock,lock_web}.dart \
  lib/widgets/{center_canvas,remote_print_dialog}.dart test/remote_print_{client,dialog}_test.dart
```

## 重跑

在仓库根目录使用锁定的 Flutter 3.50.1、Node.js 22.18.0、Playwright 1.65.1、Express 5.3.0、ws 8.23.0。首次运行使用 Chromium Headless Shell 149.0.7827.55。全量质量脚本已生成最终 Web 包时直接复用该包。单独构建可执行以下命令。

```sh
(
  cd koi_printer_editor &&
  ../.fvm/flutter_sdk/bin/flutter build web --no-pub --no-web-resources-cdn --target example/lib/main.dart
)
```

使用本机已有的 Chromium 缓存和 [锁定的浏览器工具依赖](../../../tool/web_stability/package-lock.json)。命令中的输出路径必须尚不存在。

```sh
npm ci --prefix tool/web_stability --offline --ignore-scripts --no-audit --no-fund
export CHROMIUM_EXECUTABLE_PATH="$HOME/Library/Caches/ms-playwright/chromium_headless_shell-1228/chrome-headless-shell-mac-arm64/chrome-headless-shell"
node tool/web_stability/run.cjs "build/quality/$(date +%Y%m%d-%H%M%S)/web"
```

使用已安装依赖时可跳过安装，设置 `NODE_PATH="$PWD/build/quality/stability-1212/web/node/node_modules"` 并导出。其他机器可用已缓存的 Playwright 默认 Chromium，或设置实际可执行文件路径。详见[脚本说明](../../../tool/web_stability/README.md)。

## 互斥与证据边界

- 安全上下文下的同源 Web Locks 在浏览器内协调标签页。测试用另一标签持锁，确认发送会排队，释放前夹具收不到帧。JS 专用桥 `remote_print_lock_web.dart` 由浏览器直接执行，VM 覆盖率清单精确标注该文件，门槛未变。原生目标保留 Dart 进程内队列。
- 局域网普通 HTTP 或旧浏览器可能没有 Web Locks。脚本另开标签屏蔽该 API，验证已有待查记录仍能挡住使用旧缓存的下一次发送。缺少该 API 时，不同标签同一时刻的读写无法保证互斥。此环境建议使用单一打样标签页。
- 跨标签协调限同一浏览器存储分区和页面来源。更换来源、清空存储、无痕窗口或不同设备之间不会共享本地 ID。独立浏览器输出不能证明实体出纸。
