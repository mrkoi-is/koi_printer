# 移动端进程中断回归

从仓库根目录依次执行。每次选择新的结果路径。两条命令分别构建示例应用并创建一次性虚拟设备，全程使用本机回环地址。无需连接实体设备。

```sh
python3 -B tool/mobile_stability/run.py android build/quality/mobile-run-01/android
python3 -B tool/mobile_stability/run.py ios build/quality/mobile-run-01/ios
```

需要 Apple Silicon macOS、项目 FVM、已缓存的锁文件依赖、Node 22.13+、Python 3。Android 使用 ANDROID_HOME、JDK 17、已缓存的 Gradle、Build Tools 37.0.0、API 35 Google APIs arm64-v8a 镜像。iOS 使用 Xcode 的 iOS 26.5 模拟器运行时。确保本机回环端口 39736 空闲。脚本在临时副本构建，不改工作区原生工程。Android 使用单 worker，iOS 使用单个 Xcode 构建任务。模拟器每轮只安装一次应用，退出后清理脚本新建的虚拟设备。

Flutter 的 sqlite3 构建钩子在新工作区中按需下载目标架构的原生库。可用环境变量 `KOI_MOBILE_SQLITE_CACHE` 指向现有钩子构建缓存目录，包含 `download-*/libsqlite3.*`。默认查找本次输出目录的同级 `.native-cache`。钩子会校验锁定版本提供的完整 SHA-256，已放入临时构建目录的候选制品摘要见 `cached-inputs.sha256`。

## 验证方式

- 使用示例工程测试入口 `koi_printer/example/tool/mobile_receiver.dart`，挂载真实的 `KoiRemoteReceiverScreen`，调用界面的标签、ZPL 和启动接收控件回调。绑定与启动由测试入口编排，未覆盖手工点击或完整设置导航。
- 各进程从 `openReceiverReceiptStore()` 打开默认应用支持目录数据库。包装器在真实 SQLite 操作完成后阻塞当前 Future，宿主确认检查点后中断进程。依次在已存终态未回包、预留成功未提交、已存传输进度未存终态三个时点注入故障。
- 进度场景采用单页短报文。TCP 模拟端可已收全一单，进度回执中的字节数仍以实际保存值为准。仅预留时应零提交、零输出。其余两类应各一次提交、一次完整输出。
- 模拟端按连接拼接 TCP 字节，按完整 ZPL 格式和唯一标记计数。提交计数在示例管理器 `submit` 边界采集。逐次比对宿主读取的进程 PID、接收端身份、SQLite 行和首个原 ID 查单响应，再验证同内容重放、改份数冲突和接收新单。模拟端只能证明软件输出。
- `sources.json` 和 `binary.json` 保存源码与原生库摘要。`events.jsonl` 记录请求、提交、数据库提交点、WebSocket 响应和故障。`after-*.sqlite3` 为停进程后复制的库，`job-*.zpl` 为完整作业原文。`result.json` 在全部断言完成后生成。构建与运行日志保留各命令和退出码。
