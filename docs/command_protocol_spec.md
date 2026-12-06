# KoiPrinter 打印指令协议标准技术规范说明书

> **版本**：v1.0.0
> **更新时间**：2026-09-08
> **适用模块**：`koi_printer_command`, `koi_printer`, `koi_printer_editor`
> **状态**：正式发布 (Official Release)

---

## 1. 协议概述与架构体系

`KoiPrinter` 是一套跨平台、多协议的现代热敏与标签打印体系。系统采用**三层解耦架构**：

```mermaid
graph TD
    A[模板与排版层: KoiPrintDocument] --> B[协议编译渲染层: KoiCommandRenderer]
    B -->|KoiEscPosRenderer| C1[ESC/POS 字节流: 商用小票]
    B -->|KoiTsplRenderer| C2[TSPL 文本指令: 台式/工业标签]
    B -->|KoiCpclRenderer| C3[CPCL 文本指令: 移动便携标签]
    B -->|KoiPreviewRenderer| C4[Flutter Widget: 1:1 所见即所得预览]
    C1 --> D[传输通信层: KoiPrinterAdapter]
    C2 --> D
    C3 --> D
    D --> E[物理打印机: USB / BLE / Classic BT / Network]
```

### 1.1 支持协议总览

| 协议名称 | 典型应用场景 | 布局模式 | 字符编码 | 典型代表品牌 |
| :--- | :--- | :---: | :---: | :--- |
| **ESC/POS** | 收银小票、后厨客单、结账单 | 流式排版 (Flow Layout) | GBK / GB18030 | 爱普生 (Epson)、商米 (Sunmi)、佳博、得力 |
| **TSPL / TSPL2** | 快递面单、货架标签、资产铭牌 | 绝对坐标 (Absolute Coordinate) | GBK / GB18030 | 台湾半导体 (TSC)、佳博 (Gprinter)、汉印 (HPRT) |
| **CPCL** | 交警罚单、移动巡检、便携面单 | 坐标/行排版 (Line/Pos Layout) | GB18030 / GBK | 斑马 (Zebra)、汉印便携机、芝科 (ZK) |

---

## 2. ESC/POS 小票指令技术规范

ESC/POS 由爱普生定义，采用十六进制控制字符序列驱动。

### 2.1 核心控制指令字典

| 功能 | 指令 (Hex) | ASCII / 助记符 | 参数说明 | 规范说明 |
| :--- | :--- | :--- | :--- | :--- |
| **初始化** | `1B 40` | `ESC @` | 无 | 清除打印缓冲区，复位所有排版属性 |
| **选择代码页** | `1B 74 n` | `ESC t n` | `n=0..255` (默认 `255`: 简体中文/自定义) | 设置字符代码页 |
| **对齐方式** | `1B 61 n` | `ESC a n` | `n=0`: 左对齐<br>`n=1`: 居中<br>`n=2`: 右对齐 | 设置当前行的文本与图文对齐 |
| **加粗模式** | `1B 45 n` | `ESC E n` | `n=1`: 开启, `n=0`: 关闭 | 粗体强调 |
| **下划线** | `1B 2D n` | `ESC - n` | `n=0`: 无, `n=1`: 细线(1点), `n=2`: 粗线(2点) | 字符下划线 |
| **反白打印** | `1D 42 n` | `GS B n` | `n=1`: 开启, `n=0`: 关闭 | 黑底白字打印 |
| **字符缩放** | `1D 21 n` | `GS ! n` | $n = (w-1) \times 16 + (h-1)$<br>$w, h \in [1, 8]$ | 宽度与高度独立 1~8 倍等比/非等比放大 |
| **字体选择** | `1B 4D n` | `ESC M n` | `n=0`: Font A ($12\times24$)<br>`n=1`: Font B ($9\times17$) | 选择标准英文字体点阵 |
| **汉字模式开** | `1C 26` | `FS &` | 无 | 进入双字节汉字模式 |
| **汉字模式关** | `1C 2E` | `FS .` | 无 | 退出汉字模式，进入单字节 ASCII |
| **进纸 N 行** | `1B 64 n` | `ESC d n` | `n`: 走纸行数 ($0 \le n \le 255$) | 替代连续输出多个 LF |
| **切纸指令** | `1D 56 m` | `GS V m` | `m=48 ('0')`: 全切<br>`m=49 ('1')`: 半切 | 切刀动作（自动前置预走纸 `ESC d n` 越过切刀） |
| **蜂鸣器** | `1B 42 n t` | `ESC B n t` | `n`: 鸣叫次数 ($1\le n \le 9$)<br>`t`: 每次时长 ($t \times 50\text{ms}$) | 打印机蜂鸣提醒 |
| **开启钱箱** | `1B 70 m t1 t2` | `ESC p m t1 t2` | `m=0`: Pin 2, `m=1`: Pin 5<br>`t1=48, t2=48`: 脉冲时长 | 触发收银钱箱抽屉弹出 |
| **设置左边距** | `1D 4C nL nH` | `GS L nL nH` | $\text{Margin} = nL + nH \times 256$ 点 | 设置打印行左侧空白边距 |

### 2.2 二维码 (QR Code) 6 大兼容策略

由于市场上商用小票打印机固件极其碎片化，`KoiEscPosRenderer` 内置了行业最完善的 6 级 QR 码回退矩阵：

1. **`normal` (标准 GS ( k 指令)**:
   - 模块宽度: `1D 28 6B 03 00 31 43 size`
   - 纠错等级: `1D 28 6B 03 00 31 45 ecc` (L=48, M=49, Q=50, H=51)
   - 存储数据: `1D 28 6B pL pH 31 50 30 <data>`
   - 打印触发: `1D 28 6B 03 00 31 51 30`
2. **`legend` (老台式机分块发送)**:
   - 解决旧款商米/爱普生串口缓冲区溢出，以 20 字节分块分片写入数据，尾部触发。
3. **`original` (老便携紧凑格式)**:
   - 采用 `GS w size` + `GS k a 06 02 len 00 <data>`，适用于 2019 年前老款便携机。
4. **`zk` (芝科专用格式)**:
   - 采用 `GS Z 02` + `ESC Z 00 01 00 lenL lenH <data>`，支持原生 GBK 二维码编码。
5. **`img` (位图光栅化保底降级)**:
   - 由前端利用 `zxing2` 算法库将字符串转为纯黑白点阵，再以光栅位图指令输出，**兼容 100% 支持图片打印的热敏机**。
6. **`barcode` (一维码条码模式回退)**:
   - 硬件不支持二维码时自动转一维码 CODE128 输出。

### 2.3 图片光栅化与 Floyd-Steinberg 误差扩散算法

小票图片支持 3 种点阵发送模式：
- **Raster 光栅模式** (`GS v 0 0 xL xH yL yH <data>`): 现代主流模式，传输效率最高。
- **Graphics 新标准图形模式** (`GS ( L` FN 112 + FN 50): 遵从 ESC/POS 最新图形规范。
- **BitImage 列模式** (`ESC * 33 xL xH <data>`): 兼容极老款只支持 24 点双密度的打印机。

二值化算法：
- **阈值法 (`threshold`)**：像素灰度 $< 128$ 打黑点，适合清晰的 Logo、文本及矢量线条。
- **Floyd-Steinberg 误差扩散 (`floydSteinberg`)**：对灰度误差按邻域权重传播（右侧 $\frac{7}{16}$，左下 $\frac{3}{16}$，正下 $\frac{5}{16}$，右下 $\frac{1}{16}$），呈现丰富细腻的照片过渡阶调。

### 2.4 DLE EOT 实时状态查询与反解掩码

通过 [KoiEscPosStatusQuery](../koi_printer_command/lib/src/status/koi_escpos_status_query.dart) 发送实时轮询指令 `10 04 n`。

```
发送: 0x10 0x04 0x02  (查询离线原因)
响应: 1 字节状态 Byte
┌───┬───┬───┬───┬───┬───┬───┬───┐
│B7 │B6 │B5 │B4 │B3 │B2 │B1 │B0 │
└───┴───┴───┴───┴───┴───┴───┴───┘
      │   │       │   │
      │   │       │   └── 0x04: 1 = 纸仓盖开 (Cover Open)
      │   │       └────── 0x08: 1 = 进纸键被按下 (Feed Button Pressed)
      │   └────────────── 0x20: 1 = 纸尽 (Paper End / Out)
      └────────────────── 0x40: 1 = 发生综合错误 (Error Occurred)
```

- **错误状态 (`10 04 03`)**: `0x08` (切刀故障), `0x20` (不可恢复错误), `0x40` (自动恢复错误)。
- **纸张状态 (`10 04 04`)**: `0x0C` (纸将尽 Near-End), `0x60` (纸用尽 Paper Out)。

---

## 3. TSPL / TSPL2 标签指令技术规范

TSPL 采用 ASCII 文本行指令，以 `\r\n` 结尾，支持绝对坐标系。

### 3.1 画布与介质配置

```tspl
SIZE 40 mm, 30 mm         // 标签宽度与高度
GAP 2 mm, 0 mm             // 间隙纸间距 (黑标纸使用: BLINE 3 mm, 0 mm; 连续纸使用: GAP 0 mm, 0 mm)
DIRECTION 1               // 打印方向 (0: 正向, 1: 反向 180°)
DENSITY 8                 // 打印浓度 (0-15)
SPEED 4                   // 打印速度 (英寸/秒)
REFERENCE 0,0             // 坐标原点偏移
CODEPAGE UTF-8            // 字符集代码页
CLS                       // 清空打印机缓冲区 (必选)
```

### 3.2 图元排版指令集

| 指令语法 | 参数定义 | 示例说明 |
| :--- | :--- | :--- |
| **`TEXT x,y,"font",rot,x_mul,y_mul,"content"`** | 文本定位。<br>font: `"TSS24.BF2"` (24点汉字) / `"1"`~`"5"`<br>rot: 0/90/180/270<br>x_mul, y_mul: 1-10 缩放 | `TEXT 20,30,"TSS24.BF2",0,1,1,"顺丰速运"` |
| **`BLOCK x,y,w,h,"font",rot,x_mul,y_mul,space,align,fit,"content"`** | **多行段落排版 (自动折行)**。<br>w, h: 区域宽高<br>align: 0(左)/1(中)/2(右)/3(分散对齐)<br>fit: 0(保持)/1(自适应) | `BLOCK 10,50,300,100,"TSS24.BF2",0,1,1,2,0,0,"收件人地址：北京市海淀区中关村南大街1号"` |
| **`BARCODE x,y,"type",h,human,rot,narrow,wide,"data"`** | 一维条码。<br>type: `"128"`, `"39"`, `"93"`, `"EAN13"`<br>human: 0(无文字)/1(显示供人阅读文字) | `BARCODE 20,80,"128",60,1,0,2,2,"SF10023456789"` |
| **`QRCODE x,y,ecc,cell,mode,rot,"data"`** | 二维码。<br>ecc: L/M/Q/H<br>cell: 1-10 单元大小<br>mode: A (Auto) / M (Manual) | `QRCODE 20,160,M,6,A,0,"https://mrkoi.is"` |
| **`BOX x1,y1,x2,y2,thickness`** | 绘制矩形线框 | `BOX 10,10,390,290,2` |
| **`BAR x,y,width,height`** | 绘制填充实心黑块 / 直线 | `BAR 10,120,380,2` (横向分割线) |
| **`REVERSE x,y,width,height`** | 区域反白（黑底白字效果） | `REVERSE 10,10,100,40` |
| **`CIRCLE x,y,diameter,thickness`** | 绘制矢量圆 | `CIRCLE 50,50,40,2` |
| **`ELLIPSE x,y,width,height,thickness`** | 绘制矢量椭圆 | `ELLIPSE 100,50,80,40,2` |
| **`DIAGONAL x1,y1,x2,y2,thickness`** | 绘制斜线 | `DIAGONAL 10,10,100,100,2` |
| **`PDF417 x,y,w,h,rot,option,"data"`** | 绘制 PDF417 二维条码 | `PDF417 20,200,200,80,0,"DATA123"` |
| **`BITMAP x,y,widthBytes,heightPx,mode,<data>`** | 二进制光栅图像输出 | `BITMAP 20,20,25,100,0,<bytes>` |

### 3.3 执行与状态控制

```tspl
PRINT 1, 1                // 打印 1 份，共 1 套
CUT                       // 切刀切纸
FEED 50                   // 走纸 50 点
BEEP 2, 100               // 蜂鸣器 (注: TSC 官方规范为 SOUND 5,200)
```

---

## 4. CPCL 便携标签指令技术规范

CPCL 专为移动便携打印机设计，以 `!` 开头，行结构紧凑。

### 4.1 会话头与全局参数

```cpcl
! 0 200 200 400 1         // offset resX(水平DPI) resY(垂直DPI) height(点数) quantity(打印份数)
PAGE-WIDTH 384            // 纸张有效宽度点数 (如 48mm/58mm 对应 384 点)
ENCODING GB18030          // 字符编码
SPEED 3                   // 打印速度 (1-5)
TONE 100                  // 打印浓度 (0-200)
```

> [!IMPORTANT]
> **CPCL 会话头必须包含 5 个参数**：`! <offset> <resX> <resY> <height> <quantity>`。
> 若缺少 `resY`（如缩写为 4 参数 `! 0 200 height copies`），标准 CPCL 固件（如 Zebra、Honeywell、汉印等）会将第 3 参数解析为垂直 DPI，第 4 参数解析为高度（height = 1 dot），导致打印机仅打出 1 条细线便停止走纸！系统底层已基于设备配置的 `dpi` 自动输出完整 5 参数。

### 4.2 文本与多行自动折行算法

由于 CPCL 没有 TSPL 那样的一体化 `BLOCK` 指令，`KoiCpclRenderer` 内置了**字符宽度测算多行平滑折行算法**：

$$\text{LineCharWidth} = \begin{cases} 24 \times \text{xScale} & (\text{Char} > 255 \text{，中文字符}) \\ 12 \times \text{xScale} & (\text{Char} \le 255 \text{，ASCII 字符}) \end{cases}$$

当文本累计宽度超出目标 `width` 时自动截断换行，并依次输出带 Y 轴递增的 `TEXT` 指令：

```cpcl
SETMAG 1 1                // 设置字符宽高倍数
TEXT TSS24.BF2 0 10 20 第一行折行文本
TEXT TSS24.BF2 0 10 48 第二行折行文本
SETMAG 1 1                // 恢复倍数
```

> [!NOTE]
> **字体参数适配说明**：`TSS24.BF2` 为汉印、佳博等主流双模机型在 CPCL 下常用的 24 点阵中文字体名。若是原生海外纯 CPCL 机型（如 Zebra QLn/ZQ 系列），内置中文字体 ID 通常为数字（如 `55` 或 `0`），可在 `KoiLabelBlockTextElement(font: '55')` 中按需指定。

### 4.3 CPCL 条码、图元与打印触发

```cpcl
// 矩形框
BOX 10 10 300 200 2

// 直线与反白线
LINE 10 50 300 50 2
INVERSE-LINE 10 10 100 40

// 条形码
BARCODE 128 1 1 50 10 60 SF123456789

// 二维码
BARCODE QR 10 120 M 2 U 6
MA,https://mrkoi.is
ENDQR

// PDF417
PDF417 H 10 200 2 6 3 0 1 0
PDF417_DATA_STRING
ENDPDF417

// 位图输出
EG 25 100 10 10 <bytes>

// 打印触发 (必选)
FORM
PRINT
```

---

## 5. UI 预览层 (KoiPreviewRenderer) 映射对照表

预览层必须保证在手机/平板/PC 屏幕上与物理打印机达到 **1:1 像素级一致**：

| 数据模型元素 | ESC/POS 映射 | TSPL 映射 | CPCL 映射 | 预览层 Widget 映射 |
| :--- | :---: | :---: | :---: | :--- |
| `KoiTextElement` | 文本指令 | N/A | N/A | `Text` + 字体拉伸 `Transform.scale` (针对非等比拉伸) |
| `KoiTextRowElement` | 计算对齐输出 | N/A | N/A | `Row` + 权重 `Expanded(flex: col.ratio)` |
| `KoiQrCodeElement` | 6 策略解析 | N/A | N/A | `QrImageView` (qr_flutter 矢量渲染) |
| `KoiBarcodeElement` | `GS k` | N/A | N/A | `BarcodeWidget` (矢量 Code128 等) |
| `KoiDividerElement` | 字符填充行 | N/A | N/A | 字符重复计算渲染 `char * charsPerLine` |
| `KoiSpacerElement` | `ESC d n` | N/A | N/A | `SizedBox(height: lines * 18.0)` |
| `KoiCutElement` | `GS V` | N/A | N/A | ✂️ 视觉虚线裁剪分割符 |
| `KoiLabelSetupElement`| N/A | `SIZE/GAP` | `!/PAGE-WIDTH` | 容器外框自适应宽高 ($W_{mm} \times 3.78$) |
| `KoiPositionedTextElement` | N/A | `TEXT` | `TEXT` | `Positioned` + `Transform.rotate` + `Text` |
| `KoiLabelBlockTextElement`| N/A | `BLOCK` | 软件分行 `TEXT` | `Positioned` + `SizedBox` + `Text(softWrap: true)` |
| `KoiLabelCircleElement` | N/A | `CIRCLE` | 降级忽略 | `Positioned` + `BoxShape.circle` + `Border.all` |
| `KoiLabelEllipseElement`| N/A | `ELLIPSE` | 降级忽略 | `Positioned` + `Radius.elliptical` + `Border.all` |
| `KoiLabelDiagonalElement`| N/A | `DIAGONAL` | `LINE` | `Positioned` + `CustomPaint(_DiagonalPainter)` |
| `KoiLabelPdf417Element` | N/A | `PDF417` | `PDF417` | `Positioned` + `BarcodeWidget(Barcode.pdf417())` |
| `KoiLabelBoxElement` | N/A | `BOX` | `BOX` | `Positioned` + `BoxDecoration(border: Border.all)` |
| `KoiLabelLineElement` | N/A | `BAR` | `LINE` | `Positioned` + `Container(color: textColor)` |
| `KoiLabelReverseElement`| N/A | `REVERSE` | `INVERSE-LINE`| `Positioned` + `Container(color: textColor)` |
| `KoiLabelImageElement` | N/A | `BITMAP` | `EG` | `Positioned` + `Image.memory` (支持等比缩放) |

---

## 6. 硬件机型兼容矩阵与避坑指南

### 6.1 主流机型协议兼容一览

| 品牌 / 系列 | 推荐协议 | QR 码最佳策略 | 常见坑点与解决策略 |
| :--- | :---: | :---: | :--- |
| **佳博 (Gprinter) 台式小票机** (如 GP-58MB/80) | ESC/POS | `normal` | • 半角 `¥` (0xA5) 易导致打印机乱码固件卡死，系统已底层自动替换为全角 `￥` (U+FFE5)。<br>• 切纸前必须预留 5~6 行空白走纸 (`feedLines: 6`)，否则末尾文字会被切在切刀内侧。 |
| **佳博 (Gprinter) 标签机** (如 GP-3120TU) | TSPL | N/A | • 必须先发 `CLS` 清空缓冲区再发绘制指令。<br>• 每次打印完毕必须以 `PRINT 1` 闭环。 |
| **商米 (Sunmi) 台式/手持一体机** (如 T2, V2) | ESC/POS | `legend` 或 `img` | • 旧版商米对大尺寸原生 QR `GS ( k` 缓冲区分配不足，优先使用 `legend` (分块) 或 `img` (位图降级)。 |
| **汉印 (HPRT) 便携标签机** (如 HM-T300) | CPCL | N/A | • 会话头 `! 0 200 200 height copies` 必须完整带齐 5 个参数，且 `height` 必须根据内容严格计算，若过小会被直接截断。 |
| **得力 (Deli) 热敏小票/标签机** | ESC/POS / TSPL | `normal` | • 部分得力标签机不支持 `SOUND` 指令，使用 `BEEP` 兼容性最好。 |
| **芝科 (ZK) 系列打印机** (如 XT-423) | ESC/POS | `zk` | • 二维码使用专用 `GS Z` 格式，普通 `GS ( k` 无法识别。 |

### 6.2 蓝牙 BLE 传输 MTU 与流控规范

1. **MTU 分包限制**：
   - 低功耗蓝牙 (BLE) 协商后的典型有效数据载荷为 20~512 字节（默认 20 字节）。
   - 在发送大量光栅位图数据时，必须在传输层（`KoiBleAdapter`）以 MTU 步长（通常 180~240 字节）进行切片并配合微小延迟（10~20ms）流控，防止打印机蓝牙芯片丢包造成“花条”。
2. **连接超时与心跳**：
   - 经典蓝牙 (Classic BT / SPP) 维持持久 Socket；BLE 容易因信号衰减断开，建议在模板发送前校验连接状态。

### 6.3 ESC/POS 指令可读性与调试方案（Hex vs ASCII & 助记符解析器）

#### 6.3.1 底层二进制与文本表现的一致性原理
ESC/POS 协议在物理层面上本质是**纯二进制字节流 (`List<int>` / `Uint8List`)**。无论是用 16 进制记法（如 `[0x1B, 0x40]`）还是用 ASCII 符号记法（如 `ESC @`），在通过蓝牙/USB/网络 Socket 管道送入打印机固件时，硬件收到的物理电平序列完全相同（即 `00011011 01000000`）。

#### 6.3.2 为什么指令生成阶段坚持使用原生 Byte，而非 ASCII 字符串拼接？
1. **字符编码污染**：如果用通用字符串直接拼接，超出 0x7F 的控制码（如代码页选择 `0xFF`、状态查询掩码）在 Dart/UTF-8 编码下会被自动扩展为双字节（如 `0xC3 0xBF`），从而彻底破坏打印机指令结构。
2. **零字节截断风险**：许多控制参数要求传输数值 `0`（如靠左对齐 `ESC a 0`、取消粗体 `ESC E 0`），使用 C 语言驱动底层或以 `\0` 字符串传输时极易被作为字符串结束符截断。
3. **数值参数与字符参数的混淆**：例如对齐指令 `ESC a n` 中，$n=1$ 是二进制数值 `0x01`，若误写为 ASCII 字符 `'1'`（0x31），打印机将判定为非法参数而失效。

#### 6.3.3 兼顾性能与可读性：`KoiEscPosDisassembler` 反汇编解析器
为了在**保障生产运行期原始字节安全性与极致性能**的同时，解决排查问题时“16 进制原始数据难以阅读”的痛点，`koi_printer_command` 提供了开箱即用的字节反汇编器：

```dart
import 'package:koi_printer_command/koi_printer_command.dart';

// 1. 渲染小票并扁平化协议分块，获得原始字节
final chunks = const KoiEscPosRenderer().render(ticketDoc);
final bytes = chunks.expand((chunk) => chunk).toList();

// 2. 一键反汇编为人类可读的助记符与中文说明
final dump = KoiEscPosDisassembler.disassemble(bytes);
print(dump);

// 3. 亦可获取结构化的指令对象列表用于自动化测试或日志分析
final instructions = KoiEscPosDisassembler.parse(bytes);
for (final ins in instructions) {
  print('${ins.mnemonic} -> ${ins.description}');
}
```

**反汇编输出示例**：
```text
[0000] 1B 40            | [ESC @]              初始化打印机 (Initialize)
[0002] 1B 61 01         | [ESC a 1]            对齐方式: 居中 (Center)
[0005] 1D 21 11         | [GS ! 17]            字符倍宽倍高: 宽高各放大 2x
[0008] D2 BB C6 B7      | "一品香茗"           打印文本 (8 字节)
[0016] 0A               | [LF]                 换行 (Line Feed)
[0017] 1D 56 00         | [GS V 0]             执行切纸: 全切 (Full Cut)
```

---

## 7. 结语与维护指南

任何新增打印元素需遵循如下扩展闭环：
1. 在 `koi_print_element.dart` 中定义不可变不可空数据模型（继承 `KoiTicketElement` 或 `KoiLabelElement`）；
2. 在 `koi_json_serialization.dart` 补充双向序列化单元测试；
3. 在对应的 Renderer（`KoiEscPosRenderer` / `KoiTsplRenderer` / `KoiCpclRenderer`）中编写指令转译；
4. 在 `KoiPreviewRenderer` 中提供对应的 Flutter Widget 视觉展现；
5. 在 `command_protocol_spec.md` 中同步登记指令技术规范。
