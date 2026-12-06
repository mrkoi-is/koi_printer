# 0.3.0 协议与属性能力表

“支持”表示已生成原生指令并有本地字节或行为验证，不代表已完成所有品牌固件的真机验证。未实现的类型或下列限制组合返回 `unsupported`；普通数据中的协议分隔符返回 `invalidText` 或 `invalidParameter`，chunks 为空。RawCommand / RawBytes 是独立的显式原生命令入口。

## 文档与元素

| 元素或属性 | ESC/POS | TSPL | CPCL |
|---|---|---|---|
| TicketDocument / TicketElement | 支持 | 文档类型错误 | 文档类型错误 |
| LabelDocument / LabelElement | 文档类型错误 | 支持，需要唯一首个 Setup | 支持，需要唯一首个 Setup |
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
| Setup 物理宽高 / DPI | 不适用 | 尺寸进入 SIZE；DPI 决定布局点数 | 尺寸与 DPI 进入会话头、PAGE-WIDTH |
| Setup gap / blackMark / continuous | 不适用 | GAP / BLINE / GAP 0 | 黑标和连续纸未验证，拒绝；间隙纸按设备已配置介质使用 FORM |
| Setup direction | 不适用 | forward / backward | 仅 forward；backward 拒绝 |
| Setup density / speed | 不适用 | DENSITY / SPEED | TONE / SPEED |
| Setup referenceX/Y | 不适用 | REFERENCE | 非零拒绝 |
| Setup codepage | 不适用 | CODEPAGE + 对应编码器 | ENCODING + 对应编码器 |
| PositionedText | 不适用 | x/y、font、0/90/180/270、x/yScale；bold=true 和非默认 fontSize 拒绝 | x/y、原生 font/fontSize、四种旋转、SETMAG、SETBOLD |
| PositionedBarcode | 不适用 | 类型、位置、高度、可读文字、方向、窄/宽参数 | H/V（0/90）、窄/宽参数、高度、BARCODE-TEXT；180/270 拒绝 |
| PositionedQR | 不适用 | 模块大小、纠错等级、四种旋转 | 模块大小、LA/MA/QA/HA 纠错级别；非零旋转拒绝 |
| Box | 不适用 | BOX | BOX |
| Reverse | 不适用 | REVERSE 矩形 | INVERSE-LINE，长度及厚度表达矩形 |
| Line / Diagonal | 不适用 | BAR / DIAGONAL | LINE，矩形条使用水平线及厚度 |
| LabelImage | 不适用 | BITMAP 二进制载荷 | EG 两位大写 ASCII hex 载荷 |
| Circle / Ellipse | 不适用 | 原生指令 | 未验证实现，拒绝 |
| BlockText | 不适用 | BLOCK，位置、尺寸、字体、旋转、缩放、space/align/fit | 软件换行生成 TEXT，旋转推进坐标；非零 align/fit 拒绝 |
| PDF417 | 不适用 | 宽高、位置、旋转、经校验的 option；非默认独立 errorLevel/columns/rows 拒绝 | columns/rows/errorLevel，H/V；自定义宽高、option、180/270 拒绝 |
| LabelPrint | 不适用 | copies / sets | copies 进入会话头；sets != 1 拒绝 |
| LabelBeep | 不适用 | BEEP level,interval | BEEP 持续时间；非零 level 拒绝 |
| LabelFeed / LabelCut | 不适用 | FEED / CUT | POSTFEED / CUT，切刀受 SDK 约束 |
| RawCommand | 不适用 | 显式指令 | 显式指令 |

## 编码与图像

文本代码页支持 GBK、PC437、PC850、PC860、PC863、PC865、WPC1252、PC866、PC852。Thai42 没有验证过的编码器，明确报错。标签还支持 UTF-8；单字节代码页支持 CP/PC 前缀或数字名称。GB18030 声明仅使用共同的 GBK 字符子集，不支持的字符拒绝，不生成伪造字节。

二维码数据与小票文本代码页分开。标准原生 QR 的默认数据为 UTF-8，可显式选 GBK 或原始字节。型号方言、固件 ECI 与扫描器解释仍需真机确认，不能从“传输成功”推导扫码正确。

图片先解码，在白底合成透明通道，再缩小、按 threshold 和 ditherMode 二值化。损坏图片失败，不静默跳过。graphics Function 112 的头部宽度为像素点数，载荷按行字节数计算，超过 16 位长度按整扫描行分块。输出在构造字节数组前检查 0..255。

## 预览边界

预览共享有效点宽、DPI、列布局和图像规范化，使用对应条码类型与 QR 数据/纠错等级。文字粗体、缩放及旋转由模型传入。内置字体字形、固件自动 QR 模式/版本、条码宽窄比例细节和机械进纸属于模拟范围；不承诺像素级等同实际纸张。未支持能力的原因在编辑器预览显示，打印流程同样拒绝该作业。

CPCL 的通用参考为 [Zebra CPCL for Link-OS](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/software/cpcl-link-os-pg-en.pdf)。厂商方言和具体硬件结论以单独验收记录为准，不将本地模拟扩大为设备兼容声明。

条码字符、长度与 CODABAR 起止字符规则参考 [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html)。普通 String 的 Code128 入口只支持自动/显式 B 集；其它集合及高级控制数据明确拒绝，避免把原生字节索引误当普通文本。标签 EAN/UPC/ITF 同样预检符号长度。
