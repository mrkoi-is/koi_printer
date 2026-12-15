import 'dart:typed_data';

import 'package:koi_printer_command/src/model/koi_types.dart';

const _koiUnchanged = Object();

// ═══════════════════════════════════════════════════════════
// 小票元素 (ESC/POS 流式布局) — Ticket Elements
// ═══════════════════════════════════════════════════════════

/// 基础打印元素
sealed class KoiPrintElement {}

/// 小票打印元素基类 (sealed)。
sealed class KoiTicketElement implements KoiPrintElement {
  const KoiTicketElement();
}

/// 文本元素。
/// Single-line text with styling.
class KoiTextElement extends KoiTicketElement {
  /// 创建一个文本打印元素。
  /// [text] 必须提供，其余属性有默认样式。
  const KoiTextElement({
    required this.text,
    this.size = KoiTextSize.size1,
    this.widthSize,
    this.heightSize,
    this.align = KoiTextAlign.left,
    this.bold = false,
    this.reverse = false,
    this.underline = false,
    this.underlineStyle = KoiUnderlineStyle.none,
    this.font = KoiFontType.fontA,
  });

  /// 要打印的具体文本内容。
  final String text;

  /// 等比缩放大小 (宽高相同)。如果 [widthSize] 或 [heightSize] 非 null,
  /// 则使用独立宽高; 否则使用此字段。
  final KoiTextSize size;

  /// 独立宽度缩放 (1-8)。null 时使用 [size]。
  final KoiTextSize? widthSize;

  /// 独立高度缩放 (1-8)。null 时使用 [size]。
  final KoiTextSize? heightSize;

  /// 文本的对齐方式（左、中、右）。
  final KoiTextAlign align;

  /// 是否加粗。
  final bool bold;

  /// 是否反白打印（黑底白字）。
  final bool reverse;

  /// 是否下划线。优先使用 [underlineStyle]。
  final bool underline;

  /// 下划线样式 (细/粗)。优先级高于 [underline]。
  final KoiUnderlineStyle underlineStyle;

  /// 字体类型 (Font A/B)。
  final KoiFontType font;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiTextElement copyWith({
    String? text,
    KoiTextSize? size,
    bool clearWidthSize = false,
    Object? widthSize = _koiUnchanged,
    bool clearHeightSize = false,
    Object? heightSize = _koiUnchanged,
    KoiTextAlign? align,
    bool? bold,
    bool? reverse,
    bool? underline,
    KoiUnderlineStyle? underlineStyle,
    KoiFontType? font,
  }) => KoiTextElement(
    text: text ?? this.text,
    size: size ?? this.size,
    widthSize: clearWidthSize
        ? null
        : identical(widthSize, _koiUnchanged)
        ? this.widthSize
        : widthSize as KoiTextSize?,
    heightSize: clearHeightSize
        ? null
        : identical(heightSize, _koiUnchanged)
        ? this.heightSize
        : heightSize as KoiTextSize?,
    align: align ?? this.align,
    bold: bold ?? this.bold,
    reverse: reverse ?? this.reverse,
    underline: underline ?? this.underline,
    underlineStyle: underlineStyle ?? this.underlineStyle,
    font: font ?? this.font,
  );
}

/// 文本列定义。
class KoiTextColumn {
  /// 创建文本列，用于多列排版。
  const KoiTextColumn({
    required this.text,
    this.ratio = 1,
    this.align = KoiTextAlign.left,
    this.bold = false,
    this.containsChinese = true,
  });

  /// 要打印的具体文本内容。
  final String text;

  /// 列所占宽度的比例（权重）。
  final int ratio;

  /// 文本的对齐方式（左、中、右）。
  final KoiTextAlign align;

  /// 是否加粗。
  final bool bold;

  /// 标识此列是否包含中文字符，用于精确计算对齐空格。
  final bool containsChinese;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiTextColumn copyWith({
    String? text,
    int? ratio,
    KoiTextAlign? align,
    bool? bold,
    bool? containsChinese,
  }) => KoiTextColumn(
    text: text ?? this.text,
    ratio: ratio ?? this.ratio,
    align: align ?? this.align,
    bold: bold ?? this.bold,
    containsChinese: containsChinese ?? this.containsChinese,
  );
}

/// 多列文本行元素。
class KoiTextRowElement extends KoiTicketElement {
  /// 创建多列文本行元素。
  const KoiTextRowElement({required this.columns});

  /// 包含的具体列定义列表。
  final List<KoiTextColumn> columns;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiTextRowElement copyWith({List<KoiTextColumn>? columns}) =>
      KoiTextRowElement(columns: columns ?? this.columns);
}

/// QR 码元素 (流式, 带对齐)。
/// KoiQrCodeElement.
class KoiQrCodeElement extends KoiTicketElement {
  /// 创建一个二维码打印元素。
  const KoiQrCodeElement({
    required this.data,
    KoiQrEncoding? encoding,
    bool? encodingExplicit,
    this.rawData,
    this.size = KoiQrSize.size6,
    KoiQrRenderStrategy? strategy,
    bool? strategyExplicit,
    this.correction = KoiQrCorrection.medium,
    this.align = KoiTextAlign.center,
  }) : encoding = encoding ?? KoiQrEncoding.utf8,
       encodingExplicit = encodingExplicit ?? (encoding != null),
       strategy = strategy ?? KoiQrRenderStrategy.normal,
       strategyExplicit = strategyExplicit ?? (strategy != null);

  /// 包含的字符串数据。
  final String data;

  /// Payload encoding, independent of the printer text code page.
  final KoiQrEncoding encoding;

  /// Whether encoding was explicitly chosen instead of resolved from a model.
  final bool encodingExplicit;

  /// Explicit bytes override textual data.
  final List<int>? rawData;

  /// 二维码的放大倍数（尺寸）。
  final KoiQrSize size;

  /// 指定二维码的渲染策略，处理硬件兼容性。
  final KoiQrRenderStrategy strategy;

  /// Distinguishes explicit standard QR from an automatic device default.
  final bool strategyExplicit;

  /// 二维码的纠错级别。
  final KoiQrCorrection correction;

  /// 文本的对齐方式（左、中、右）。
  final KoiTextAlign align;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiQrCodeElement copyWith({
    String? data,
    KoiQrEncoding? encoding,
    bool? encodingExplicit,
    Object? rawData = _koiUnchanged,
    KoiQrSize? size,
    KoiQrRenderStrategy? strategy,
    bool? strategyExplicit,
    KoiQrCorrection? correction,
    KoiTextAlign? align,
  }) => KoiQrCodeElement(
    data: data ?? this.data,
    encoding: encoding ?? this.encoding,
    encodingExplicit:
        encodingExplicit ?? (encoding != null || this.encodingExplicit),
    rawData: identical(rawData, _koiUnchanged)
        ? this.rawData
        : rawData as List<int>?,
    size: size ?? this.size,
    strategy: strategy ?? this.strategy,
    strategyExplicit:
        strategyExplicit ?? (strategy != null || this.strategyExplicit),
    correction: correction ?? this.correction,
    align: align ?? this.align,
  );
}

/// 条码元素 (流式, 带对齐)。
class KoiBarcodeElement extends KoiTicketElement {
  /// 创建一条条形码元素。
  const KoiBarcodeElement({
    required this.data,
    this.type = KoiBarcodeType.code128,
    this.height = 60,
    this.width = 2,
    this.align = KoiTextAlign.center,
    this.textPosition = KoiBarcodeTextPosition.below,
    this.font = KoiFontType.fontA,
  });

  /// 包含的字符串数据。
  final String data;

  /// 条码类型（如 CODE128, UPC 等）。
  final KoiBarcodeType type;

  /// 高度 (点数)。
  final int height;

  /// 宽度 (点数)。
  final int width;

  /// 文本的对齐方式（左、中、右）。
  final KoiTextAlign align;

  /// 文本显示位置（条码下方、上方或隐藏）。
  final KoiBarcodeTextPosition textPosition;

  /// 条码附带文字的字体。
  final KoiFontType font;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiBarcodeElement copyWith({
    String? data,
    KoiBarcodeType? type,
    int? height,
    int? width,
    KoiTextAlign? align,
    KoiBarcodeTextPosition? textPosition,
    KoiFontType? font,
  }) => KoiBarcodeElement(
    data: data ?? this.data,
    type: type ?? this.type,
    height: height ?? this.height,
    width: width ?? this.width,
    align: align ?? this.align,
    textPosition: textPosition ?? this.textPosition,
    font: font ?? this.font,
  );
}

/// 图片元素 (小票, 流式, 带对齐)。
class KoiTicketImageElement extends KoiTicketElement {
  /// 创建一张用于小票的图像打印元素。
  const KoiTicketImageElement({
    required this.imageBytes,
    this.width,
    this.align = KoiTextAlign.center,
    this.renderMode = KoiImageRenderMode.raster,
    this.ditherMode = KoiImageDitherMode.threshold,
    this.threshold = KoiDitherThreshold.defaultValue,
  });

  /// 图像的字节数据 (通常为 PNG/JPEG 等标准格式的二进制)。
  final Uint8List imageBytes;

  /// 最大打印点宽，只缩小不放大；小票默认纸宽，标签默认原图宽。
  final int? width;

  /// 文本的对齐方式（左、中、右）。
  final KoiTextAlign align;

  /// 打印渲染模式（如光栅模式等）。
  final KoiImageRenderMode renderMode;

  /// 图像二值化模式。
  /// 默认为简单阈值; 照片建议用 floydSteinberg。
  final KoiImageDitherMode ditherMode;

  /// 阈值二值化的临界值 (0-255)。
  /// 阈值及抖动模式共同决定规范化图像。
  /// 默认 128。简单阈值模式仅打印亮度低于该值的像素，调高会增加黑点。
  final int threshold;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiTicketImageElement copyWith({
    Uint8List? imageBytes,
    Object? width = _koiUnchanged,
    KoiTextAlign? align,
    KoiImageRenderMode? renderMode,
    KoiImageDitherMode? ditherMode,
    int? threshold,
  }) => KoiTicketImageElement(
    imageBytes: imageBytes ?? this.imageBytes,
    width: identical(width, _koiUnchanged) ? this.width : width as int?,
    align: align ?? this.align,
    renderMode: renderMode ?? this.renderMode,
    ditherMode: ditherMode ?? this.ditherMode,
    threshold: threshold ?? this.threshold,
  );
}

/// 分隔线元素。
/// KoiDividerElement.
class KoiDividerElement extends KoiTicketElement {
  /// 创建一条分割线。
  const KoiDividerElement({this.char = '-'});

  /// 用于填充分割线的单个字符（默认是 '-'）。
  final String char;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiDividerElement copyWith({String? char}) =>
      KoiDividerElement(char: char ?? this.char);
}

/// 空行元素。
class KoiSpacerElement extends KoiTicketElement {
  /// 创建一个用来输出空白行的元素。
  const KoiSpacerElement({this.lines = 1});

  /// 具体的空白行数。
  final int lines;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiSpacerElement copyWith({int? lines}) =>
      KoiSpacerElement(lines: lines ?? this.lines);
}

/// 切纸元素。
class KoiCutElement extends KoiTicketElement {
  /// 创建切纸指令元素。
  const KoiCutElement({this.mode = KoiCutMode.full, this.feedLines = 6});

  /// 切纸模式 (全切或半切)。
  final KoiCutMode mode;

  /// 切纸前自动走纸行数。
  /// 打印头与切刀之间存在物理距离, 需要先走纸若干行, 确保内容完全越过切刀位置后再切。
  /// 设为 0 表示不自动走纸 (调用方需自行控制)。
  final int feedLines;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiCutElement copyWith({KoiCutMode? mode, int? feedLines}) => KoiCutElement(
    mode: mode ?? this.mode,
    feedLines: feedLines ?? this.feedLines,
  );
}

/// 蜂鸣器元素。
class KoiBeepElement extends KoiTicketElement {
  /// 创建蜂鸣器提示音元素。
  const KoiBeepElement({this.count = 3, this.durationMs = 100});

  /// 响铃次数。
  final int count;

  /// 每次响铃的持续时间（毫秒）。
  final int durationMs;

  /// Effective ESC B repeat count after applying device limits.
  int get escPosCount => count.clamp(1, 9);

  /// Effective ESC B duration in units of 50 milliseconds.
  int get escPosDurationUnits => (durationMs / 50).round().clamp(1, 9);

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiBeepElement copyWith({int? count, int? durationMs}) => KoiBeepElement(
    count: count ?? this.count,
    durationMs: durationMs ?? this.durationMs,
  );
}

/// 钱箱元素。
class KoiCashDrawerElement extends KoiTicketElement {
  /// 创建开钱箱指令元素。
  const KoiCashDrawerElement({this.pin = KoiCashDrawerPin.pin2});

  /// 触发开箱的针脚定义。
  final KoiCashDrawerPin pin;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiCashDrawerElement copyWith({KoiCashDrawerPin? pin}) =>
      KoiCashDrawerElement(pin: pin ?? this.pin);
}

/// 左边距元素 — 设置打印区域左边距 (GS L)。
class KoiLeftMarginElement extends KoiTicketElement {
  /// 创建一个左边距指令。
  const KoiLeftMarginElement({this.dots = 0});

  /// 左边距 (点数)。0 = 重置为无边距。
  final int dots;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLeftMarginElement copyWith({int? dots}) =>
      KoiLeftMarginElement(dots: dots ?? this.dots);
}

/// 原始字节元素 — 直接注入 ESC/POS 字节流。
class KoiRawBytesElement extends KoiTicketElement {
  /// 创建原始字节元素。
  const KoiRawBytesElement(this.bytes);

  /// 原始字节序列, 原封不动注入打印数据流。
  final List<int> bytes;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiRawBytesElement copyWith({List<int>? bytes}) =>
      KoiRawBytesElement(bytes ?? this.bytes);
}

/// 小票模板循环元素。
class KoiTicketForEachElement extends KoiTicketElement {
  /// 创建小票模板循环元素。
  const KoiTicketForEachElement({
    required this.listKey,
    required this.templates,
  });

  /// 绑定到模板数据的列表字段名（如 "items"）。
  final String listKey;

  /// 循环体内需要渲染的子元素模板。
  final List<KoiTicketElement> templates;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiTicketForEachElement copyWith({
    String? listKey,
    List<KoiTicketElement>? templates,
  }) => KoiTicketForEachElement(
    listKey: listKey ?? this.listKey,
    templates: templates ?? this.templates,
  );
}

// ═══════════════════════════════════════════════════════════
// 标签元素 (TSPL/CPCL 坐标定位布局) — Label Elements
// ═══════════════════════════════════════════════════════════

/// 标签打印元素基类 (sealed)。
sealed class KoiLabelElement implements KoiPrintElement {
  const KoiLabelElement();
}

/// 标签初始化元素 — 设置标签尺寸和间距。
class KoiLabelSetupElement extends KoiLabelElement {
  /// 创建标签初始化元素。
  const KoiLabelSetupElement({
    required this.widthMm,
    required this.heightMm,
    this.gapMm = 2,
    this.dpi = 203,
    this.density,
    this.speed,
    this.referenceX = 0,
    this.referenceY = 0,
    this.codepage,
    this.direction = KoiLabelDirection.forward,
    this.paperType = KoiLabelPaperType.gap,
    this.blackMarkMm = 0,
    this.zplBarcodeHeight,
    this.zplPrintSpeed,
    this.zplSlewSpeed,
    this.zplBackfeedSpeed,
    this.cpclSensor,
    this.cpclSensorThreshold,
  });

  /// 标签纸宽度（毫米）。
  final int widthMm;

  /// 标签纸高度（毫米）。
  final int heightMm;

  /// 标签纸间距（毫米）。仅在 paperType == gap 时生效。
  final int gapMm;

  /// 打印机分辨率 (默认203)。
  final int dpi;

  /// TSPL 打印浓度 (0–15) 或 CPCL 浓度调整 (−100–200)。
  final int? density;

  /// TSPL 打印速度（英寸/秒）或 CPCL 速度等级 (0–5)。
  final double? speed;

  /// X 轴起始坐标偏移量。
  final int referenceX;

  /// Y 轴起始坐标偏移量。
  final int referenceY;

  /// 字符集代码页。
  final String? codepage;

  /// 打印方向 (TSPL DIRECTION 标准指令)。
  final KoiLabelDirection direction;

  /// 纸张类型 (TSPL 标准: GAP / BLINE / 连续纸)。
  final KoiLabelPaperType paperType;

  /// 黑标高度（毫米）。仅在 paperType == blackMark 时生效。
  final int blackMarkMm;

  /// ZPL 一维条码的 ^BY 默认高度（点）。仅显式选择继承的条码使用。
  final int? zplBarcodeHeight;

  /// ZPL ^PR 打印速度代号，取自 [koiZplPrintSpeeds]。留空省略。
  final String? zplPrintSpeed;

  /// ZPL ^PR 空白走纸速度代号，取自 [koiZplFeedSpeeds]。留空省略。
  final String? zplSlewSpeed;

  /// ZPL ^PR 回退速度代号，取自 [koiZplFeedSpeeds]。留空省略。
  final String? zplBackfeedSpeed;

  /// 是否为标签显式指定了至少一个 ZPL 速度参数。
  bool get hasZplPrintRate =>
      zplPrintSpeed?.isNotEmpty == true ||
      zplSlewSpeed?.isNotEmpty == true ||
      zplBackfeedSpeed?.isNotEmpty == true;

  /// CPCL media detection. Null leaves the current printer setting unchanged.
  final KoiCpclSensor? cpclSensor;

  /// Optional CPCL threshold in dots mode (0–255). Zero is an explicit value.
  final int? cpclSensorThreshold;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelSetupElement copyWith({
    int? widthMm,
    int? heightMm,
    int? gapMm,
    int? dpi,
    Object? density = _koiUnchanged,
    Object? speed = _koiUnchanged,
    int? referenceX,
    int? referenceY,
    Object? codepage = _koiUnchanged,
    KoiLabelDirection? direction,
    KoiLabelPaperType? paperType,
    int? blackMarkMm,
    Object? zplBarcodeHeight = _koiUnchanged,
    Object? zplPrintSpeed = _koiUnchanged,
    Object? zplSlewSpeed = _koiUnchanged,
    Object? zplBackfeedSpeed = _koiUnchanged,
    Object? cpclSensor = _koiUnchanged,
    Object? cpclSensorThreshold = _koiUnchanged,
  }) => KoiLabelSetupElement(
    widthMm: widthMm ?? this.widthMm,
    heightMm: heightMm ?? this.heightMm,
    gapMm: gapMm ?? this.gapMm,
    dpi: dpi ?? this.dpi,
    density: identical(density, _koiUnchanged) ? this.density : density as int?,
    speed: identical(speed, _koiUnchanged) ? this.speed : speed as double?,
    referenceX: referenceX ?? this.referenceX,
    referenceY: referenceY ?? this.referenceY,
    codepage: identical(codepage, _koiUnchanged)
        ? this.codepage
        : codepage as String?,
    direction: direction ?? this.direction,
    paperType: paperType ?? this.paperType,
    blackMarkMm: blackMarkMm ?? this.blackMarkMm,
    cpclSensor: identical(cpclSensor, _koiUnchanged)
        ? this.cpclSensor
        : cpclSensor as KoiCpclSensor?,
    cpclSensorThreshold: identical(cpclSensorThreshold, _koiUnchanged)
        ? this.cpclSensorThreshold
        : cpclSensorThreshold as int?,
    zplPrintSpeed: identical(zplPrintSpeed, _koiUnchanged)
        ? this.zplPrintSpeed
        : zplPrintSpeed as String?,
    zplSlewSpeed: identical(zplSlewSpeed, _koiUnchanged)
        ? this.zplSlewSpeed
        : zplSlewSpeed as String?,
    zplBackfeedSpeed: identical(zplBackfeedSpeed, _koiUnchanged)
        ? this.zplBackfeedSpeed
        : zplBackfeedSpeed as String?,
    zplBarcodeHeight: identical(zplBarcodeHeight, _koiUnchanged)
        ? this.zplBarcodeHeight
        : zplBarcodeHeight as int?,
  );
}

/// 坐标定位文本元素。
/// KoiPositionedTextElement.
class KoiPositionedTextElement extends KoiLabelElement {
  /// 创建坐标定位文本元素。
  const KoiPositionedTextElement({
    required this.x,
    required this.y,
    required this.text,
    this.tsplDeviceExpression = false,
    this.tsplAlignment,
    this.fontSize = 24,
    this.font = 'TSS24.BF2',
    this.rotation = 0,
    this.xScale = 1,
    this.yScale = 1,
    this.bold = false,
  });

  /// 起始 X 坐标。
  final int x;

  /// 起始 Y 坐标。
  final int y;

  /// 要打印的具体文本内容。
  final String text;

  /// If true, [text] is a TSPL device expression such as `@1` or
  /// `"Label " + @2 + @YEAR`. Literal text, including `@1`, is the default.
  final bool tsplDeviceExpression;

  /// Optional native TSPL TEXT alignment. Null omits the operand, 0 and 1
  /// align left, 2 centers and 3 aligns right at the specified origin.
  final int? tsplAlignment;

  /// 字体大小（TSPL通常为字高，CPCL根据字体变化）。
  final int fontSize;

  /// 字体族名称 (例如 "TSS24.BF2")。
  final String font;

  /// 文本旋转角度（0, 90, 180, 270）。
  final int rotation;

  /// X轴缩放比例 (1-10)。
  final int xScale;

  /// Y轴缩放比例 (1-10)。
  final int yScale;

  /// 是否加粗。
  final bool bold;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiPositionedTextElement copyWith({
    int? x,
    int? y,
    String? text,
    bool? tsplDeviceExpression,
    Object? tsplAlignment = _koiUnchanged,
    int? fontSize,
    String? font,
    int? rotation,
    int? xScale,
    int? yScale,
    bool? bold,
  }) => KoiPositionedTextElement(
    x: x ?? this.x,
    y: y ?? this.y,
    text: text ?? this.text,
    tsplDeviceExpression: tsplDeviceExpression ?? this.tsplDeviceExpression,
    tsplAlignment: identical(tsplAlignment, _koiUnchanged)
        ? this.tsplAlignment
        : tsplAlignment as int?,
    fontSize: fontSize ?? this.fontSize,
    font: font ?? this.font,
    rotation: rotation ?? this.rotation,
    xScale: xScale ?? this.xScale,
    yScale: yScale ?? this.yScale,
    bold: bold ?? this.bold,
  );
}

/// 坐标定位条码元素。
class KoiPositionedBarcodeElement extends KoiLabelElement {
  /// 创建坐标定位条码元素。
  const KoiPositionedBarcodeElement({
    required this.x,
    required this.y,
    required this.data,
    this.height = 60,
    this.inheritZplHeight = false,
    this.type = '128',
    this.readable = 1,
    this.rotation = 0,
    this.narrow = 2,
    this.wide = 2,
  });

  /// 起始 X 坐标。
  final int x;

  /// 起始 Y 坐标。
  final int y;

  /// 包含的字符串数据。
  final String data;

  /// 高度 (点数)。
  final int height;

  /// ZPL 中从 [KoiLabelSetupElement.zplBarcodeHeight] 继承条高。
  /// 关闭时继续使用 [height]，旧模板默认关闭。
  final bool inheritZplHeight;

  /// 条码类型（如 128）。
  final String type;

  /// 0 隐藏可读文字，1 显示。TSPL 的 2、3 分别为居中和靠右。
  final int readable;

  /// 旋转角度 (0, 90, 180, 270)。
  final int rotation;

  /// 窄bar的宽度 (点数)。
  final int narrow;

  /// 宽bar的宽度 (点数)。
  final int wide;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiPositionedBarcodeElement copyWith({
    int? x,
    int? y,
    String? data,
    int? height,
    bool? inheritZplHeight,
    String? type,
    int? readable,
    int? rotation,
    int? narrow,
    int? wide,
  }) => KoiPositionedBarcodeElement(
    x: x ?? this.x,
    y: y ?? this.y,
    data: data ?? this.data,
    height: height ?? this.height,
    inheritZplHeight: inheritZplHeight ?? this.inheritZplHeight,
    type: type ?? this.type,
    readable: readable ?? this.readable,
    rotation: rotation ?? this.rotation,
    narrow: narrow ?? this.narrow,
    wide: wide ?? this.wide,
  );
}

/// 坐标定位 QR 码元素。
class KoiPositionedQrCodeElement extends KoiLabelElement {
  /// 创建坐标定位二维码元素。
  const KoiPositionedQrCodeElement({
    required this.x,
    required this.y,
    required this.data,
    this.cellSize = 6,
    this.eccLevel = 'L',
    this.rotation = 0,
  });

  /// 起始 X 坐标。
  final int x;

  /// 起始 Y 坐标。
  final int y;

  /// 包含的字符串数据。
  final String data;

  /// 单元格大小（模块宽度）。
  final int cellSize;

  /// 纠错等级 (L, M, Q, H)。
  final String eccLevel;

  /// 旋转角度 (0, 90, 180, 270)。
  final int rotation;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiPositionedQrCodeElement copyWith({
    int? x,
    int? y,
    String? data,
    int? cellSize,
    String? eccLevel,
    int? rotation,
  }) => KoiPositionedQrCodeElement(
    x: x ?? this.x,
    y: y ?? this.y,
    data: data ?? this.data,
    cellSize: cellSize ?? this.cellSize,
    eccLevel: eccLevel ?? this.eccLevel,
    rotation: rotation ?? this.rotation,
  );
}

/// 标签矩形框元素。
class KoiLabelBoxElement extends KoiLabelElement {
  /// 创建标签矩形框元素。
  const KoiLabelBoxElement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.thickness = 2,
  });

  /// 起始 X 坐标。
  final int x;

  /// 起始 Y 坐标。
  final int y;

  /// 宽度 (点数)。
  final int width;

  /// 高度 (点数)。
  final int height;

  /// 线条粗细（点数）。
  final int thickness;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelBoxElement copyWith({
    int? x,
    int? y,
    int? width,
    int? height,
    int? thickness,
  }) => KoiLabelBoxElement(
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    thickness: thickness ?? this.thickness,
  );
}

/// 标签反白区域元素。
class KoiLabelReverseElement extends KoiLabelElement {
  /// 创建标签反白区域元素。
  const KoiLabelReverseElement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// 起始 X 坐标。
  final int x;

  /// 起始 Y 坐标。
  final int y;

  /// 宽度 (点数)。
  final int width;

  /// 高度 (点数)。
  final int height;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelReverseElement copyWith({int? x, int? y, int? width, int? height}) =>
      KoiLabelReverseElement(
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
      );
}

/// 标签直线元素 (TSPL BAR / CPCL LINE)。
class KoiLabelLineElement extends KoiLabelElement {
  /// 创建标签直线元素。
  const KoiLabelLineElement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// 起始 X 坐标。
  final int x;

  /// 起始 Y 坐标。
  final int y;

  /// 宽度 (点数)。
  final int width;

  /// 高度 (点数)。
  final int height;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelLineElement copyWith({int? x, int? y, int? width, int? height}) =>
      KoiLabelLineElement(
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
      );
}

/// 标签图片元素 (带 x, y 坐标)。
class KoiLabelImageElement extends KoiLabelElement {
  /// 创建标签图片元素。
  const KoiLabelImageElement({
    required this.x,
    required this.y,
    required this.imageBytes,
    this.width,
    this.ditherMode = KoiImageDitherMode.threshold,
    this.threshold = KoiDitherThreshold.defaultValue,
  });

  /// 起始 X 坐标。
  final int x;

  /// 起始 Y 坐标。
  final int y;

  /// 图像的字节数据 (通常为 PNG/JPEG 等标准格式的二进制)。
  final Uint8List imageBytes;

  /// 最大打印点宽，只缩小不放大；小票默认纸宽，标签默认原图宽。
  final int? width;

  /// 图像二值化模式。
  /// 默认为简单阈值; 照片建议用 floydSteinberg。
  final KoiImageDitherMode ditherMode;

  /// 阈值二值化的临界值 (0-255)。
  /// 阈值及抖动模式共同决定规范化图像。
  /// 默认 128。简单阈值模式仅打印亮度低于该值的像素，调高会增加黑点。
  final int threshold;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelImageElement copyWith({
    int? x,
    int? y,
    Uint8List? imageBytes,
    Object? width = _koiUnchanged,
    KoiImageDitherMode? ditherMode,
    int? threshold,
  }) => KoiLabelImageElement(
    x: x ?? this.x,
    y: y ?? this.y,
    imageBytes: imageBytes ?? this.imageBytes,
    width: identical(width, _koiUnchanged) ? this.width : width as int?,
    ditherMode: ditherMode ?? this.ditherMode,
    threshold: threshold ?? this.threshold,
  );
}

/// Transient bitmap produced by host text preparation. It contains transparent
/// background pixels and may be composited over previously drawn fields.
final class KoiPreparedLabelTextImageElement extends KoiLabelImageElement {
  /// Creates a prepared text bitmap. Save the original text in templates.
  const KoiPreparedLabelTextImageElement({
    required super.x,
    required super.y,
    required super.imageBytes,
    super.width,
    super.ditherMode,
    super.threshold,
  });

  @override
  KoiPreparedLabelTextImageElement copyWith({
    int? x,
    int? y,
    Uint8List? imageBytes,
    Object? width = _koiUnchanged,
    KoiImageDitherMode? ditherMode,
    int? threshold,
  }) => KoiPreparedLabelTextImageElement(
    x: x ?? this.x,
    y: y ?? this.y,
    imageBytes: imageBytes ?? this.imageBytes,
    width: identical(width, _koiUnchanged) ? this.width : width as int?,
    ditherMode: ditherMode ?? this.ditherMode,
    threshold: threshold ?? this.threshold,
  );
}

/// 标签打印元素 — 触发打印。
class KoiLabelPrintElement extends KoiLabelElement {
  /// 创建标签触发打印元素。
  const KoiLabelPrintElement({this.copies = 1, this.sets = 1});

  /// 打印份数。
  final int copies;

  /// 打印的套数。
  final int sets;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelPrintElement copyWith({int? copies, int? sets}) =>
      KoiLabelPrintElement(
        copies: copies ?? this.copies,
        sets: sets ?? this.sets,
      );
}

/// 标签模板循环元素。
class KoiLabelForEachElement extends KoiLabelElement {
  /// 创建标签模板循环元素。
  const KoiLabelForEachElement({
    required this.listKey,
    required this.templates,
  });

  /// 绑定到模板数据的列表字段名（如 "items"）。
  final String listKey;

  /// 循环体内需要渲染的标签子元素模板。
  final List<KoiLabelElement> templates;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelForEachElement copyWith({
    String? listKey,
    List<KoiLabelElement>? templates,
  }) => KoiLabelForEachElement(
    listKey: listKey ?? this.listKey,
    templates: templates ?? this.templates,
  );
}

/// 原始指令元素 — 直接注入 TSPL/CPCL 文本指令。
class KoiRawCommandElement extends KoiLabelElement {
  /// 创建原始指令元素。
  const KoiRawCommandElement(this.command);

  /// 明文指令行, Renderer 自动 GBK 编码并追加 \r\n。
  final String command;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiRawCommandElement copyWith({String? command}) =>
      KoiRawCommandElement(command ?? this.command);
}

/// 段落排版文本元素 (TSPL BLOCK 支持自动换行)。
class KoiLabelBlockTextElement extends KoiLabelElement {
  /// 创建段落排版文本元素。
  const KoiLabelBlockTextElement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.text,
    this.font = 'TSS24.BF2',
    this.rotation = 0,
    this.xScale = 1,
    this.yScale = 1,
    this.space = 0,
    this.align = 0,
    this.fit = 0,
  });

  /// X 坐标
  final int x;

  /// Y 坐标
  final int y;

  /// 宽度
  final int width;

  /// 高度
  final int height;

  /// 文本内容
  final String text;

  /// 字体
  final String font;

  /// 旋转
  final int rotation;

  /// X轴缩放
  final int xScale;

  /// Y轴缩放
  final int yScale;

  /// 相邻文本行之间的间距（点）。
  final int space;

  /// 对齐方式（0 左对齐，1 居中，2 右对齐，3 两端对齐）。
  final int align;

  /// 缩放填充 (0:不变, 1:自适应)
  final int fit;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelBlockTextElement copyWith({
    int? x,
    int? y,
    int? width,
    int? height,
    String? text,
    String? font,
    int? rotation,
    int? xScale,
    int? yScale,
    int? space,
    int? align,
    int? fit,
  }) => KoiLabelBlockTextElement(
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    text: text ?? this.text,
    font: font ?? this.font,
    rotation: rotation ?? this.rotation,
    xScale: xScale ?? this.xScale,
    yScale: yScale ?? this.yScale,
    space: space ?? this.space,
    align: align ?? this.align,
    fit: fit ?? this.fit,
  );
}

/// 矢量圆元素。
class KoiLabelCircleElement extends KoiLabelElement {
  /// 创建圆元素。
  const KoiLabelCircleElement({
    required this.x,
    required this.y,
    required this.diameter,
    this.thickness = 2,
  });

  /// X 坐标
  final int x;

  /// Y 坐标
  final int y;

  /// 直径
  final int diameter;

  /// 线条宽度
  final int thickness;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelCircleElement copyWith({
    int? x,
    int? y,
    int? diameter,
    int? thickness,
  }) => KoiLabelCircleElement(
    x: x ?? this.x,
    y: y ?? this.y,
    diameter: diameter ?? this.diameter,
    thickness: thickness ?? this.thickness,
  );
}

/// 矢量椭圆元素。
class KoiLabelEllipseElement extends KoiLabelElement {
  /// 创建椭圆元素。
  const KoiLabelEllipseElement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.thickness = 2,
  });

  /// X 坐标
  final int x;

  /// Y 坐标
  final int y;

  /// 宽度
  final int width;

  /// 高度
  final int height;

  /// 线宽
  final int thickness;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelEllipseElement copyWith({
    int? x,
    int? y,
    int? width,
    int? height,
    int? thickness,
  }) => KoiLabelEllipseElement(
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    thickness: thickness ?? this.thickness,
  );
}

/// 斜线元素。
class KoiLabelDiagonalElement extends KoiLabelElement {
  /// 创建斜线元素。
  const KoiLabelDiagonalElement({
    required this.x,
    required this.y,
    required this.xEnd,
    required this.yEnd,
    this.thickness = 2,
  });

  /// 起点 X
  final int x;

  /// 起点 Y
  final int y;

  /// 终点 X
  final int xEnd;

  /// 终点 Y
  final int yEnd;

  /// 线宽
  final int thickness;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelDiagonalElement copyWith({
    int? x,
    int? y,
    int? xEnd,
    int? yEnd,
    int? thickness,
  }) => KoiLabelDiagonalElement(
    x: x ?? this.x,
    y: y ?? this.y,
    xEnd: xEnd ?? this.xEnd,
    yEnd: yEnd ?? this.yEnd,
    thickness: thickness ?? this.thickness,
  );
}

/// 标签硬件: 蜂鸣器。
class KoiLabelBeepElement extends KoiLabelElement {
  /// 创建蜂鸣器元素。
  const KoiLabelBeepElement({this.level = 0, this.interval = 100});

  /// 等级/次数
  final int level;

  /// 间隔/持续时间
  final int interval;

  /// Effective CPCL BEEP duration in units of 125 milliseconds.
  int get cpclDurationUnits => (interval / 125).round().clamp(1, 20);

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelBeepElement copyWith({int? level, int? interval}) =>
      KoiLabelBeepElement(
        level: level ?? this.level,
        interval: interval ?? this.interval,
      );
}

/// 标签硬件: 切纸。
class KoiLabelCutElement extends KoiLabelElement {
  /// 创建切纸指令。
  const KoiLabelCutElement();
}

/// 标签硬件: 走纸。
class KoiLabelFeedElement extends KoiLabelElement {
  /// 创建走纸指令。
  const KoiLabelFeedElement({this.dots = 100});

  /// 走纸点数
  final int dots;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelFeedElement copyWith({int? dots}) =>
      KoiLabelFeedElement(dots: dots ?? this.dots);
}

/// 标签 PDF417 二维条码。
/// TSPL 原生指令: PDF417 x,y,width,height,rotate,option,"data"
/// CPCL 原生指令: PDF417 参数多行格式
class KoiLabelPdf417Element extends KoiLabelElement {
  /// 创建 PDF417 条码元素。
  const KoiLabelPdf417Element({
    required this.x,
    required this.y,
    required this.data,
    this.width = 200,
    this.height = 100,
    this.rotation = 0,
    this.errorLevel = 1,
    this.columns = 3,
    this.rows = 0,
    this.option = '',
  });

  /// 起始 X 坐标（点）。
  final int x;

  /// 起始 Y 坐标（点）。
  final int y;

  /// 条码宽度（点）。
  final int width;

  /// 条码高度（点）。
  final int height;

  /// 旋转角度 (0/90/180/270)。
  final int rotation;

  /// 纠错等级 (0-8)，默认 1。
  final int errorLevel;

  /// 列数 (1-30)，默认 3。
  final int columns;

  /// 行数 (0-90)，默认 0 (自动计算)。
  final int rows;

  /// 原生可选参数，如 TSPL 的 `E2,W4,H8` 或 CPCL 的 `XD3,YD7,B1`。
  final String option;

  /// 条码数据内容。
  final String data;

  /// Copies all properties; nullable properties can explicitly be cleared.
  KoiLabelPdf417Element copyWith({
    int? x,
    int? y,
    int? width,
    int? height,
    int? rotation,
    int? errorLevel,
    int? columns,
    int? rows,
    String? option,
    String? data,
  }) => KoiLabelPdf417Element(
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    rotation: rotation ?? this.rotation,
    errorLevel: errorLevel ?? this.errorLevel,
    columns: columns ?? this.columns,
    rows: rows ?? this.rows,
    option: option ?? this.option,
    data: data ?? this.data,
  );
}
