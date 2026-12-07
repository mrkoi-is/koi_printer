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
| Ticket QR normal | UTF-8 默认、GBK 或 rawData，纠错等级和模块大小 | 不适用 | 不适用 |
| Ticket QR legend / original | 保留原生方言；original 负载最多 255 字节 | 不适用 | 不适用 |
| Ticket QR zk | 仅明确 GBK；不兼容编码报错 | 不适用 | 不适用 |
| Ticket QR img | 明确选择的栅格 QR；GBK/rawData 未实现并报错 | 不适用 | 不适用 |
| Ticket QR barcode | 历史 1D 条码替代策略；仅 253 字节内无控制前缀的可打印 ASCII，固定尺寸/无 QR 纠错；非 QR 输出 | 不适用 | 不适用 |
| Ticket Barcode | 码制、ASCII、长度、Code128 自动/显式 B 前缀和尺寸校验；A/C 与高级控制数据走显式 RawBytes | 不适用 | 不适用 |
| TicketImage | raster / graphics / bitImage；统一图像处理 | 不适用 | 不适用 |
| Beep / Cut / CashDrawer | 支持；切刀能力受 SDK 约束 | 不适用 | 不适用 |
| RawBytes | 显式 0..255 字节 | 不适用 | 不适用 |
| ForEach | SDK 递归展开，command 拒绝未展开元素 | SDK 递归展开 | SDK 递归展开 |
| Setup 物理宽高 / DPI | 不适用 | SIZE 使用毫米，DPI 决定布局点数 | 物理 DPI 用于计算点数，Link-OS 会话头使用 `200 200` |
| Setup gap / blackMark / continuous | 不适用 | GAP / BLINE / GAP 0 | 黑标和连续纸未验证，拒绝；间隙纸按设备已配置介质使用 FORM |
| Setup direction | 不适用 | forward / backward | 仅 forward；backward 拒绝 |
| Setup density / speed | 不适用 | DENSITY / SPEED | TONE / SPEED |
| Setup referenceX/Y | 不适用 | REFERENCE | 非零拒绝 |
| Setup codepage | 不适用 | 使用 TSC 原生 CODEPAGE 值，GBK 默认发 936 | GBK/GB18030、UTF-8 和 CP850 使用已核对的命令 |
| PositionedText | 不适用 | x/y、font、0/90/180/270、x/yScale；bold=true 和非默认 fontSize 拒绝 | x/y、原生 font/fontSize、四种旋转、SETMAG、SETBOLD |
| PositionedBarcode | 不适用 | 类型别名转为原生命令值，保留宽窄条点数 | H/V（0/90），宽窄条点数转换为原生比例代码，180/270 拒绝 |
| PositionedQR | 不适用 | 模块大小、纠错等级、四种旋转 | 模块大小、LA/MA/QA/HA 纠错级别；非零旋转拒绝 |
| Box | 不适用 | BOX | BOX |
| Reverse | 不适用 | REVERSE 矩形 | INVERSE-LINE，长度及厚度表达矩形 |
| Line / Diagonal | 不适用 | BAR / DIAGONAL | LINE，矩形条使用水平线及厚度 |
| LabelImage | 不适用 | BITMAP 默认使用 TSC 的零位为黑，行末按白色填充 | EG 两位大写 ASCII hex 载荷 |
| Circle / Ellipse | 不适用 | 原生指令 | 未验证实现，拒绝 |
| BlockText | 不适用 | BLOCK，位置、尺寸、字体、旋转、缩放、space/align/fit | 软件换行生成 TEXT，旋转推进坐标；非零 align/fit 拒绝 |
| PDF417 | 不适用 | 宽高、位置、旋转和经校验的 option，独立高级参数仍需转换 | `BARCODE PDF-417` / `VBARCODE PDF-417` 至 `ENDPDF`，自定义宽高、option、180/270 拒绝 |
| LabelPrint | 不适用 | `PRINT sets,copies` | copies 进入各自会话头，sets 必须为 1 |
| LabelBeep | 不适用 | `SOUND level,interval` | BEEP 持续时间，非零 level 拒绝 |
| LabelFeed / LabelCut | 不适用 | FEED / CUT | POSTFEED，旧式 CUT 仅在明确启用后写入 PRINT 前 |
| RawCommand | 不适用 | 显式指令 | 显式指令 |

## ZPL II 物流标签

| 元素或属性 | 支持及诊断 |
|---|---|
| 标签设置与页 | 单一首部 Setup，203 dpi 使用 8 点/mm，300 dpi 使用 12 点/mm。每个版面页输出独立格式。设备幅宽用于预检。SDK 检查模板与设备分辨率。 |
| 定位文字与段落 | 指令包支持原生 ASCII。Flutter SDK 将中文、加粗、缩放、旋转和定宽段落渲染为单色图形。预览复用相同字形和点阵。 |
| 一维码 | Code 128、Code 39、Code 93、EAN-8/13、UPC-A/E、Codabar、ITF。按各码制校验字符、长度、校验位和可表达的宽高参数。 |
| QR 与 PDF417 | 正向 ASCII QR 使用原生命令，旋转或非 ASCII QR 使用带静区的 UTF-8 位图。PDF417 校验模块尺寸、行列与纠错参数。 |
| 线框、图形与反白 | 矩形、横竖线、圆、椭圆、斜线和按绘制顺序应用的区域反白。 |
| 图片 | 规范化透明度、阈值与抖动，再用 `^GFA` 打包。每行末尾按白色补齐，按字段容量拆分。 |
| 分页与份数 | 底层标签份数使用 `^PQ`。结构化 SDK 作业沿用队列的份数规则。完整的显式原始 ZPL 格式自行控制份数。 |
| 设备控制 | 切刀、蜂鸣、额外走纸和机型专属介质设置返回诊断。真机补验以设备配置为准。 |

协议参考 [Zebra ZPL II 指令表](https://docs.zebra.com/us/en/printers/software/zpl-pg/c-zpl-zpl-commands.html)。

## 编码与图像

文本编码器覆盖 GBK、PC437、PC850、PC860、PC863、PC865、WPC1252、PC866、PC852，标签还可使用 UTF-8。每种协议只发已验证的代码页选择命令。GB18030 使用与 GBK 共有的字符子集。CPCL 模板的默认中文字体需要设备提供 `GBUNSG24.CPF`，也可显式选择设备内置的 CPCL 字体。

二维码数据与小票文本代码页分开。标准原生 QR 的默认数据为 UTF-8，可显式选 GBK 或原始字节。标准和分片 QR 打印流不请求尺寸回包。可打印宽度预检包含标准扫码留白。型号方言、固件 ECI 和扫描结果需单独验收。

图片先解码，在白底合成透明通道，再缩小、按 threshold 和 ditherMode 二值化。损坏图片失败，不静默跳过。graphics Function 112 的头部宽度为像素点数，载荷按行字节数计算，超过 16 位长度按整扫描行分块。输出在构造字节数组前检查 0..255。

## 预览边界

预览共享有效点宽、DPI、列布局和图像规范化，使用对应条码类型与 QR 数据/纠错等级。文字粗体、缩放及旋转由模型传入。内置字体字形、固件自动 QR 模式/版本、条码宽窄比例细节和机械进纸属于模拟范围；不承诺像素级等同实际纸张。未支持能力的原因在编辑器预览显示，打印流程同样拒绝该作业。

CPCL 的通用参考为 [Zebra CPCL for Link-OS](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf)。厂商方言和具体硬件结论以单独验收记录为准，不将本地模拟扩大为设备兼容声明。

TSPL 的位图、代码页、条码、份数和蜂鸣参数参考 [TSC TSPL/TSPL2 编程手册](https://fs.tscprinters.com/system/files/31-0000001-00_tspl_tspl2_programming_3_0.pdf)。

条码字符、长度与 CODABAR 起止字符规则参考 [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html)。普通 String 的 Code128 入口只支持自动/显式 B 集；其它集合及高级控制数据明确拒绝，避免把原生字节索引误当普通文本。标签 EAN/UPC/ITF 同样预检符号长度。
