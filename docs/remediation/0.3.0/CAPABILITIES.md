# 0.3.0 协议与属性能力表

“支持”表示已生成原生指令并有本地字节或行为验证，不代表已完成所有品牌固件的真机验证。未实现的类型或下列限制组合返回 `unsupported`；普通数据中的协议分隔符返回 `invalidText` 或 `invalidParameter`，chunks 为空。RawCommand / RawBytes 是独立的显式原生命令入口。

## 文档与元素

| 元素或属性 | ESC/POS | TSPL | CPCL |
|---|---|---|---|
| TicketDocument / TicketElement | 支持 | 文档类型错误 | 文档类型错误 |
| LabelDocument / LabelElement | 文档类型错误 | 一个首部 Setup，每张标签重新设置并清除图像缓冲 | 一个首部 Setup，编译为各自有会话头和 PRINT 的标签 |
| Text | 字体 A/B、尺寸、粗体、反白、下划线、对齐 | 不适用 | 不适用 |
| TextRow / TextColumn | 按实际有效点宽分配，中文双单元，比例正数，逐列粗体和对齐 | 不适用 | 不适用 |
| Divider / Spacer / LeftMargin | 支持 | 不适用 | 不适用 |
| Ticket QR normal | UTF-8 默认、GBK 或 rawData，纠错等级和模块大小。设备配置可显式发送 `GS ( k` 功能 165 选择 Model 2 | 不适用 | 不适用 |
| Ticket QR legend / original | 保留原生方言；original 负载最多 255 字节 | 不适用 | 不适用 |
| Ticket QR zk | 仅明确 GBK；不兼容编码报错 | 不适用 | 不适用 |
| Ticket QR img | 明确选择的栅格 QR；GBK/rawData 未实现并报错 | 不适用 | 不适用 |
| Ticket QR barcode | 历史 1D 条码替代策略；仅 253 字节内无控制前缀的可打印 ASCII，固定尺寸/无 QR 纠错；非 QR 输出 | 不适用 | 不适用 |
| Ticket Barcode | Code 128 默认 B，支持显式 A/B/C、混合集、SHIFT、FNC 和双花括号转义。按码字计算条宽 | 不适用 | 不适用 |
| TicketImage | raster / graphics / bitImage；统一图像处理 | 不适用 | 不适用 |
| Beep / Cut / CashDrawer | 支持；切刀能力受 SDK 约束 | 不适用 | 不适用 |
| RawBytes | 显式 0..255 字节 | 不适用 | 不适用 |
| ForEach | SDK 递归展开，command 拒绝未展开元素 | SDK 递归展开 | SDK 递归展开 |
| Setup 物理宽高 / DPI | 不适用 | SIZE 使用毫米，DPI 决定布局点数 | 物理 DPI 用于计算点数，Link-OS 会话头使用 `200 200` |
| Setup gap / blackMark / continuous | 不适用 | GAP / BLINE / GAP 0 | 保留默认 FORM。显式 cpclSensor 可选间隙或黑标传感器，阈值可省略。拒绝直接套用 TSPL 的黑标高度或连续纸语义 |
| Setup direction | 不适用 | forward / backward | 仅 forward；backward 拒绝 |
| Setup density / speed | 不适用 | DENSITY / SPEED | TONE / SPEED |
| Setup referenceX/Y | 不适用 | 每个结构化页面发出 REFERENCE，包含默认原点 0,0 | 非零拒绝 |
| Setup codepage | 不适用 | 使用 TSC 原生 CODEPAGE 值，GBK 默认发 936 | GBK/GB18030、UTF-8 和 CP850 使用已核对的命令 |
| PositionedText | 不适用 | x/y、font、0/90/180/270、x/yScale，可选 tsplAlignment 和 tsplDeviceExpression。bold=true 和非默认 fontSize 拒绝 | x/y、原生 font/fontSize、四种旋转、SETMAG、SETBOLD |
| PositionedBarcode | 不适用 | 类型别名转为原生命令值，保留宽窄条点数 | H/V（0/90），宽窄条点数转换为原生比例代码，180/270 拒绝 |
| PositionedQR | 不适用 | 模块大小、纠错等级、四种旋转 | 横向和竖向。ASCII 使用自动模式，含高字节的载荷使用显式字节模式。按页面和打印头宽度预检。 |
| Box | 不适用 | BOX | BOX |
| Reverse | 不适用 | REVERSE 矩形 | INVERSE-LINE，长度及厚度表达矩形 |
| Line / Diagonal | 不适用 | BAR / DIAGONAL | LINE，矩形条使用水平线及厚度 |
| LabelImage | 不适用 | BITMAP 默认使用 TSC 的零位为黑，行末按白色填充 | EG 两位大写 ASCII hex 载荷，可通过设备配置选择 CG 二进制载荷 |
| Circle / Ellipse | 不适用 | 原生指令 | 未验证实现，拒绝 |
| BlockText | 不适用 | BLOCK，位置、尺寸、字体、旋转、缩放、space/align/fit | 软件换行生成 TEXT，旋转推进坐标；非零 align/fit 拒绝 |
| PDF417 | 不适用 | 宽高、位置、逆时针旋转、压缩、纠错、行列、可读文字和定长内容 | `BARCODE PDF-417` / `VBARCODE PDF-417` 至 `ENDPDF`。支持位置、旋转 0/90、纠错、行列、模块宽高和压缩模式。 |
| LabelPrint | 不适用 | `PRINT sets,copies`，连续打印复用当前图像缓冲区 | copies 进入各自会话头，sets 必须为 1 |
| LabelBeep | 不适用 | `SOUND level,interval` | BEEP 持续时间，非零 level 拒绝 |
| LabelFeed / LabelCut | 不适用 | FEED / CUT | POSTFEED，旧式 CUT 仅在明确启用后写入 PRINT 前 |
| RawCommand | 不适用 | 显式指令 | 显式指令 |

## ZPL II 物流标签

| 元素或属性 | 支持及诊断 |
|---|---|
| 标签设置与页 | 单一首部 Setup，203 dpi 使用 8 点/mm，300 dpi 使用 12 点/mm。每个版面页输出独立格式。按标签原点和设备幅宽预检。SDK 检查模板与设备分辨率。支持显式 ^PR 三种速度字段及 ^BY 一维条码默认高度。 |
| 定位文字与段落 | 指令包支持原生 ASCII。Flutter SDK 将中文、加粗、缩放、旋转和定宽段落渲染为单色图形。预览复用相同字形和点阵。 |
| 一维码 | Code 128、Code 39、Code 93、EAN-8/13、UPC-A/E、Codabar、ITF。校验码制、校验位、静区与可读文字的尺寸。预览复用码制选择和尺寸。 |
| QR 与 PDF417 | 正向 ASCII QR 使用原生命令，预览采用与预检相同的数据模式。旋转或非 ASCII QR 使用带静区的 UTF-8 位图。PDF417 模块为 2 至 10 点，按宽高和行列上限选取。三列符号至少需要 240 点宽，另需扫码静区。 |
| 线框、图形与反白 | 矩形、横竖线、圆、椭圆、斜线和按绘制顺序应用的区域反白。 |
| 图片 | 规范化透明度、阈值与抖动，再用 `^GFA` 打包。每行末尾按白色补齐，按字段容量拆分。 |
| 分页与份数 | 底层标签份数使用 `^PQ`。结构化 SDK 作业沿用队列的份数规则。完整的显式原始 ZPL 格式自行控制份数。 |
| 设备控制 | 结构化作业沿用设备配置的间隙、黑标或连续介质模式和校准。切刀、蜂鸣及额外走纸返回诊断。 |
| 设备状态 | SDK 通过能读取回包的 TCP、BLE 或经典蓝牙发送 `~HQES`，收集分段回包并验证帧和错误、警告字段。状态快照独立于打印作业回执。 |

协议参考 [Zebra ZPL II 指令表](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands.html)。

## 编码与图像

文本编码器覆盖 GBK、PC437、PC850、PC860、PC863、PC865、WPC1252、PC866、PC852，标签还可使用 UTF-8。每种协议只发已验证的代码页选择命令。GB18030 使用与 GBK 共有的字符子集。CPCL 模板的默认中文字体需要设备提供 `GBUNSG24.CPF`，也可显式选择设备内置的 CPCL 字体。

ESC/POS 小票可选 Epson Thai42。模板基础设置保存小票代码页，SDK 发出 `ESC t 20` 和第 20 页的对应字节。SDK 将手册列出的组合声调字形合为一个字节，并在多列布局中按一个字符位计算。机型可用性见 Epson 支持表，真机证据缺失。 [Epson 字符表](https://download4.epson.biz/sec_pubs/pos/reference_en/charcode/page_20.html) · [Epson 机型支持表](https://download4.epson.biz/sec_pubs/pos/reference_en/charcode/supported_codepage.html)

二维码数据与小票文本代码页分开。标准原生 QR 的默认数据为 UTF-8，可显式选 GBK 或原始字节。标准和分片 QR 打印流不请求尺寸回包。可打印宽度预检包含标准扫码留白。型号方言、固件 ECI 和扫描结果需单独验收。

图片先解码，在白底合成透明通道，再缩小、按 threshold 和 ditherMode 二值化。损坏图片失败，不静默跳过。graphics Function 112 的头部宽度为像素点数，载荷按行字节数计算，超过 16 位长度按整扫描行分块。输出在构造字节数组前检查 0..255。

## 预览边界

预览共享有效点宽、DPI、列布局和图像规范化，使用对应条码类型与 QR 数据/纠错等级。文字粗体、缩放及旋转由模型传入。内置字体字形、固件自动 QR 模式/版本、条码宽窄比例细节和机械进纸属于模拟范围；不承诺像素级等同实际纸张。未支持能力的原因在编辑器预览显示，打印流程同样拒绝该作业。

CPCL 的通用参考为 [Zebra CPCL for Link-OS](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf)。厂商方言和具体硬件结论以单独验收记录为准，不将本地模拟扩大为设备兼容声明。

TSPL 的位图、代码页、条码、份数和蜂鸣参数参考 [TSC TSPL/TSPL2 编程手册](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf)。

条码字符、长度与 CODABAR 起止字符规则参考 [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html)。结构化 Code 128 使用显式前缀选择字符集，未指定时沿用 B。详见 [Code 128 迁移说明](../../reviews/protocol-conformance/escpos-code128.md)。标签 EAN/UPC/ITF 同样预检符号长度。

## 公开指令的代码验证

以四套公开指令手册为软件验收基准。验收覆盖公开索引、可调用表单和示例编码，并对设备回包测试分段、超时和无效响应。机型适用性按对应的手册和真机记录核对。

| 协议 | 已补齐并纳入回归 | 设备回包验证举例 |
| --- | --- | --- |
| ESC/POS | SDK 和编辑器支持 `GS ( k` 的 41 个公开子功能、双长度图形格式、`GS k` 一维条码、旧式及 Windows BMP 图形、内存开关、代码页编辑、接口及介质设置 | 图形键、NV 用户区、蓝牙名称和介质设置握手，以及容量、维护计数及用户设置回包 |
| TSPL / TSPL2 | SDK 和编辑器支持标签文字、条码、图形、BASIC 程序、文件与接口设置、RFID、NFC 及 GPIO | 扩展状态、作业状态、NFC 功能与 NFC 状态 |
| CPCL Link-OS | SDK 和编辑器支持一维与二维条码、GS1 DataBar 组合码、旋转及可缩放文字、位图与 PCX、磁条读取器配置、文件传输、介质与传感器配置、设备状态查询、会话起始字节和行结束方式 | 会话起始字节、文件 CRC16、文件缺失响应及 SGD 读取 |
| ZPL II | SDK 和编辑器支持排版、条码、图像和字库传输、打印批次、无线与有线设置、维护、RFID 指令和指令语法切换 | `~HS` 三段、`~HQ` 查询、`~HI` 设备识别和 SGD 读取 |

[Epson ESC/POS 指令表](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/commands.html) · [TSC TSPL/TSPL2 手册](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf) · [Zebra CPCL Link-OS 手册](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=78) · [Zebra ZPL II 手册](https://cpws.zebra.com/cpws/docs/zpl/zpl_manual.pdf#page=43)

### SDK 与编辑器的原生指令入口

在编辑器工具栏打开「配置原生指令」。选择协议和指令后输入参数，将生成的指令加入该协议的序列，再复制十六进制字节。SDK 使用同一个 `KoiNativeCommandCatalog` 取得参数定义，通过 `KoiNativeCommand.encode` 生成字节。调用方应按指令需要组合页模式、标签会话或工具会话。

ZPL 序列可设置打印机当前的起始前缀和分隔符。`^CC`、`^CT`、`^CD` 及其即时形式会更新后续指令所用的语法。SDK 使用 `encodeWithZplSyntax` 生成报文，并将返回的 `syntax` 传给下一条指令。

CPCL 序列可设置起始 CCL 字节和行结束方式。SDK 使用 `encodeWithCpclSyntax` 生成报文。`ESC } W1` 与 `LT` 返回后续指令所需的语法，`KoiCpclSyntax.tryDecode` 可读取 `ESC } R1` 的单字节回包。条码结束序列、定长文件内容和行打印数据保持各自的协议格式。 [Zebra CPCL Link-OS 手册](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=272)

TSPL BASIC 表单可生成赋值、函数调用、条件与循环、程序标签和子程序、文件句柄操作、输入输出及设备属性读取。可在同一序列中组合 `DOWNLOAD`、程序语句、`EOP` 和 `RUN`。 [TSC TSPL/TSPL2 手册](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf)

CPCL 和 ZPL II 的「Zebra SGD」模式提供 863 个 `getvar`、591 个 `setvar` 和 50 个 `do` 表单，覆盖 DNS、IPv6、WLAN、RFID、系统日志、ZBI 和自定义变量等设备设置。编辑器为该模式保存独立序列，SDK 可通过 `KoiNativeCommandCatalog.forZebraSgd` 取得相同的表单与参数校验。CPCL 还支持大小写两种 SGD 动词、单行工具会话和会话内指令。设备恢复打印使用 Zebra 支持文档给出的 `do "device.unpause" "now"`。 [设备恢复打印](https://support.zebra.com/article/000034877) · [Zebra SGD 指令](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands.html) · [Zebra WEP 格式查询](https://docs.zebra.com/us/en/printers/software/zpl-pg/r-sgd-wireless-sgd-wireless-commands/r-sgd-wireless-wlan-wep-key-format.html)

| 协议 | 可配置表单 | 设备管理表单 | 本次覆盖举例 |
| --- | ---: | ---: | --- |
| ESC/POS | 295 | 135 | 页模式、字模和代码页、实时蜂鸣、NV 设置、设备标识与接口状态、一维与二维条码、双长度图形及 Windows BMP |
| TSPL | 430 | 274 | 标签文字与条码、BASIC 程序与文件操作、定长二进制数据、标签计数器、无线模块保存、接口设置、RFID、NFC 及 GPIO |
| CPCL | 514 | 222 | 标签、工具和文件会话、一维与二维条码、组合码、位图与 PCX、可缩放文字、在线宏、设备屏幕、诊断与传感器设置、定长文件传输及大小写 SGD 动词 |
| ZPL II | 268 | 174 | 字段与条码、图像和字库下载、维护、无线与有线设置、RFID 校准、读写和锁定、前缀和分隔符切换、定长文件传输 |

[四协议专项报告](../../reviews/protocol-conformance/README.md) 另列正文补充项、命令分支、未确认写法及 [SGD 双入口验证](../../reviews/protocol-conformance/sgd.md)。表单数用于核对入口，无法作为全语法完成率。

历史公开索引包含 962 行指令、命令族、子功能和别名，以及 901 条 Zebra SGD 手册条目。全量回归逐行检查对应表单，展开命令族和带参数编号的 SGD，并分别检查手册列出的 `getvar`、`setvar` 和 `do` 操作。编辑器组件测试逐条选择指令，核对参数控件的顺序、名称、选项与初始值，并将生成的字节与 SDK 核对。手册示例测试另行给出预期字节，验证编码与参数边界。 [公开指令索引](public-command-index.json) · [清单核对脚本](../../../tool/check_command_coverage.dart) · [编辑器组件测试](../../../koi_printer_editor/test/native_command_catalog_widget_test.dart) · [手册示例测试](../../../koi_printer_command/test/official_command_variants_test.dart)

Epson 的 `DLE EOT` 扩展查询可按手册选择墨盒、打印接口或客显。`GS I` 的机型信息和 `GS g 2` 的计数回包按 `NUL` 结束，参数适用性由机型决定。CPCL 的单指令工具会话入口沿用当前会话起始字节和行结束方式，包括调速、浓度、走纸、卡纸和屏幕信息等设置。 [Epson DLE EOT](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_eot.html) · [Epson GS I](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_ci.html) · [Epson GS g 2](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lg_2.html) · [Zebra CPCL 屏幕指令](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=262)

ESC/POS 多块查询通过内置连接适配器串行发送查询与握手字节。每个有效块（包括末块）收到 `ACK`，格式错误的块重请求一次，重复错误发送 `CAN`。调用方可用 `KoiEscPosHandshake.trySplitBlocks` 拆解返回的原始字节。BLE 需要设备提供通知特征。分段、超时和并发验证使用模拟连接，真机证据缺失。 [Epson 图形握手](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cl.html) · [Epson 用户区握手](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_cc.html)

SDK 内置适配器可在同一次查询中组装分段响应。ZPL `~HS` 等待三条完整记录。Zebra SGD 的 `allcv` 等列表查询使用末尾空引号判定结束，带引号的单项和无结束标记的分支在响应窗口结束时读取。调用方可通过 `KoiFramedPrinterAdapter` 指定字节数、结束判定或有上限的响应窗口，读取由格式或固件决定的原始回包。没有结束标记的响应以窗口内收到的字节为准。 [Zebra ZPL ~HS](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hs.html) · [Zebra CPCL GETVAR](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=269)

定长文件会话根据实际字节数生成文件头。可配置的字节和校验采用厂商报文示例使用的 16 位补码，CRC16 仅覆盖文件数据。 [CPCL 文件传输示例](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=314) · [Zebra 校验和算法](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-cisdfcrc16-download-files.html)

TSPL 的 PDF417 使用逆时针角度，启用定长参数时按实际字节数生成报文。矩形微型二维码支持自动选择尺寸和手册列出的 38 种尺寸选项。 [TSC 条码指令](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf) · [DENSO WAVE rMQR](https://www.qrcode.com/en/codes/rmqr.html)

ESC/POS 原生 `GS k` 表单支持以 NUL 结束和按字节数声明长度的两种格式。串口、蓝牙、USB 与介质设置遵循各子功能的参数格式，部分取值取决于机型和固件。 [Epson 一维条码指令](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) · [Epson 用户设置指令](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce.html)

CPCL 原生 PDF417 的六项可选参数可分别省略。SDK 用手册规定的默认参数检查容量，并将省略的字段从报文中移除。SDK 测试覆盖四种指令拼写的全部 64 种省略组合，编辑器测试核对留空后生成的字节。 [Zebra CPCL PDF417](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=73)

CPCL 二维码的型号与模块宽度可独立省略，适用于文字、字节和手动分段表单。ZPL `^CO` 支持省略缓存参数，保留中间空位并使用打印机当前分隔符。 [Zebra CPCL 二维码](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=78) · [Zebra ZPL ^CO](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-co.html)

CPCL 自动二维码可省略自动模式标记，SDK 兼容此前的参数列表。CPCL 和 TSPL Model 2 的自动编码容量校验计入混合数据的分段头。ESC/POS 的线性与复合 DataBar Expanded 支持手册中的转义括号。ZPL 检查前缀与分隔符冲突，`^FC` 采用主时钟默认值检查重复指示符。 [Zebra CPCL 二维码](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=80) · [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) · [Zebra ZPL ^FC](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-fc.html)

CPCL 和 TSPL 的 Data Matrix 校验按 ECC 200 符号容量、数据编码和转义后的码字数计算。CPCL 可独立省略模块宽度、纠错级别、行列数以及对应纠错级别的格式或转义字段。ZPL `^BX` 可留空沿用 `^FW` 方向或设备默认参数。ESC/POS `GS ( k <fn=666>` 的全部 68 种合法形状和尺寸组合均有独立报文字节断言。 [Zebra CPCL Data Matrix](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=52) · [TSC TSPL/TSPL2 手册](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf) · [Zebra ZPL ^BX](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-bx.html) · [Epson DataMatrix 形状与尺寸](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn666.html)

ZPL `~WQ` 打印设备信息标签，`~HQ` 返回对应查询数据。RFID `^HR` 和 `^RS` 的可选字段可独立留空，报文保留有后续值的空位与保留位置。SGD `device.host_status` 要求一个引号值内包含三条完整记录，`zpl.system_status` 支持手册列出的两种引号格式。`~HQES` 的设备状态报告可显示暂停、温度、送纸与定位等已确认故障。 [Zebra ZPL ~WQ](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-wq.html) · [Zebra ZPL ^HR](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-rfid-zpl-rfid-commands/r-zpl-rfid-hr.html) · [Zebra ZPL ^RS](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-rfid-zpl-rfid-commands/r-zpl-rfid-rs.html) · [Zebra device.host_status](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-device-host-status.html) · [Zebra zpl.system_status](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-zpl-system-status.html)

连接层按手册组装 CPCL 用户标签计数、版本和即时状态回复，以及 TSPL 单字节即时状态回复。Epson `GS ( E <fn=14>` 的无握手蓝牙设置查询会等待 `NUL`，并检查返回的项目编号和数据格式。 [Zebra CPCL Link-OS 手册](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=243) · [TSC TSPL/TSPL2 手册](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=140) · [Epson GS ( E <fn=14>](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn14.html)

ZPL `^RB` 支持省略总位数、全部分区或单个分区，留空项由打印机读取已存储的值。`^RF <write>` 支持 `^RU` 序列号代入。HEX 和 EPC 字段留空时采用默认代入字符 `#`。使用 ASCII 字段代入或自定义字符时，在写入表单中填写与 `^RU` 一致的字符。SDK 用这些字符校验数据，实际值由打印机从 RFID 标签读取并代入。 [Zebra ^RB](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-rfid-zpl-rfid-commands/r-zpl-rfid-rb.html) · [Zebra ^RU](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-rfid-zpl-rfid-commands/r-zpl-rfid-ru.html) · [Zebra ^RF](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-rfid-zpl-rfid-commands/r-zpl-rfid-rf.html)

CPCL `VERSION` 支持 `SET-VERSION` 配置的 0–20 字符回复。连接层按各自的边界组装校验和、字符计数、最大标签高度及介质校准结果。TSPL NFC 可用性和状态查询在响应窗口内收齐文本。Epson 处理标识和清缓冲查询等待完整确认帧，并核对返回的处理标识。 [Zebra CPCL 指令手册](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=283) · [TSC TSPL/TSPL2 NFC](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=416) · [Epson GS ( H <fn=48>](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ch_fn48.html) · [Epson DLE DC4 <fn=8>](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_dc4_fn8.html)

四协议的默认报文测试另行检查指令标识、长度或分隔符。设备管理用 Zebra SGD 同时检查两种入口的默认报文和全部枚举选项。 [报文结构测试](../../../koi_printer_command/test/native_wire_structure_test.dart)

ZPL `^HV` 的文本和二进制表单均可分别省略字段编号、读取字节数和响应时机，保留中间的参数分隔符。报文仅在边界数据使用十六进制转义时加入 `^FH`。 [Zebra ^HV](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hv.html)

ESC/POS `DLE DC4 (fn=7)` 按所选状态类型等待并校验完整回包。CPCL `GET-DATE` 和 `GET-TIME` 等待 `NUL`，校验返回的日期和时间。TSPL `NFC READ` 在调用方指定的响应窗口内收集原始字节，保留内容中的换行和 `NUL`。 [Epson DLE DC4 (fn=7)](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_dc4_fn7.html) · [Zebra CPCL 时钟查询](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=267) · [TSC NFC READ](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=419)

ESC/POS 七种符号尺寸查询校验回包中的符号类型。`ESC v` 的 Epson 纸张状态以单字节返回，CPCL 版本信息以 `NUL` 结束。CPCL `MCR-QUERY` 在响应窗口内收集全部轨道。TSPL `~!@` 和 `~!A` 等待 `CR`，`~!F` 等待 `SUB`。ZPL `~HB` 等待 `ETX CR LF`，SDK 可解析电压和温度。 [Epson QR 尺寸查询](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn182.html) · [Epson ESC v](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lv.html) · [Zebra CPCL MCR-QUERY](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=304) · [TSC 即时查询](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=153) · [Zebra ZPL ~HB](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hb.html)

ZPL 原生序列在 `^MU` 后按当前单位校验 `^FO`、`^FT`、`^GB` 和 `^GS` 的长度。编辑器可设置起始单位，并可输入手册的毫米和英寸小数。`^GB` 支持宽或高为 0 的直线，`^GB`、`^GS` 和设备管理指令 `^KC` 可留空使用设备默认参数。报文保留夹在显式参数之间的空位。 [Zebra ^MU](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-mu.html) · [Zebra ^GB](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-gb.html) · [Zebra ^GS](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-gs.html) · [Zebra ^KC](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-wireless-zpl-wireless-commands/r-zpl-wireless-kc.html)

BLE 和经典蓝牙的 ESC/POS `DLE EOT` 状态查询检查固定状态位，并在响应窗口内拒绝相冲突的回复。`GS r` 和 `ESC u` 校验单字节回包。CPCL `LEFT`、`CENTER`、`RIGHT` 的范围可以省略，`CENTER` 同时支持单指令工具会话。TSPL SDK 可解码 `SET RESPONSE ON` 返回的连续作业状态。 [Epson DLE EOT](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_eot.html) · [Epson GS r](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lr.html) · [Zebra CPCL CENTER](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=92) · [TSC SET RESPONSE](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=331)

SDK `queryStatus()` 按已选协议发送状态查询。CPCL 使用 `ESC h`，TSPL 使用 `ESC ! S`，ZPL 使用 `~HQES`。SDK 可返回 `busy`，并在 `warnings` 中提供可与就绪状态同时出现的警告。标签管理器使用设备的单协议配置或调用方指定的协议。SDK 丢弃连接替换前发起的查询结果。 [Zebra CPCL 状态手册](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=242) · [TSC 扩展状态手册](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=147) · [Zebra ~HQES](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hq.html)

CPCL `ESC I`、TSPL `~!T` 及 ZPL `~HD`、`~HM`、`~HU` 在响应窗口内收齐原始诊断回包。TSPL `~!C` 校验单字节，`~!I` 校验代码页和国家代码。ESC/POS `FS g 2` 校验回包的头字节、请求长度和 NUL 终止符，SDK 提供数据解码，编辑器可配置起始地址与读取长度。 [Zebra CPCL 双键报告](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=294) · [TSC 即时查询](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=155) · [Zebra 主机 RAM 状态](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hm.html) · [Epson FS g 2](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lg_2.html)

ESC/POS 关机通知、停止蜂鸣、标志设置、纸张布局、纸张定位和蜂鸣音型查询等待 NUL 终止，并按请求核对回包标识或参数。ZPL `~HM` 按手册示例核对三项 RAM 数值。 [Epson 关机通知](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_dc4_fn2.html) · [Epson 标志设置](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lparen_ce_fn61.html) · [Epson 标签纸布局](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lparen_cl_fn34.html) · [Epson 蜂鸣音型](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_ce_fn100.html) · [Zebra 主机 RAM 状态](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hm.html)

ZPL `^HW` 在 SDK 和编辑器支持 `Z:`、目录通配符与可省略的输出格式，目录回包通过 STX 和 ETX 确定边界。CPCL 调试屏幕与 TSPL 标签覆盖率查询在响应窗口内收齐诊断文字。 [Zebra ^HW](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hw.html) · [Zebra CPCL DISPLAY](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=262) · [TSC LABELRATIO](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=285)

TSPL RFID 表单允许省略偏移和读取提示，读取 UID 时仍写入手册要求的零偏移和零长度。ESC/POS 诊断解析保留旧式条码和扩展状态查询的字节边界，并依据指令中的码制和字体编号显示名称。 [TSC RFID](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=401) · [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) · [Epson GS f](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lf.html) · [Epson DLE EOT](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/dle_eot.html)

CPCL 会话内的 `GETVAR` 沿用变量查询的回包校验。`DUMP-IMAGE` 和 ZPL 的格式、图像、主机配置及链接字体查询在响应窗口内收齐原始数据。 [Zebra CPCL GETVAR](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=269) · [Zebra CPCL DUMP-IMAGE](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=265) · [Zebra ^HF](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hf.html)

ZPL `^ID` 支持沿用手册的默认文件名和扩展名，`^HZO` 支持留空沿用默认的文件名长度。TSPL 标签使用 ISO-8859-1 时匹配文本字节与 `CODEPAGE`。CPCL 和 TSPL 遇到 SDK 无法映射的标签代码页时从编译结果返回 `invalidCodePage` 诊断。 [Zebra ^ID](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-id.html) · [Zebra ^HZ](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hz.html) · [TSC CODEPAGE](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=42)

TSPL 标签 PDF417 可将纠错级别、最大列数、最大行数与可读文字位置写入报文。编辑器提供行数和 TSPL 选项，SDK 校验重复选项及结构化字段与选项之间的冲突。结构化字段沿用文档模型默认值时由固件选择参数，可在 TSPL 选项中用 `E1,C3` 显式指定。原生指令与标签入口共享区域容量校验，检查旋转后的可用行列和数据所需码字。标签省略模块宽高时按手册的最小值预检。 [TSC PDF417](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=101)

ZPL `^HZ` XML 查询在响应窗口内组装分段结果。`^HZO` 的扩展名可单独指定，留空文件名由固件使用 `UNKNOWN`。`^HL`、`~HL` 和 `rfid.log.entries` 同时处理带 STX/ETX 的日志与旧式文本。`^HR` 校验请求指定的结果首尾行，调用方可用 `sendAndReceive(timeout: …)` 为最长约 5 分钟的校准留出时间。 [Zebra ^HZ](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hz.html) · [Zebra RFID 日志](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-rfid-commands-/r-sgd-rfid-log-entries.html) · [Zebra ^HR](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-rfid-zpl-rfid-commands/r-zpl-rfid-hr.html)

Zebra SGD 创建用户变量和修改变量范围时，编辑器可分别填写名称、类型和范围。创建表单另有默认值。SDK 同时接受逐字段参数与原先的冒号分隔单参数，并校验变量类型、区间和默认值。 [Zebra 创建用户变量](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-printer-commands/r-sgd-device-user-vars-create.html) · [Zebra 修改用户变量范围](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-sgd-commands-from-a-to-d/r-sgd-device-user-vars-set-range.html)

CPCL 标签编辑器可配置二维码的纠错级别和横向或竖向打印。SDK 用 `BARCODE QR` 或 `VBARCODE QR` 写入原生报文，接受手册范围内的正模块宽度及带引号的数据。预览与编译共用包含静区的尺寸和位置计算。 [Zebra CPCL 二维码](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=78)

CPCL PDF417 选项可设置模块宽高和压缩模式，如 `XD3,YD7,B1`。容量预检按所选模式计算。数据可保留引号和换行，空字节及 `ENDPDF` 结束序列会触发诊断。TSPL PDF417 选择 `L` 加长度时按当前代码页的字节数核对，并原样发送内容。省略 `L` 时使用 TSPL 的引号和换行转义格式。CPCL 和 TSPL 的预览按逆时针解释 PDF417 旋转。 [Zebra CPCL PDF417](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=73) · [TSC PDF417](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=101)

标签纸张设置可配置 DPI。TSPL 可设置介质、正反向、参考原点、速度、浓度和代码页，ZPL 可设置原点及正反向。CPCL 可设置代码页、整数速度等级和带符号的浓度调整。SDK 将 CPCL 的负 `TONE` 值原样发送，并在编译时校验 CPCL 和 TSPL 的速度参数。 [Zebra CPCL SPEED](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=234) · [Zebra CPCL TONE](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=235) · [TSC SPEED](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=31)

CPCL 磁条读取器的编辑器根据 `QUERY` 选择显示回包提示。直接回传模式和 `MCR-QUERY` 都在指定响应窗口内收齐使用 CRLF 分隔的磁道记录。TSPL `OUT` 和 `OUTR` 在指定窗口内保留分段回包的原始字节，接收端需与手册所述的返回端口对应。 [Zebra CPCL MCR](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=299) · [TSC OUT](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=233) · [TSC OUTR](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=235)

ZPL 标签 UPC-E 直接接受手册规定的十位厂商和产品号，并保留六至八位短码输入。SDK 校验四类零压缩范围，预览显示压缩后的符号及可读文字。定位条码编辑器可设置码制、旋转、有效的条宽和可读文字。 [Zebra ZPL ^B9](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-b9.html) · [Zebra CPCL BARCODE](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=40) · [TSC BARCODE](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=72)

TSPL 标签的普通文字、段落和条码沿用原生指令的引号转义。段落与二维码保留文档中允许的换行，段落按转义后的字节数检查 4092 字节上限。CPCL 的行尾数据保留引号。编辑器支持输入多行 TSPL 二维码和多行 CPCL、TSPL PDF417 数据。 [TSC TEXT](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=133) · [TSC BLOCK](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=138) · [TSC QRCODE](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=117) · [Zebra CPCL TEXT](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=160)

ESC/POS Code 39 保留用户输入的起止星号，计算符号宽度与预览时只计一套起止符。CPCL 竖向一维条码的预览按逆时针旋转，并采用手册规定的两点 Y 偏移。 [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) · [Zebra CPCL 竖向条码示例](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-pm-en.pdf#page=60) · [Zebra CPCL Y 偏移](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=43)

TSPL 定位条码与原生表单共用窄宽比校验。旧模板的 2/2 默认值按码制换算成可打印的条宽，显式不合规的条宽会产生诊断。定位条码编辑器可选择隐藏、靠左、居中和靠右，并将选择写入原生可读文字参数。 [TSC BARCODE](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=76)

TSPL 标签支持输入带校验位的 EAN-8、EAN-13、UPC-A 和 UPC-E，SDK 核对校验位并按手册发送有效数据位。CPCL EAN-8 可发送六位数据，由固件补入前导零。CPCL EAN-8 与 EAN-13 校验输入中自带的校验位。 [TSC BARCODE 数据长度](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=77) · [Zebra CPCL BARCODE](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=41)

CPCL 标签按介质、调用方和打印头宽度中最小的值发出 `PAGE-WIDTH`，并用该值预检图案。ZPL 在毫米换算前核查尺寸上限，防止极端输入溢出后生成有效外观的 `^PW` 或 `^LL`。 [Zebra CPCL PAGE-WIDTH](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=127) · [Zebra ZPL ^PW](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-pw.html)

CPCL 纸宽向下取整到八点边界时，编译器以取整后的宽度校验图案和静区。 [Zebra CPCL PAGE-WIDTH](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=127)

ESC/POS 反汇编工具按 ESC t 选择代码页，按 FS & 和 FS . 进入或退出汉字模式。调用方可指定初始化代码页和机型页号。PC437、WPC1252 及 Thai42 组合字形按代码页显示，同时保留原始字节。 [Epson ESC t](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lt.html) · [Epson FS &](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_ampersand.html) · [Epson Thai42](https://download4.epson.biz/sec_pubs/pos/reference_en/charcode/page_20.html)

`FS ( C <fn=48>` 选中 UTF-8 后，ESC/POS 反汇编按 UTF-8 显示文字，关闭后恢复原代码页。`ESC @` 恢复初始化设置。 [Epson 字符编码选择](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/fs_lparen_cc_fn48.html)

ZPL 和 CPCL 使用自定义语法时，SDK 可将生成报文与对应的 `KoiZplSyntax` 或 `KoiCpclSyntax` 传给 `koiReplyFramingForRequest`。将返回规则传给 `sendAndReceive` 的 `framing`，连接层可收齐 `~HS`、`^HR`、`GET-DATE` 等分段回包，并保留发往设备的原报文。编辑器生成报文时使用同一套语法。 [Zebra ZPL 前缀和分隔符](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-adv-techn-advanced-techniques/c-zpl-adv-techn-changing-delimiters-command-prefixes.html) · [Zebra CPCL 会话起始字节](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=293)

CPCL 标签将模板的物理线宽转换成 `BOX`、`LINE` 和 `INVERSE-LINE` 的原生参数。单点线宽发送 `0`，矩形框的横向结束坐标包含最后一点，竖向结束坐标采用手册规定的补偿。模板还会拒绝超出原生字段范围的坐标和尺寸。 [Zebra CPCL BOX](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=89) · [Zebra CPCL LINE](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=118)

标签段落检查器可设置旋转、字体倍率、行距及相应协议支持的字体、对齐和适应区域。CPCL `TEXT` 校验每一行实际编码长度及旋转后的原点，超出 8191 字节或原生坐标范围时返回对应段落的诊断。 [TSC BLOCK](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=136) · [Zebra CPCL TEXT](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=159)

ESC/POS 和 ZPL 分别校验 EAN-13 两侧 11／7 倍模块宽度及 UPC-E 两侧 9／7 倍模块宽度的静区。ESC/POS 按这两个数值设置左边距和打印区域。ZPL 按条码旋转方向检查标签对应的两侧。 [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) · [Zebra ZPL 静区](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-font-barcodes-fonts-andbar-codes/c-zpl-font-barcodes-basic-format-bar-codes.html) · [GS1 条码尺寸](https://gs1.se/en/guides/how-to-guides/size-guide/)

当所选代码页无法编码 CPCL 段落文字或 TSPL PDF417 数据时，SDK 返回指向对应元素和字段的 `encoding` 诊断。失效作业的报文为空。

TSPL 标签预检和预览对 203、300 和 600 DPI 分别使用手册规定的每毫米 8、12 和 24 点。模板及原生表单使用相同的 `GAP` 和 `BLINE` 127 mm 上限。 [TSC SIZE](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=19) · [TSC GAP](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=21) · [TSC BLINE](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=27)

CPCL 编辑器支持以 `! UTILITIES` 或 `! U` 开始工具会话。标签会话接受四位小数的偏移和高度，生成的偏移从数字开始。`! USE-FORMAT` 和 `! UF` 的字段替换表单逐行发送替换值，并保留空行。 [Zebra 数值规则与工具会话](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=20) · [Zebra 标签会话](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=38) · [Zebra 文件字段替换](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=310)

CPCL 和 TSPL 的 PDF417 自动压缩预检会评估同一载荷中的数字、文字和二进制分段。强制字节模式继续按原始字节数计算，SDK 和编辑器生成的载荷保持原样。 [Zebra PDF417 压缩模式](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf#page=74) · [TSC PDF417](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=101)

ESC/POS Code 93 按长度发送 `00` 到 `7F` 的数据。ZPL 将扩展 ASCII 转为 `^BA` 所用的可打印字符对，并按转换后的符号宽度校验静区。编辑器原生字段可填写十六进制数据。四协议的 Code 93 预览按实际符号、两位校验码和终止条绘制。 [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) · [Zebra ^BA](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-ba.html)

TSPL `FILES` 的串口列表及 `RFID READ` 的数据通过响应窗口收齐。ZPL `^HV` 可按指定的回复起止字节收集多标签结果，支持 `^FH` 和自定义格式前缀、分隔符。含 `RFID READ` 或 `^HV` 的完整作业可用单条查询取得 `framing`，再把规则和完整作业一同传给 `sendAndReceive`。全量测试遍历所有默认有回包的表单，也检查 Epson 多块握手及握手中的 `NAK`。 [TSC FILES](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=171) · [TSC RFID](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf#page=401) · [Zebra ^HV](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands/r-zpl-hv.html)

本轮新增指令的真机证据标记为缺失。
