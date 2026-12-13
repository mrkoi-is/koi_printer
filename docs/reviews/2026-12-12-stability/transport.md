# 打印预检、会话与传输回归

本轮追加 35 个测试用例。逐批运行新增断言时，30 个场景在相应修复前失败，5 个对照场景保持通过。修复后全部通过。多个协议或操作可能触发同一缺陷，表中按原因归组。队列确认、进度与取消的独立测试单列，避免重复计数。

## 从模板到适配器

- [管理器](../../../koi_printer/lib/src/service/koi_printer_manager.dart)负责小票机和标签机各自的绑定、机型、订阅与队列。旧接口把原文档和模板数据经 `KoiPrintJob` 交给 `enqueue`，后者转换成 `KoiPrintRequest`。新旧入口均在[共享预检](../../../koi_printer/lib/src/service/koi_document_preflight.dart)中复制文档、展开模板、选择协议与渲染器、校验机型并规划页面。标签设置、纸宽及机型能力的错误在写入前返回。
- [渲染器工厂](../../../koi_printer/lib/src/koi_printer_factory.dart)把机型的点宽、图形编码和裁切能力传给对应协议。[队列](../../../koi_printer/lib/src/service/koi_print_job_queue.dart)在第一次写入前完成当前作业所有页面的准备与编译，包括需要异步加载字体的标签。份数、末份裁切、传输进度与设备确认由队列控制。预览只显示预检后的页面。
- 原生命令查询另走[命令目录](../../../koi_printer_command/lib/src/native/koi_native_reply.dart)。`encodeRequest` 把字节、参数对应的回复描述和后续语法一起保存。[连接包](../../../koi_printer_connection/lib/src/transport/koi_native_reply_framing.dart)按描述选择分帧规则，Epson 块握手优先，直接传原始字节的旧接口保留匹配规则。查询到设备就绪不能证明某个作业已经出纸。

## 问题与验收

下列用例使用 [连接时序测试](../../../koi_printer_connection/test/session_transition_test.dart)、[管理器时序测试](../../../koi_printer/test/manager_session_transition_test.dart)及[服务与预检测试](../../../koi_printer/test/service_session_contract_test.dart)。级别沿用[架构记录中的项目审核标准](architecture.md)。

| 编号 | 级别 | 复现条件及旧结果 | 修复后的断言 |
| --- | --- | --- | --- |
| IO-01 | P1 | 小票或标签旧入口将 `{{name}}` 替换成 `{{literal}}` 后再次展开，因缺少 `literal` 而拒打。缺少 `name` 时抛出无文档序号的异常。 | 只展开一次，保留替换值中的花括号。缺值返回 `template`、文档元素路径及属性，写入零次。 |
| IO-02 | P1 | 标签偏好配备 ESC/POS 和 TSPL 或 CPCL 的双协议机型，原配置仍选择 ESC/POS。 | 按机型顺序选择首个标签协议，检查实际命令头 `SIZE ` 与 `! `。未配置标签协议时维持 TSPL 默认值，提交仍须通过机型协议校验。 |
| IO-03 | P1 | 旧小票机状态请求未返回时手动切机，旧回复显示为新机就绪。两类设备在开始断开后仍能向旧目标查询。 | 切换期间不发查询。返回前同时检查管理器绑定代次、适配器身份及底层状态查询的会话。失效返回 `unknown`。标签机既有的过期回复保护保持有效。 |
| IO-04 | P1 | ESC/POS 块握手读流发生错误，调用者和未捕获错误处理器同时收到异常。BLE 与经典蓝牙状态流报错也可能逃逸。 | [字节路由器](../../../koi_printer_connection/lib/src/transport/koi_io.dart)只通过活动操作返回一次原始错误。两类蓝牙的状态流错误按断线处理。 |
| IO-05 | P2 | 构造时注入已连接的窄幅设备，管理器跳过已登记的机型，80 mm 文档绕过 384 点限制。改连 MTU 22 的非法目标又会先释放原设备。 | 构造和手动切机共用机型解析。超宽报告 `paperWidth` 且零写入。先校验新配置，失败保留原设备与机型。 |
| IO-06 | P2 | [BLE](../../../koi_printer_connection/lib/src/adapter/koi_ble_adapter.dart) 在断开或销毁后才完成连接，仍保留物理链路。旧设备迟到的 MTU 185 覆盖新设备的 23。 | 清退迟到的连接，保留新同名设备已接管的链路。旧 MTU 失效，21 字节按 20 和 1 分包。 |
| IO-07 | P2 | BLE、[经典蓝牙](../../../koi_printer_connection/lib/src/adapter/koi_classic_bt_adapter.dart)和 [TCP](../../../koi_printer_connection/lib/src/adapter/koi_network_adapter.dart) 在断开或重连开始时仍报告就绪。经典蓝牙掉线没有立即更新会话，旧链路未关完就完成重连或销毁。 | 首次等待前退出就绪并更新会话。`KoiLinkCleanup` 跟踪旧链路的关闭与退订。经典蓝牙退订异常只返回给对应调用，仍关闭物理链路及两个状态流。 |
| IO-08 | P2 | 手动替换后，工厂创建的适配器无人释放。旧状态订阅仍在取消时，`close` 已返回。关闭期间旧入口仍进入队列。 | 工厂设备只释放一次，手动换下的外部设备交回调用者。关闭等待旧订阅及清理，开始关闭即拒绝新提交。当前绑定设备的既有关闭约定保持不变。 |
| IO-09 | P2 | 自定义机型关闭原生二维码能力时，TSPL 和 CPCL 仍各发送一次含二维码的结构化标签。 | 共用 `_labelProblem` 校验，预览无有效页，队列零写入。两者均返回 `unsupported`、`documents[0].elements[1]`、`type`。 |
| IO-10 | P3 | 路由器以前在每次读写时向同一个会话结束通知追加回调，已完成操作的回调仍等到会话结束。三类设备还各自维护清理顺序。 | `_guard` 在 `finally` 移除本次监听，失效只通知仍在等待的操作。共用链路清理逻辑，保留各传输的关闭动作。依据为代码路径与失效测试，本轮没有测量内存降幅。 |

### 队列的独立交叉验证

[队列契约测试](../../../koi_printer/test/print_request_contract_test.dart)另覆盖以下时序。复现日志位于 `build/quality/stability-1212/before/`。`pilot/queued.log` 的 35 项中含以下 6 个场景，均通过。

| 级别 | 修复前 | 修复后 | 复现日志 |
| --- | --- | --- | --- |
| P0 | 最后一次写入后或等待设备确认时切换会话，两种时序都返回 `deviceConfirmed=true`。 | 发起确认前及采信结果时校验绑定，保留已传输字节，禁止新会话替旧作业确认。 | `counterexamples.log` |
| P1 | 旧作业超时、取消、替换时，各向新会话调用一次断开。 | `disconnectIfCurrent` 只清理由该作业开始传输且仍归它所有的会话，多个入口共享清理。 | `stale-disconnect.log` |
| P2 | 上一文档迟到的进度混入下一文档，报告 144、288 字节。 | 每次文档发送单独限制回调生命周期，观测恢复为 144、145、169 字节。 | `late-progress.log` |

## 四协议对照

[跨入口测试](../../../koi_printer_editor/test/device_free_entry_points_test.dart)加载旧格式模板，用预览、SDK 直打、回环 WebSocket 打印同一输入。有效样本逐块比较两条发送路径的字节和总量。无效样本核对错误码、路径、属性及消息，适配器发送次数不增加。下表中的修复前后差异来自单独的机型能力测试，跨入口列描述独立有效和无效样本。

| 协议与样本机型 | 机型禁用原生二维码时的前后行为 | 跨入口样本 | 原生查询抽查 |
| --- | --- | --- | --- |
| ESC/POS · `generic_network_80` | 保持默认图像回退，输出与启用原生二维码时不同。 | 58 mm 覆盖，两份均保持 FIRST、SECOND 顺序。错误校验位返回 `barcodeChecksum`。另测 80 mm 配 384 点打印头。 | 相同 `ESC v` 字节按描述区分纸张与版本回复，覆盖块握手。 |
| TSPL · `xprinter_xp_365b` | 原来会发送 `QRCODE`，现拒绝该结构化字段。 | 两页两份按 1、2、1、2 发送。第二页越界报告 `qrBounds`，DPI 不符报告 `dpiMismatch`。 | 分片串口列表、RFID 和含 NUL 的 NFC 读取。 |
| CPCL · `gainscha_gp_3120tu` | 原来会发送 `BARCODE QR`，现拒绝该结构化字段。 | 同样保持逐份页序，检查第二页第 3 个元素的 `qrBounds` 和 DPI 拒绝。 | 改变 CCL 键后读取日期，区分 MCR 直接读与 QUERY 模式。 |
| ZPL · `zpl_203_tcp` | 保持原有的结构化二维码拒绝规则。 | 逐页验证 `^FO25,60` 和 `^FO34,60` 顺序，非法页报告 `encoding`，DPI 不符零写入。 | 自定义前缀、主机验证二进制界定符、三记录状态回复。 |

[命令目录测试](../../../koi_printer_command/test/native_reply_contract_test.dart)遍历四协议和适用的 SGD 表单，用默认参数比较 `encodeRequest().bytes` 与旧 `encode()`，并检查条件回复。具体分片和错误回复见[连接包分帧测试](../../../koi_printer_connection/test/native_reply_framing_test.dart)。原始命令仍由调用者负责其内部语义，机型校验只检查可识别的文档元素。

## 证据与复跑

本地日志根目录为 `build/quality/stability-1212/adapter/`。`before.sha256` 和 `before-qr.sha256` 记录对应修复前文件摘要，`after.sha256` 和 `after-qr.sha256` 记录修改后的实现和测试。基线含本轮开始时已有的工作树改动。`before-detach.log` 是追加退订场景时在中间版本运行的结果。各批用例存在重叠，不累计为全仓测试数。

| 批次 | 复现或复验日志 | 结果 |
| --- | --- | --- |
| 连接状态和资源释放 | `before-connection.log` → `connection-expanded-final.log` | 15 项中 13 失败、2 对照通过。复验含扩展测试共 159 项通过。 |
| 管理器、配置、机型与队列 | `before-manager.log`、`before-detach.log` → `manager-final-clean.log` | 首批 14 失败、1 对照通过，追加退订 1 失败。扩展复验 137 项通过。 |
| 二维码机型能力 | `before-qr.log` → `after-qr-final.log` | 新增 4 项中 2 失败、2 对照通过，单文件复验 7 项通过。 |
| 命令编译及原生回复 | `command-samples.log` | 34 项通过。 |
| 预览、直打及 WebSocket | `cross-protocol.log` | 5 项通过。 |
| 静态分析 | `connection-analyze-final.log`、`manager-final-clean.log`、`after-qr-final.log` | 连接包和本轮涉及的管理器、共享预检及相关测试无提示。 |

从仓库根目录使用已安装依赖和固定工具链复跑主要场景。

```bash
export PATH="$PWD/.fvm/flutter_sdk/bin:$PATH"
(cd koi_printer_command && dart test test/protocol_contract_test.dart test/device_free_wire_contract_test.dart test/native_reply_contract_test.dart --concurrency=1)
(cd koi_printer_connection && flutter test --no-pub test/session_transition_test.dart test/release_timeout_regression_test.dart test/router_error_regression_test.dart test/native_reply_framing_test.dart test/socket_transport_contract_test.dart --concurrency=1)
(cd koi_printer && flutter test --no-pub test/manager_session_transition_test.dart test/service_session_contract_test.dart test/print_request_contract_test.dart --concurrency=1)
(cd koi_printer_editor && flutter test --no-pub test/device_free_entry_points_test.dart)
```

实测范围为 Dart 与 Flutter 测试、模拟蓝牙传输、受控分片和本机 TCP、WebSocket 回环。适配器接收字节只证明软件侧完成传输。物理设备的固件差异、纸面尺寸、码的可扫性、真实蓝牙重连与机械出纸均未在本节核验。
