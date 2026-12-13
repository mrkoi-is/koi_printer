# Web 打样窗口回归

脚本在同一个 Chromium 配置、同源页面内操作已编译的 Flutter 示例。它通过页面上的“真机打样”按钮、输入框和确认按钮发起操作。只读取浏览器本地存储，不预填作业或修改请求。HTTP 静态服务和可控 WebSocket 接收端共用一个随机的 IPv4 回环端口。外部资源请求会被拦截并使测试失败。

## 运行

使用项目锁定的 Flutter、Node.js 22 或更高版本、Playwright 和本机 Chromium。以下命令在仓库根目录执行，要求依赖已缓存在本机。全量回归刚生成 Web 包时可省略构建步骤。

```sh
(
  cd koi_printer_editor &&
  ../.fvm/flutter_sdk/bin/flutter build web --no-pub --no-web-resources-cdn --target example/lib/main.dart
)
npm ci --prefix tool/web_stability --offline --ignore-scripts --no-audit --no-fund
node tool/web_stability/run.cjs "build/quality/$(date +%Y%m%d-%H%M%S)/web"
```

结果目录必须不存在。若已有独立的 Node 依赖目录，可设置 `NODE_PATH` 指向相同版本的 `node_modules` 并跳过安装。Playwright 默认启动与安装版本匹配的缓存浏览器，使用另一个本机 Chromium 时将 `CHROMIUM_EXECUTABLE_PATH` 设为浏览器可执行文件的绝对路径。

## 验证范围

- 在发送前关闭窗口，并在 WebSocket 握手被阻塞时再次关闭。恢复握手后核对零帧和零待查记录。
- 首次发送后不返回 ACK。关闭窗口、换标签页、重新加载页面，检查原请求 ID、原主机限制、查单未命中和缺失关键字段的成功回执。两个标签同时查单时，先绑定的接收端身份必须保留。
- 第二次发送后先回 ACK，再关窗重开。验证错误接收端、断开连接和已有部分进度的未知结果均保留原单，人工确认后不新增发送。
- 在另一标签页持有 Web Lock，检查发送确实等待该锁。另用一个在启动前屏蔽 `navigator.locks` 的标签页模拟不支持该接口的环境，验证提交前重读缓存。缺少 Web Locks 时可阻止使用过期缓存的顺序提交，无法保证不同标签在同一时刻写入时互斥。

退出码为零表示所有断言通过。预期两个不同的请求 ID 各发一帧 `print`，合计八帧 `status`，零帧 `cancel`。`events.jsonl` 按连接记录握手、收发帧、关窗、界面语义和待查状态。`summary.json` 包含浏览器版本、依赖版本、脚本与 Web 产物摘要及结果。PNG 用于复核离线中文显示。

本用例核对浏览器向接收端提交的请求数。WebSocket 夹具返回受控回执，实际队列入队和 TCP 输出须由 SDK 的独立回环测试计数。
