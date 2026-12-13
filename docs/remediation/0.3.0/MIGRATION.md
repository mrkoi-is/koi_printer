# 0.3.0 API 与数据迁移

本轮为本地实现与验收，不代表已发布到 pub.dev。四个包及仓库内部依赖统一为 0.3.0。开发与 CI 采用 Flutter 3.50.1 和 Dart 3.14.0。使用预览或编辑器的宿主请直接声明 `material_ui: ^1.11.1`，使用 `package:material_ui/material_ui.dart` 提供的主题和控件。

## 新打印入口

使用 `KoiPrintRequest(documents: [...], data: {...}, options: KoiPrintOptions(...))`，交给 `KoiPrinterService.submit` 或 `KoiPrinterManager.submit`。`data` 统一为 `Map<String, dynamic>`。份数只在 `options.copies` 指定。低层标签 PRINT 中的份数会在 SDK 入口规范为 1；直接使用 command 包时仍可自行使用协议 PRINT 数量。

旧的 `print`、`printTicket`、`printLabel` 和队列 `enqueue` 作为委托入口保留，内部使用同一预检和队列。不要叠加调用方份数循环与标签 PRINT 份数。

- 入队前先展开、解析配置并编译全部文档；任何文档无效都不会发送第一份。
- 排队内容、图片和目标会话被冻结。切换设备会取消旧目标作业，不会将其余字节发给新设备。
- `KoiPrintSuccess.status == 'transferred'` 只表示底层写入完成。`KoiPrintFailure.status` 为 `failed` 或 `cancelled`。
- 使用 `jobId`、`bytesSent`、`diagnostics`、`mayHavePrinted` 判断结果；写入后失败不得自动重放整个作业。`bytesSent` 仅计已完成底层写入，不猜测未完成写入是否被设备接收。
- `KoiPrintOptions.executionTimeout` 默认 120 秒，从出队开始计算；等待队列时间不占用执行期限。

结构化标签末尾有绘制内容时会自动补齐 `PRINT`。显式 `KoiLabelPrintElement` 可在循环中分隔每张标签，CPCL 每张重新开始会话，TSPL 每张重新清空缓冲。SDK 拒绝只有 Setup 或辅助指令的打印请求。低层渲染器仍可用于生成 Setup 或辅助指令片段。

需要手写 `PRINT` 或 `END` 的原生命令应自行管理标签边界和切纸。一个文档内混用原生和结构化打印触发命令会报错。SDK 的 `cutAtEnd` 在整批最后一张或最后一联切纸，包含多份任务。明确要求切纸时，设备或协议不支持该命令会返回诊断。

Zebra Link-OS 的 CPCL 会话头使用 `200 200`。标签 Setup 的 DPI 用来计算宽高点数。已确认支持旧式 CUT 的设备可在型号配置开启 `cpclLegacyCut`。部分 TSPL 兼容机使用一位为黑，可在核对固件后开启 `tsplBitmapOneIsBlack`。两项默认关闭。

## 连接和释放

自定义 `KoiPrinterAdapter` 需实现 `sessionId`：每次设备连接或连接失效时更换编号。SDK 会在每次传输前验证目标和编号。底层适配器还必须将活动 I/O 绑定不可变连接引用。

`KoiConnectionPolicy` 的 `writeTimeout` 默认 10 秒，`operationTimeout` 默认 120 秒；响应请求默认 2 秒，响应时间从请求写完起算。超时使会话失效并关闭底层连接。可能已开始的写入返回不确定传输信息。

状态新增 `disposed`。适配器 `dispose()` 幂等、返回同一清理 Future，立即令 `isReady` 为 false。Manager 使用 `await close()` 等待清理；同步 `dispose()` 立即使生命周期失效并启动同一清理流程。释放后禁止连接和发送。未真正实现的 `autoDisconnectAfter` 策略字段已移除。

硬件查询使用 SDK `queryStatus()`，获得状态和故障集合；协议不支持则返回 `unsupported`，不能当作 ready。连接适配器原有 `queryHardwareState()` 暂保留为 ESC/POS 兼容入口，不能用于判定 TSPL/CPCL 状态。

## 配置优先级

作业显式覆盖 > 文档或元素显式设置 > 型号默认 > 用户偏好 > 库默认。硬件限制独立约束结果。BLE MTU 同时受请求、协商及型号上限约束；无切刀设备的显式切纸请求失败，自动切纸策略省略并返回警告。

`KoiPrinterProfileDb` 按明确 `profileId`、准确名称或已登记别名匹配。部分名称不再模糊匹配；歧义返回空。未知枚举和重复 ID 拒绝加载，且保留原型号库。连接未知型号时重新解析默认值。

`KoiTicketDocument` 和 `KoiQrCodeElement` 分别记录纸张、QR 策略及 QR 编码是否显式设置。`KoiPrinterProfile.qrEncoding` 可声明型号默认（例如 zk 方言的 GBK），`KoiPrintOptions.qrEncoding` 提供作业覆盖。手动选择默认值也属于显式设置，后续型号默认不能覆盖它。`copyWith` 中省略可空参数保留原值，显式传 `null` 清空。

`KoiPrintElement` 基类改为 sealed，以便文本和几何访问保持穷尽。自定义原生内容使用 RawCommand/RawBytes 或显式图片元素，不再从外部直接继承或实现基础元素类型。

## 文档与 Manifest v2

文档 JSON 保存 `documentVersion: 2`。小票纸张为 `{widthMm, widthDots, dpi}`，同时保存代码页和所有元素属性。物理纸宽与打印头有效点宽不能互相代替。

读取旧文档继续使用历史规则：58mm 为 384 点、80mm 为 576 点，缺失 DPI 为 203，代码页为历史默认。旧文件未保存的自定义点宽和代码页无法恢复；`koiReadPrintDocument` 和 Manifest 的 `migrationDiagnostics` 会告知这一限制。未知版本或枚举拒绝读取，不静默重置。

Manifest v2 保存稳定元素 ID；分组保存 ID 引用。旧索引范围在导入时转换，移动元素不改变归属，复制元素分配新 ID。导出、保存及远程发送均取当前完整 Manifest，包括 Schema、mockData、元数据和文档属性。

本地模板库读取旧 `koi_editor_cloud_templates` 存储，仅在新键不存在时迁移。新数据写入成功后才标记迁移完成；旧值保留用于回退。损坏的单条记录继续保留并单独报告，不能通过重新保存列表将其删除。升级采用读取兼容、保存新格式，不批量覆盖旧模板。

新建标签默认方向改为 `forward`（0），可同时用于 TSPL 和 CPCL。旧 JSON 缺省方向仍按历史 backward 读取；CPCL 无可靠反向页面映射时会明确拒绝，需在编辑器中选择正向。

## 编译、模板与预览

`renderer.render(document, context: ...)` 返回 `KoiRenderResult`，使用 `.chunks`、`.layout`、`.diagnostics`、`.isValid`。暂保留只读 List 访问以迁移原调用，但不可将渲染结果当成可变列表。有阻断诊断时 chunks 为空。

`KoiTemplateEngine.expand` 返回展开文档、源路径映射和诊断。普通变量从当前循环项逐层查父作用域，最后查根；支持 `$root`、`$parent` 与点路径。严格打印缺失字段失败；设计预览保留占位符并显示诊断。空列表展开为零项。Schema 重命名结合示例数据保留局部同名字段；若同一循环模板在不同样本中同时指向局部和根字段，则原子拒绝重命名，要求先用 `$root`/`$parent` 明确作用域。

原生打印指令继续保留。预览共用点宽、DPI、列布局、图像规范化、条码类型和 QR 参数。内置字体、固件 QR 排版、机械进纸仍是近似，不能把屏幕效果当成实际出纸证明。能力表见 [CAPABILITIES.md](CAPABILITIES.md)。不支持的属性不会自动转图片；使用者可明确选择图片策略。

GBK 改用本地打包映射，避免依赖巨大常量映射初始化的不稳定行为。21791 个双字节字符按 Python 标准 GBK 编码器独立生成并逐字节比对。不可编码字符显式报错；不会用 Latin-1 冒充其它代码页。

## 本地模板库与局域网打样

`CloudSyncService` 已替换为可注入的 `KoiTemplateRepository` / `KoiLocalTemplateRepository`。界面名称为“本地模板库”，没有账号或云同步行为。同一应用的多个编辑器建议共享仓库实例，以串行化写入。

SDK example 的“接收局域网打样”页面先选择本机已连接目标，再启动 WebSocket 接收并显示实际地址。浏览器编辑器作为客户端；接收端需运行在支持 `dart:io` 的主机，Web 接收端接口明确返回不支持。

消息版本为 1，包含 requestId、完整 Manifest 和 options。`accepted` 仅为已接收；`transferred` 才表示已传输至打印机。回执包含字节数、诊断和可能部分打印标志。相同 ID 相同规范内容复用结果，相同 ID 不同内容冲突。关闭打样窗口后，客户端仍记录已发送的请求 ID。重新连接后先查询原请求，不自动重发打印。接收端进程重启后无法确认的旧 ID 返回 unknown。

原生 SDK 的 `KoiRemoteFileReceiptStore.open(path)` 现使用 SQLite。请指定新路径，示例使用 `koi-remote-receipts.sqlite3`。旧 JSON 测试日志不导入，误传旧文件会报错并保留原文件。新库创建独立的接收端身份。停止监听时先等待 `server.close()`，再由数据库打开方等待 `store.close()`。未注入持久化存储的控制器只保留当前会话的记录。

客户端默认连接期限 5 秒、确认期限 10 秒、执行等待 130 秒（默认 120 秒作业时限加余量）。取消等待接收端明确终态；活动作业取消可能已部分打印。对未确认作业会在本地保留 requestId，以便重新打开对话框查询。失败或取消时若可能已出纸，或查询结果为 unknown，请先查询原作业或现场核对出纸。解除限制只清除待核对记录，不会自动发送新作业。

## 本地验证

在仓库根执行 `python3 tool/run_quality.py --repeat 3`。命令固定依赖、检查格式和分析、逐轮清理并重建四包覆盖率、运行 SDK 示例测试，保存日志、退出码、LCOV、统计和源码哈希。command 以 `dart test` 运行并显式转 LCOV，其它包使用 Flutter 测试。

单包覆盖率先执行 `python3 ../tool/coverage_start.py .`，测试后执行 `python3 ../tool/check_coverage.py .`。缺失报告、陈旧源码清单、零分母、未导入业务源码及未批准的 coverage ignore 均失败。每包门槛保持 90%。桥接层例外与私有静态工具构造器例外记录在 `tool/coverage_policy.json`。

硬件验证单独记录在 [HARDWARE.md](HARDWARE.md)，未执行的设备不能由模拟测试结论替代。

本地路径模拟通过，hosted 0.3.0 消费未通过，不能将 dry-run 的警告退出码表述为发布成功。

图片 width 表示最大打印点宽，只缩小不放大；小票未指定时受有效纸宽约束，标签未指定时保留原图宽度。预览使用规范化 PNG 的实际点宽/高度，并将标签缩放作用于实际尺寸，不再按宽度上限放大小图。

## 发布复核修复补充

v2图片处理与切纸参数现在完整往返；旧数据缺字段仍按历史默认读取，无法恢复以前未保存的信息。进纸量、QR容量/纸宽和图像字段溢出现在发送前报错。预览态本地保存身份只读，需要另存新ID时切回设计态。
