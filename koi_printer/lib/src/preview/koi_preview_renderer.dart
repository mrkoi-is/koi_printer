import 'dart:convert';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:koi_printer/src/preview/koi_zpl_label.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// 预览渲染器 — 将 [KoiPrintDocument] 渲染为 Flutter Widget 视觉预览。
///
/// 用法:
/// ```dart
/// KoiPreviewRenderer.build(
///   document: document,
///   paperWidthPx: 380,
///   fontFamily: 'SarasaMono', // 传入您配置的 1:2 严格等宽字体
/// );
/// ```
class KoiPreviewRenderer {
  const KoiPreviewRenderer._(); // coverage:ignore-line

  /// 构建预览 Widget，按 [labelProtocol] 分隔多张结构化标签。
  static Widget build({
    required KoiPrintDocument document,
    required double paperWidthPx,
    Color backgroundColor = Colors.white,
    Color textColor = Colors.black,
    String? fontFamily,
    KoiCommandProtocol labelProtocol = KoiCommandProtocol.tspl,
  }) {
    if (labelProtocol == KoiCommandProtocol.zpl &&
        document is KoiLabelDocument &&
        document.elements.any(_needsHostText)) {
      return _ZplTextPreview(
        document: document,
        paperWidthPx: paperWidthPx,
        backgroundColor: backgroundColor,
        textColor: textColor,
      );
    }
    return switch (document) {
      KoiTicketDocument() => _buildFlowPreview(
        document,
        paperWidthPx: paperWidthPx,
        backgroundColor: backgroundColor,
        textColor: textColor,
        fontFamily: fontFamily ?? 'monospace',
      ),
      KoiLabelDocument() => _buildLabelPreview(
        document,
        protocol: labelProtocol,
        paperWidthPx: paperWidthPx,
        backgroundColor: backgroundColor,
        textColor: textColor,
      ),
    };
  }

  static bool _needsHostText(KoiLabelElement element) =>
      element is KoiPositionedTextElement ||
      element is KoiLabelBlockTextElement;

  // ═══════════════════════════════════════════════════════════
  // 流式布局预览 (ESC/POS 小票)
  // ═══════════════════════════════════════════════════════════

  static Widget _buildFlowPreview(
    KoiTicketDocument document, {
    required double paperWidthPx,
    required Color backgroundColor,
    required Color textColor,
    required String fontFamily,
  }) {
    return Container(
      width: paperWidthPx,
      decoration: BoxDecoration(
        color: backgroundColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: FittedBox(
        fit: BoxFit.fitWidth,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: document.paperSize.widthDots.toDouble(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: document.elements
                .map(
                  (e) => e is KoiTextRowElement
                      ? _layoutRow(
                          e,
                          document.paperSize.widthDots,
                          textColor,
                          fontFamily,
                          document.codePage,
                        )
                      : _flowElement(
                          e,
                          textColor,
                          document.paperSize.widthDots.toDouble(),
                          fontFamily,
                        ),
                )
                .toList(),
          ),
        ),
      ),
    );
  }

  static Widget _layoutRow(
    KoiTextRowElement row,
    int width,
    Color color,
    String family,
    KoiCodePage codePage,
  ) {
    final segments = KoiLayoutPlanner.columns(row, width, codePage: codePage);
    return Row(
      children: [
        for (var i = 0; i < segments.length; i++)
          SizedBox(
            width:
                segments[i].runes.fold<int>(
                  0,
                  (n, r) => n + KoiLayoutPlanner.textCells(r, codePage),
                ) *
                12.0,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                segments[i],
                style: TextStyle(
                  fontFamily: family,
                  fontSize: 24,
                  color: color,
                  fontWeight: row.columns[i].bold
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
          ),
      ],
    );
  }

  static Barcode _barcode(KoiBarcodeType type) => switch (type) {
    KoiBarcodeType.upcA => Barcode.upcA(),
    KoiBarcodeType.upcE => Barcode.upcE(),
    KoiBarcodeType.jan13 => Barcode.ean13(),
    KoiBarcodeType.jan8 => Barcode.ean8(),
    KoiBarcodeType.code39 => Barcode.code39(),
    KoiBarcodeType.itf => Barcode.itf(),
    KoiBarcodeType.codabar => Barcode.codabar(),
    KoiBarcodeType.code93 => Barcode.code93(),
    KoiBarcodeType.code128 => Barcode.code128(
      useCode128A: false,
      useCode128C: false,
    ),
  };
  static Barcode _labelBarcode(String type) => switch (type.toUpperCase()) {
    '39' || 'CODE39' => Barcode.code39(),
    '93' || 'CODE93' => Barcode.code93(),
    'EAN13' => Barcode.ean13(),
    'EAN8' => Barcode.ean8(),
    'UPCA' => Barcode.upcA(),
    'UPCE' => Barcode.upcE(),
    'ITF' || 'I2OF5' => Barcode.itf(),
    'CODABAR' => Barcode.codabar(),
    _ => Barcode.code128(),
  };

  static Widget _flowElement(
    KoiTicketElement element,
    Color textColor,
    double paperWidth,
    String fontFamily,
  ) {
    return switch (element) {
      KoiTextElement() => _flowText(element, textColor, fontFamily),
      KoiTextRowElement() => _flowTextRow(element, textColor, fontFamily),
      KoiQrCodeElement() => _flowQrCode(element, textColor, fontFamily),
      KoiBarcodeElement() => _flowBarcode(element, textColor, fontFamily),
      KoiTicketImageElement() => _flowImage(element, paperWidth.round()),
      KoiDividerElement() => _flowDivider(
        element,
        textColor,
        paperWidth,
        fontFamily,
      ),
      KoiSpacerElement() => _flowSpacer(element),
      KoiCutElement() => _flowCut(textColor),
      _ => const SizedBox.shrink(),
    };
  }

  static Widget _flowText(KoiTextElement e, Color color, String fontFamily) {
    final wScale = (e.widthSize?.value ?? e.size.value).toDouble();
    final hScale = (e.heightSize?.value ?? e.size.value).toDouble();

    // 基础字体大小 (基于点阵的 24 Dots)
    final baseFontSize = e.font == KoiFontType.fontB ? 18.0 : 24.0;

    // 强制按宽度拉伸比例计算 fontSize，以确保 Flutter 文本换行策略与物理打印机的水平点阵限制完全一致。
    final fontSize = baseFontSize * wScale;

    // 计算为了达到目标高度，需要对文本进行的垂直物理拉伸比例。
    final stretchY = hScale / wScale;

    Widget textWidget = Text(
      e.text,
      textAlign: _textAlign(e.align),
      style: TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
        fontWeight: e.bold ? FontWeight.bold : FontWeight.normal,
        letterSpacing: fontFamily == 'monospace' ? -0.5 : 0,
        decoration: (e.underline || e.underlineStyle != KoiUnderlineStyle.none)
            ? TextDecoration.underline
            : TextDecoration.none,
        color: e.reverse ? Colors.white : color,
        backgroundColor: e.reverse ? color : null,
      ),
    );

    if (stretchY != 1.0) {
      // 通过 Transform.scale 仅进行垂直渲染拉伸
      textWidget = Transform.scale(
        scaleY: stretchY,
        child: textWidget,
      );

      // 通过 Align.heightFactor 动态调整排版高度，使其与垂直拉伸后的视觉高度完全一致，避免组件重叠。
      textWidget = Align(
        heightFactor: stretchY,
        widthFactor: 1,
        child: textWidget,
      );
    }

    return Container(
      alignment: _align(e.align),
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: textWidget,
    );
  }

  static Widget _flowTextRow(
    KoiTextRowElement e,
    Color color,
    String fontFamily,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: e.columns.map((col) {
          return Expanded(
            flex: col.ratio,
            child: Text(
              col.text,
              textAlign: _textAlign(col.align),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: fontFamily,
                fontSize: 24, // 与底层 1 倍字体 (24 dots) 的点阵精确对齐
                fontWeight: col.bold ? FontWeight.bold : FontWeight.normal,
                letterSpacing: fontFamily == 'monospace' ? -0.5 : 0,
                color: color,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  static Widget _flowQrCode(
    KoiQrCodeElement e,
    Color color,
    String fontFamily,
  ) {
    if (e.strategy == KoiQrRenderStrategy.barcode) {
      return _flowBarcode(
        KoiBarcodeElement(data: e.data, align: e.align),
        color,
        fontFamily,
      );
    }
    if (e.strategy == KoiQrRenderStrategy.img) {
      final raster = KoiLayoutPlanner.qrImage(
        e.data,
        correction: e.correction,
        moduleDots: e.size.value,
      );
      return Container(
        alignment: _align(e.align),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Image.memory(
          raster.bytes,
          width: raster.widthDots.toDouble(),
          height: raster.widthDots.toDouble(),
          filterQuality: FilterQuality.none,
        ),
      );
    }
    final payload =
        e.rawData ??
        (e.encoding == KoiQrEncoding.gbk
            ? koiGbk.encode(e.data)
            : utf8.encode(e.data));
    final code = QrCode.fromUint8List(
      data: Uint8List.fromList(payload),
      errorCorrectLevel: _qrLevel(e.correction),
    );
    final size = e.size.value * code.moduleCount.toDouble();
    final quiet = e.size.value * KoiLayoutPlanner.qrQuietZoneModules.toDouble();
    return Container(
      alignment: _align(e.align),
      padding: EdgeInsets.fromLTRB(quiet, quiet + 4, quiet, quiet + 4),
      child: QrImageView.withQr(
        qr: code,
        errorCorrectionLevel: _qrLevel(e.correction),
        size: size,
        padding: EdgeInsets.zero,
        eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: color),
        dataModuleStyle: QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: color,
        ),
        gapless: false,
      ),
    );
  }

  static int _qrLevel(KoiQrCorrection level) => switch (level) {
    KoiQrCorrection.low => QrErrorCorrectLevel.L,
    KoiQrCorrection.medium => QrErrorCorrectLevel.M,
    KoiQrCorrection.quartile => QrErrorCorrectLevel.Q,
    KoiQrCorrection.high => QrErrorCorrectLevel.H,
  };

  static double _barcodeWidth(Barcode barcode, String data, int module) {
    try {
      final bars = barcode
          .make(data, width: 1, height: 1)
          .whereType<BarcodeBar>()
          .where((b) => b.width > 0)
          .toList();
      if (bars.isEmpty) return 120;
      final unit = bars.map((b) => b.width).reduce((a, b) => a < b ? a : b);
      return module / unit;
    } on Object {
      return 120;
    }
  }

  static Widget _flowBarcode(
    KoiBarcodeElement e,
    Color color,
    String fontFamily,
  ) {
    final data = e.type == KoiBarcodeType.code128 && e.data.startsWith('{B')
        ? e.data.substring(2)
        : e.data;
    return Container(
      alignment: _align(e.align),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SizedBox(
        height: e.height.toDouble(),
        width: _barcodeWidth(_barcode(e.type), data, e.width),
        child: BarcodeWidget(
          barcode: _barcode(e.type),
          data: data,
          color: color,
          drawText: e.textPosition != KoiBarcodeTextPosition.none,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
            color: color,
          ),
          textPadding: 4,
          errorBuilder: (context, error) => Center(
            child: Text(
              '条码数据错误:\n${e.data}',
              style: const TextStyle(color: Colors.red, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }

  static Widget _previewImage(
    Uint8List bytes, {
    required int threshold,
    required KoiImageDitherMode dither,
    int? width,
    double scale = 1,
    Color? inkColor,
  }) {
    try {
      final image = koiPreviewImageData(
        bytes,
        width: width,
        threshold: threshold,
        dither: dither,
        transparentPaper: inkColor != null,
      );
      return Image.memory(
        image.bytes,
        width: image.widthDots * scale,
        height: image.heightDots * scale,
        fit: BoxFit.contain,
        color: inkColor,
        colorBlendMode: inkColor == null ? null : BlendMode.srcIn,
      );
    } on Object catch (error) {
      return Text('图片无法预览: $error', style: const TextStyle(color: Colors.red));
    }
  }

  static Widget _flowImage(KoiTicketImageElement e, int paperWidth) {
    return Container(
      alignment: _align(e.align),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _previewImage(
        e.imageBytes,
        width: e.width ?? paperWidth,
        threshold: e.threshold,
        dither: e.ditherMode,
      ),
    );
  }

  static Widget _flowDivider(
    KoiDividerElement e,
    Color color,
    double paperWidthPx,
    String fontFamily,
  ) {
    final charsPerLine = (paperWidthPx / 12).floor();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        e.char * charsPerLine,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 24,
          letterSpacing: fontFamily == 'monospace' ? -0.5 : 0,
          color: color,
        ),
      ),
    );
  }

  static Widget _flowSpacer(KoiSpacerElement e) {
    return SizedBox(height: e.lines * 18.0);
  }

  static Widget _flowCut(Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            Icons.content_cut,
            size: 12,
            color: color,
            semanticLabel: '切纸',
          ),
          Expanded(
            child: Container(
              height: 1,
              margin: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: color.withValues(alpha: 0.3),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 坐标定位预览 (TSPL/CPCL 标签)
  // ═══════════════════════════════════════════════════════════

  static Widget _buildLabelPreview(
    KoiLabelDocument document, {
    required KoiCommandProtocol protocol,
    required double paperWidthPx,
    required Color backgroundColor,
    required Color textColor,
  }) {
    Widget page(KoiLabelDocument label) => _buildPositionedPreview(
      label,
      paperWidthPx: paperWidthPx,
      backgroundColor: backgroundColor,
      textColor: textColor,
      protocol: protocol,
    );
    if (document.elements.firstOrNull is! KoiLabelSetupElement ||
        document.elements.whereType<KoiLabelSetupElement>().length != 1 ||
        koiHasRawLabelPrint(document, protocol)) {
      return page(document);
    }
    final pages = koiPlanLabelPages(document, protocol);
    if (pages.length == 1) return page(pages.single);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: pages.map(page).toList(),
    );
  }

  static Widget _buildPositionedPreview(
    KoiLabelDocument document, {
    required double paperWidthPx,
    required Color backgroundColor,
    required Color textColor,
    required KoiCommandProtocol protocol,
  }) {
    var labelWidth = paperWidthPx;
    var labelHeight = paperWidthPx * 0.6;

    for (final e in document.elements) {
      if (e is KoiLabelSetupElement) {
        labelWidth = e.widthMm * 3.78;
        labelHeight = e.heightMm * 3.78;
        break;
      }
    }

    final setup = document.elements
        .whereType<KoiLabelSetupElement>()
        .firstOrNull;
    final dpi = setup?.dpi ?? 203;
    final zpl = protocol == KoiCommandProtocol.zpl;
    final dotsPerMm = zpl ? koiZplDotsPerMillimeter(dpi) : dpi / 25.4;
    final rawWidth = (setup?.widthMm ?? 80) * dotsPerMm;
    final scale = labelWidth / (zpl ? rawWidth.round() : rawWidth);
    if (zpl && setup != null) {
      labelHeight = (setup.heightMm * dotsPerMm).round() * scale;
    }

    Widget fields = Stack(
      children: document.elements
          .map(
            (e) => renderPositionedElement(
              e,
              textColor,
              scale,
              document: document,
              protocol: protocol,
            ),
          )
          .toList(),
    );
    if (zpl && setup != null) {
      if (setup.referenceX != 0 || setup.referenceY != 0) {
        fields = Transform.translate(
          offset: Offset(setup.referenceX * scale, setup.referenceY * scale),
          child: fields,
        );
      }
      if (setup.direction == KoiLabelDirection.backward) {
        fields = RotatedBox(quarterTurns: 2, child: fields);
      }
    }
    return Container(
      width: labelWidth,
      height: labelHeight,
      foregroundDecoration: zpl
          ? BoxDecoration(border: Border.all(color: Colors.grey.shade300))
          : null,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: zpl ? null : Border.all(color: Colors.grey.shade300),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      clipBehavior: zpl ? Clip.hardEdge : Clip.none,
      child: fields,
    );
  }

  /// 渲染单个绝对定位的标签元素为 Flutter Widget
  static Widget renderPositionedElement(
    KoiLabelElement element,
    Color textColor,
    double scale, {
    KoiLabelDocument? document,
    KoiCommandProtocol protocol = KoiCommandProtocol.tspl,
  }) {
    return switch (element) {
      KoiPositionedTextElement() => _posText(element, textColor, scale),
      KoiPositionedBarcodeElement() => _posBarcode(element, textColor, scale),
      KoiPositionedQrCodeElement() => _posQr(
        element,
        textColor,
        scale,
        document,
        protocol,
      ),
      KoiLabelBoxElement() => _posBox(element, textColor, scale),
      KoiLabelLineElement() => _posLine(element, textColor, scale),
      KoiLabelReverseElement() => _posReverse(element, scale),
      KoiLabelImageElement() => _posImage(
        element,
        textColor,
        scale,
        transparentInk: protocol == KoiCommandProtocol.zpl,
      ),
      KoiLabelBlockTextElement() => _posBlockText(element, textColor, scale),
      KoiLabelCircleElement() => _posCircle(element, textColor, scale),
      KoiLabelEllipseElement() => _posEllipse(element, textColor, scale),
      KoiLabelDiagonalElement() => _posDiagonal(element, textColor, scale),
      KoiLabelPdf417Element() => _posPdf417(element, textColor, scale),
      _ => const SizedBox.shrink(),
    };
  }

  static Widget _posImage(
    KoiLabelImageElement e,
    Color color,
    double scale, {
    required bool transparentInk,
  }) {
    if (e.imageBytes.isEmpty) {
      return Positioned(
        left: e.x * scale,
        top: e.y * scale,
        child: Container(
          width: e.width != null ? e.width! * scale : 100 * scale,
          height: 100 * scale,
          color: Colors.grey.withValues(alpha: 0.3),
          child: const Center(child: Icon(Icons.image, color: Colors.grey)),
        ),
      );
    }
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: _previewImage(
        e.imageBytes,
        width: e.width,
        threshold: e.threshold,
        dither: e.ditherMode,
        scale: scale,
        inkColor: transparentInk ? color : null,
      ),
    );
  }

  static Widget _posLine(KoiLabelLineElement e, Color color, double scale) {
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Container(
        width: e.width * scale,
        height: e.height * scale,
        color: color,
      ),
    );
  }

  static Widget _posText(
    KoiPositionedTextElement e,
    Color color,
    double scale,
  ) {
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: e.rotation * 3.141592653589793 / 180,
        alignment: Alignment.topLeft,
        child: Transform.scale(
          scaleX: e.xScale.toDouble(),
          scaleY: e.yScale.toDouble(),
          alignment: Alignment.topLeft,
          child: Text(
            e.text,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: e.fontSize * scale * 0.6,
              fontWeight: e.bold ? FontWeight.bold : FontWeight.normal,
              color: color,
            ),
          ),
        ),
      ),
    );
  }

  static Widget _posBarcode(
    KoiPositionedBarcodeElement e,
    Color color,
    double scale,
  ) {
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: e.rotation * 3.141592653589793 / 180,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: _barcodeWidth(_labelBarcode(e.type), e.data, e.narrow) * scale,
          height: e.height * scale,
          child: BarcodeWidget(
            barcode: _labelBarcode(e.type),
            data: e.data,
            drawText: e.readable != 0,
            color: color,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 10 * scale,
              color: color,
            ),
            errorBuilder: (context, error) => Center(
              child: Text(
                '条码错误: ${e.data}',
                style: TextStyle(color: Colors.red, fontSize: 10 * scale),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _posQr(
    KoiPositionedQrCodeElement e,
    Color color,
    double scale,
    KoiLabelDocument? document,
    KoiCommandProtocol protocol,
  ) {
    if (protocol == KoiCommandProtocol.zpl && KoiZplRenderer.usesQrBitmap(e)) {
      return _posImage(
        KoiZplRenderer.qrBitmap(e),
        color,
        scale,
        transparentInk: true,
      );
    }
    final correction = switch (e.eccLevel) {
      'L' => KoiQrCorrection.low,
      'Q' => KoiQrCorrection.quartile,
      'H' => KoiQrCorrection.high,
      _ => KoiQrCorrection.medium,
    };
    // Preserve the exact label payload, including the default GBK code page.
    final List<int> bytes;
    try {
      final encoding = switch (protocol) {
        KoiCommandProtocol.zpl => utf8,
        _ => document == null ? koiGbk : koiLabelEncoding(document),
      };
      bytes = encoding.encode(e.data);
    } on Object catch (error) {
      if (error is! FormatException && error is! UnsupportedError) rethrow;
      return Positioned(
        left: e.x * scale,
        top: e.y * scale,
        child: const Text('二维码编码不支持', style: TextStyle(color: Colors.red)),
      );
    }
    final code = QrCode.fromUint8List(
      data: Uint8List.fromList(bytes),
      errorCorrectLevel: _qrLevel(correction),
    );
    final size = e.cellSize * code.moduleCount * scale;
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: e.rotation * 3.141592653589793 / 180,
        alignment: Alignment.topLeft,
        child: QrImageView.withQr(
          qr: code,
          errorCorrectionLevel: _qrLevel(correction),
          size: size,
          padding: EdgeInsets.zero,
          eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: color),
          dataModuleStyle: QrDataModuleStyle(
            dataModuleShape: QrDataModuleShape.square,
            color: color,
          ),
          gapless: false,
        ),
      ),
    );
  }

  static Widget _posBox(KoiLabelBoxElement e, Color color, double scale) {
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Container(
        width: e.width * scale,
        height: e.height * scale,
        decoration: BoxDecoration(
          border: Border.all(color: color, width: e.thickness * scale),
        ),
      ),
    );
  }

  static Widget _posReverse(KoiLabelReverseElement e, double scale) {
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: CustomPaint(
        size: Size(e.width * scale, e.height * scale),
        painter: const _ReversePainter(),
      ),
    );
  }

  static Widget _posBlockText(
    KoiLabelBlockTextElement e,
    Color color,
    double scale,
  ) {
    final textAlign = switch (e.align) {
      1 => TextAlign.center,
      2 => TextAlign.right,
      3 => TextAlign.justify,
      _ => TextAlign.left,
    };
    final fontSize = 24.0 * scale * e.yScale.clamp(1, 10) * 0.6;

    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: e.rotation * 3.141592653589793 / 180,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: e.width * scale,
          height: e.height * scale,
          child: Text(
            KoiLayoutPlanner.blockLines(e.text, e.width, e.xScale).join('\n'),
            softWrap: false,
            overflow: TextOverflow.clip,
            textAlign: textAlign,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: fontSize,
              color: color,
              letterSpacing: e.space > 0 ? e.space * scale : 0,
            ),
          ),
        ),
      ),
    );
  }

  static Widget _posCircle(
    KoiLabelCircleElement e,
    Color color,
    double scale,
  ) {
    final d = e.diameter * scale;
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color,
            width: (e.thickness * scale).clamp(1.0, d > 2 ? d / 2 : 1.0),
          ),
        ),
      ),
    );
  }

  static Widget _posEllipse(
    KoiLabelEllipseElement e,
    Color color,
    double scale,
  ) {
    final w = e.width * scale;
    final h = e.height * scale;
    final minDim = w < h ? w : h;
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.all(
            Radius.elliptical(w / 2, h / 2),
          ),
          border: Border.all(
            color: color,
            width: (e.thickness * scale).clamp(
              1.0,
              minDim > 2 ? minDim / 2 : 1.0,
            ),
          ),
        ),
      ),
    );
  }

  static Widget _posDiagonal(
    KoiLabelDiagonalElement e,
    Color color,
    double scale,
  ) {
    final minX = e.x < e.xEnd ? e.x : e.xEnd;
    final minY = e.y < e.yEnd ? e.y : e.yEnd;
    final maxX = e.x > e.xEnd ? e.x : e.xEnd;
    final maxY = e.y > e.yEnd ? e.y : e.yEnd;
    final w = (maxX - minX) * scale;
    final h = (maxY - minY) * scale;

    return Positioned(
      left: minX * scale,
      top: minY * scale,
      child: CustomPaint(
        size: Size(w <= 0 ? 1.0 : w, h <= 0 ? 1.0 : h),
        painter: _DiagonalPainter(
          from: Offset((e.x - minX) * scale, (e.y - minY) * scale),
          to: Offset((e.xEnd - minX) * scale, (e.yEnd - minY) * scale),
          color: color,
          thickness: (e.thickness * scale).clamp(1.0, 50.0),
        ),
      ),
    );
  }

  static Widget _posPdf417(
    KoiLabelPdf417Element e,
    Color color,
    double scale,
  ) {
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: e.rotation * 3.141592653589793 / 180,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: e.width * scale,
          height: e.height * scale,
          child: BarcodeWidget(
            barcode: Barcode.pdf417(),
            data: e.data,
            color: color,
            errorBuilder: (context, error) => Center(
              child: Text(
                'PDF417 错误: ${e.data}',
                style: TextStyle(color: Colors.red, fontSize: 10 * scale),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════
  // 工具方法
  // ═══════════════════════════════════════════════════════════

  static AlignmentGeometry _align(KoiTextAlign align) {
    return switch (align) {
      KoiTextAlign.left => Alignment.centerLeft,
      KoiTextAlign.center => Alignment.center,
      KoiTextAlign.right => Alignment.centerRight,
    };
  }

  static TextAlign _textAlign(KoiTextAlign align) {
    return switch (align) {
      KoiTextAlign.left => TextAlign.left,
      KoiTextAlign.center => TextAlign.center,
      KoiTextAlign.right => TextAlign.right,
    };
  }
}

/// 斜线绘制器。
class _ZplTextPreview extends StatefulWidget {
  const _ZplTextPreview({
    required this.document,
    required this.paperWidthPx,
    required this.backgroundColor,
    required this.textColor,
  });

  final KoiLabelDocument document;
  final double paperWidthPx;
  final Color backgroundColor;
  final Color textColor;

  @override
  State<_ZplTextPreview> createState() => _ZplTextPreviewState();
}

class _ZplTextPreviewState extends State<_ZplTextPreview> {
  late Future<KoiLabelDocument> _document;

  @override
  void initState() {
    super.initState();
    _document = koiPrepareZplLabel(widget.document);
  }

  @override
  void didUpdateWidget(_ZplTextPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document)) {
      _document = koiPrepareZplLabel(widget.document);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<KoiLabelDocument>(
    future: _document,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const CircularProgressIndicator();
      }
      if (snapshot.hasError) {
        return Text(
          snapshot.error.toString(),
          style: const TextStyle(color: Colors.red),
        );
      }
      return KoiPreviewRenderer.build(
        document: snapshot.requireData,
        paperWidthPx: widget.paperWidthPx,
        backgroundColor: widget.backgroundColor,
        textColor: widget.textColor,
        labelProtocol: KoiCommandProtocol.zpl,
      );
    },
  );
}

class _DiagonalPainter extends CustomPainter {
  const _DiagonalPainter({
    required this.from,
    required this.to,
    required this.color,
    required this.thickness,
  });

  final Offset from;
  final Offset to;
  final Color color;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..style = PaintingStyle.stroke;
    canvas.drawLine(from, to, paint);
  }

  @override
  bool shouldRepaint(covariant _DiagonalPainter oldDelegate) =>
      oldDelegate.from != from ||
      oldDelegate.to != to ||
      oldDelegate.color != color ||
      oldDelegate.thickness != thickness;
}

/// 将已有内容反显，和 TSPL 的 REVERSE 绘制语义保持一致。
class _ReversePainter extends CustomPainter {
  const _ReversePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..blendMode = BlendMode.difference;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _ReversePainter oldDelegate) => false;
}
