import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:koi_printer/koi_native_program.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/preview/koi_zpl_label.dart';
import 'package:koi_printer/src/service/koi_compatibility.dart';
import 'package:koi_printer/src/service/koi_document_preflight.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

part 'koi_tspl_preview.dart';
part 'koi_esc_pos_trace.dart';

/// Ready-to-display pages plus errors and warnings with print job paths.
typedef KoiPreviewPreparation = ({
  List<KoiPrintDocument> pages,
  List<KoiDiagnostic> diagnostics,
});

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

  /// Simulate syntax, pause and requested speed, never actual paper output.
  static List<String> nativeTrace(
    KoiNativeProgram program, {
    KoiFirmwareBinding? firmware,
  }) {
    String state(KoiZplSyntax z, KoiCpclSyntax c) => switch (program.protocol) {
      KoiCommandProtocol.zpl =>
        'ZPL ${z.formatPrefix}/${z.controlPrefix}/'
            '${z.delimiter} ${z.measurementUnit.name}',
      KoiCommandProtocol.cpcl => 'CPCL ${c.startKey} ${c.lineMode.name}',
      _ => '未模拟设备状态',
    };
    var before = state(program.zpl, program.cpcl);
    final textMode = program.protocol == KoiCommandProtocol.escPos
        ? _EscPosTextTrace()
        : null;
    String? pause;
    String? speed;
    final result = <String>[];
    for (final (index, step) in program.steps.indexed) {
      final request = step.request;
      final after = state(request.zplSyntax, request.cpclSyntax);
      final count = program.verificationLength(index);
      final previous = pause;
      final id = step.command.id;
      var deviation = textMode?.apply(id, request.bytes.lastOrNull ?? 0);
      if (program.protocol == KoiCommandProtocol.zpl &&
          program.framing == null) {
        if (id != '^PR') {
          deviation = firmware?.zplDeviation(id, step.values, index)?.message;
        }
        if (id == '^PR') {
          speed = firmware?.ignoresZplPrintRate == true
              ? 'HC100 忽略调速'
              : _requestedSpeed(step.values);
        } else if (id.startsWith('^JU') || id == '~JR') {
          speed = null;
        }
      }
      final operation =
          program.framing == null &&
              program.protocol == KoiCommandProtocol.cpcl &&
              const {
                'do',
                'setvar',
                'getvar',
                'do <session>',
                'setvar <session>',
                'getvar <session>',
              }.contains(id.toLowerCase())
          ? '${id.toLowerCase().split(" ").first} '
                '${step.values.firstOrNull?.toLowerCase()}'
          : id;
      pause = switch (operation) {
        'do device.pause' || 'setvar device.pause' || '~PP' => '暂停',
        'do device.unpause'
            when program.framing != null ||
                const {'', 'now'}.contains(step.values.elementAtOrNull(1)) =>
          '解除暂停',
        '~PS' => '解除暂停',
        'setvar device.unpause' => '未知',
        _ when operation.startsWith('getvar ') => previous,
        _ => previous == null ? null : '未知',
      };
      final reply = request.reply == null
          ? '无直接回包'
          : program.ambiguousReplies
          ? '整批回包，归属未知'
          : count != null
          ? '预期字段 $count 字节'
          : '等待设备回包';
      if (program.protocol == KoiCommandProtocol.escPos && deviation != null) {
        result.add('模拟 · $deviation · $reply');
        continue;
      }
      result.add(
        '模拟 · ${before == after ? after : "$before → $after"} · $reply'
        '${speed == null ? "" : " · $speed"}'
        '${deviation == null ? "" : " · $deviation"}'
        '${pause == null ? "" : " · 暂停状态 ${previous ?? "未知"} → $pause"}',
      );
      before = after;
    }
    return result;
  }

  // ZPL pp.326–327. A blank slot uses the command default, not the
  // prior requested speed. Hardware-specific clamping is not observable.
  static String _requestedSpeed(List<String> values) {
    const defaults = ['A', 'D', 'A'];
    const aliases = {'A': '2', 'B': '3', 'C': '4', 'D': '6', 'E': '8'};
    String slot(int i) {
      final input = values.elementAtOrNull(i) ?? '';
      final rate = input.isEmpty ? defaults[i] : input;
      return aliases[rate] ?? rate;
    }

    return '请求速度（英寸/秒） 打印 ${slot(0)} · 走纸 ${slot(1)} · 回退 ${slot(2)}';
  }

  /// Expands a document and validates the same pages as a queued print.
  ///
  /// Tickets are available synchronously. Label pages can require host font
  /// loading. Set [allowUnresolved] only for editing incomplete templates.
  /// Copy scheduling, automatic cuts and connection checks remain with the
  /// queue. Pass the prepared pages to [build] for layout.
  static FutureOr<KoiPreviewPreparation> prepare({
    required KoiPrintDocument document,
    Map<String, dynamic> data = const {},
    KoiPrintOptions options = const KoiPrintOptions(),
    KoiPrinterProfile? profile,
    KoiFirmwareBinding? firmware,
    bool allowUnresolved = false,
  }) {
    try {
      final plan = planKoiDocument(
        document,
        data: data,
        options: options,
        profile: profile,
        firmware: firmware,
        allowUnresolved: allowUnresolved,
      );
      if (document is KoiLabelDocument) return _prepareLabels(plan);
      final result = plan.render(plan.pages.single);
      return (
        pages: result.isValid ? plan.pages : const <KoiPrintDocument>[],
        diagnostics: [
          ...plan.diagnostics,
          for (final issue in result.diagnostics)
            atPrintLocation(plan.pagePath(0), issue),
        ],
      );
    } on KoiPreflightException catch (error) {
      return (
        pages: const <KoiPrintDocument>[],
        diagnostics: error.diagnostics,
      );
    }
  }

  static Future<KoiPreviewPreparation> _prepareLabels(
    KoiDocumentPlan plan,
  ) async {
    final pages = <KoiLabelDocument>[];
    final diagnostics = [...plan.diagnostics];
    for (final (index, page) in plan.pages.indexed) {
      final path = plan.pagePath(index);
      try {
        final label = page as KoiLabelDocument;
        final prepare = plan.preparationFor(label);
        final prepared = prepare == null ? label : await prepare(label);
        final result = plan.render(prepared);
        diagnostics.addAll(
          result.diagnostics.map((issue) => atPrintLocation(path, issue)),
        );
        if (result.isValid) {
          pages.add(prepared);
          continue;
        }
      } on KoiZplPreparationException catch (error) {
        diagnostics.add(atPrintLocation(path, error.diagnostic));
      } on FormatException catch (error) {
        diagnostics.add(KoiDiagnostic('encoding', error.message, path: path));
      }
      // A partial set of pages should never look like a printable job.
      return (pages: const <KoiPrintDocument>[], diagnostics: diagnostics);
    }
    return (pages: pages, diagnostics: diagnostics);
  }

  /// Ordered device actions for a prepared page, kept outside the paper layout.
  ///
  /// This lists authored operations only. It never opens a device connection.
  static List<String> deviceActions(
    KoiPrintDocument page, {
    KoiCommandProtocol labelProtocol = KoiCommandProtocol.tspl,
  }) {
    final elements = switch (page) {
      KoiTicketDocument() => page.elements,
      KoiLabelDocument() => page.elements,
    };
    final actions = <String>[];
    for (final item in elements) {
      final description = switch (item) {
        KoiLabelSetupElement(hasZplPrintRate: true)
            when labelProtocol == KoiCommandProtocol.zpl =>
          _zplPrintRateAction(item),
        KoiLabelSetupElement(cpclSensor: final sensor?)
            when labelProtocol == KoiCommandProtocol.cpcl =>
          _sensorAction(sensor, item.cpclSensorThreshold),
        KoiBeepElement() => _beepAction(item),
        KoiCashDrawerElement() =>
          '打开钱箱（引脚 ${item.pin == KoiCashDrawerPin.pin2 ? 2 : 5}）',
        KoiCutElement() =>
          '走纸 ${item.feedLines} 行后'
              '${item.mode == KoiCutMode.full ? '全切' : '半切'}',
        KoiLabelCutElement() => '切纸',
        KoiLabelFeedElement() => '走纸 ${item.dots} 点',
        KoiLabelBeepElement() when labelProtocol == KoiCommandProtocol.cpcl =>
          '蜂鸣 ${item.cpclDurationUnits * 125} ms',
        KoiLabelBeepElement() => '蜂鸣（SOUND ${item.level},${item.interval}）',
        KoiRawBytesElement() => '原始字节的设备效果未模拟',
        KoiRawCommandElement() => '原始指令的设备效果未模拟',
        _ => null,
      };
      if (description != null) actions.add(description);
    }
    return actions;
  }

  static String _sensorAction(KoiCpclSensor sensor, int? threshold) {
    final label = sensor == KoiCpclSensor.gap ? '间隙' : '黑标';
    final setting = threshold == null ? '' : '，阈值 $threshold';
    return '切换到$label传感器$setting（影响后续标签）';
  }

  static String _beepAction(KoiBeepElement item) {
    final count = item.escPosCount;
    final duration = item.escPosDurationUnits * 50;
    final adjusted = count != item.count || duration != item.durationMs;
    return '蜂鸣 $count 次，每次 $duration ms${adjusted ? '（已按设备步长和范围调整）' : ''}';
  }

  static String _zplPrintRateAction(KoiLabelSetupElement setup) {
    final rates = [
      if (setup.zplPrintSpeed?.isNotEmpty == true) '打印 ${setup.zplPrintSpeed}',
      if (setup.zplSlewSpeed?.isNotEmpty == true) '空白走纸 ${setup.zplSlewSpeed}',
      if (setup.zplBackfeedSpeed?.isNotEmpty == true)
        '回退 ${setup.zplBackfeedSpeed}',
    ];
    return '设置 ZPL ^PR 速度代号（${rates.join('，')}），影响后续标签，实际速度取决于机型';
  }

  /// 构建预览 Widget，按 [labelProtocol] 分隔多张结构化标签。
  ///
  /// [tsplPreviewValues] supplies simulated registers for this preview only.
  /// Missing values remain unknown. Never use them to compile a print.
  /// [tsplResources] supplies local stand-ins for device fonts and graphics.
  static Widget build({
    required KoiPrintDocument document,
    required double paperWidthPx,
    Color backgroundColor = Colors.white,
    Color textColor = Colors.black,
    String? fontFamily,
    KoiCommandProtocol labelProtocol = KoiCommandProtocol.tspl,
    bool rasterizeChinese = false,
    Map<String, String> tsplPreviewValues = const {},
    KoiTsplPreviewResources tsplResources = const KoiTsplPreviewResources(),
    int? dotsPerLine,
    KoiPrinterProfile? profile,
  }) {
    final useHostChinese =
        rasterizeChinese ||
        profile?.rasterizeLabelChinese == true ||
        profile?.supportsChinese == false;
    if (document is KoiLabelDocument &&
        document.elements.any(
          (element) => koiLabelNeedsHostText(
            element,
            protocol: labelProtocol,
            rasterizeChinese: useHostChinese,
          ),
        )) {
      return _HostTextPreview(
        document: document,
        paperWidthPx: paperWidthPx,
        backgroundColor: backgroundColor,
        textColor: textColor,
        protocol: labelProtocol,
        rasterizeChinese: useHostChinese,
        tsplPreviewValues: tsplPreviewValues,
        tsplResources: tsplResources,
        dotsPerLine: dotsPerLine ?? profile?.dotsPerLine,
      );
    }
    return switch (document) {
      KoiTicketDocument() => _buildFlowPreview(
        document,
        paperWidthPx: paperWidthPx,
        backgroundColor: backgroundColor,
        textColor: textColor,
        fontFamily: fontFamily ?? 'monospace',
        profile: profile,
      ),
      KoiLabelDocument() => _buildLabelPreview(
        document,
        tsplPreviewValues: tsplPreviewValues,
        tsplResources: tsplResources,
        protocol: labelProtocol,
        paperWidthPx: paperWidthPx,
        backgroundColor: backgroundColor,
        textColor: textColor,
      ),
    };
  }

  // ═══════════════════════════════════════════════════════════
  // 流式布局预览 (ESC/POS 小票)
  // ═══════════════════════════════════════════════════════════

  static Widget _buildFlowPreview(
    KoiTicketDocument document, {
    required double paperWidthPx,
    required Color backgroundColor,
    required Color textColor,
    required String fontFamily,
    required KoiPrinterProfile? profile,
  }) {
    final printWidth = !document.paperSizeExplicit && profile != null
        ? profile.dotsPerLine
        : document.paperSize.widthDots;
    var margin = 0;
    final children = <Widget>[];
    for (final element in document.elements) {
      if (element is KoiLeftMarginElement) {
        margin = element.dots.clamp(0, printWidth);
        continue;
      }
      final availableWidth = printWidth - margin;
      children.add(
        Padding(
          padding: EdgeInsets.only(left: margin.toDouble()),
          child: element is KoiTextRowElement
              ? _layoutRow(
                  element,
                  availableWidth,
                  textColor,
                  fontFamily,
                  document.codePage,
                )
              : _flowElement(
                  element,
                  textColor,
                  availableWidth.toDouble(),
                  fontFamily,
                  profile,
                  document.codePage,
                ),
        ),
      );
    }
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
          width: printWidth.toDouble(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children,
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
            width: KoiLayoutPlanner.textCellCount(segments[i], codePage) * 12.0,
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
    KoiPrinterProfile? profile,
    KoiCodePage codePage,
  ) {
    final capabilities =
        profile?.escPosCapabilities ?? const KoiEscPosCapabilities();
    return switch (element) {
      KoiTextElement() => _flowText(element, textColor, fontFamily),
      KoiTextRowElement() => _flowTextRow(element, textColor, fontFamily),
      KoiQrCodeElement() => _flowQrCode(
        element,
        textColor,
        fontFamily,
        profile,
      ),
      KoiBarcodeElement() => _flowBarcode(
        element,
        textColor,
        fontFamily,
        capabilities,
      ),
      KoiTicketImageElement() => _flowImage(
        element,
        paperWidth.round(),
        capabilities,
      ),
      KoiDividerElement() => _flowDivider(
        element,
        textColor,
        paperWidth,
        fontFamily,
        codePage,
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
    KoiPrinterProfile? profile,
  ) {
    final capabilities =
        profile?.escPosCapabilities ?? const KoiEscPosCapabilities();
    final (:strategy, :payloadRaster, :supported) = koiEscPosQrPlan(
      e,
      profile?.bestQrStrategy ?? KoiQrRenderStrategy.normal,
      false,
      supportsNativeQr: profile?.supportsQrCode ?? true,
    );
    if (!supported ||
        strategy == KoiQrRenderStrategy.img &&
            capabilities.qrImageMode == null) {
      return Text('当前机型不支持该二维码模式', style: TextStyle(color: color));
    }
    if (strategy == KoiQrRenderStrategy.barcode) {
      return _flowBarcode(
        KoiBarcodeElement(data: e.data, align: e.align),
        color,
        fontFamily,
        capabilities,
      );
    }
    final encoding = e.encodingExplicit
        ? e.encoding
        : profile?.qrEncoding ?? e.encoding;
    final payload =
        e.rawData ??
        (encoding == KoiQrEncoding.gbk
            ? koiGbk.encode(e.data)
            : utf8.encode(e.data));
    if (strategy == KoiQrRenderStrategy.img) {
      final raster = payloadRaster
          ? KoiLayoutPlanner.qrPayloadImage(
              payload,
              correction: e.correction,
              moduleDots: e.size.value,
            )
          : KoiLayoutPlanner.qrImage(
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
    KoiEscPosCapabilities capabilities,
  ) {
    final code128 = e.type == KoiBarcodeType.code128
        ? KoiEscPosCode128.tryParse(e.data)
        : null;
    if (e.type == KoiBarcodeType.code128 && code128 == null) {
      return const Text(
        '条码数据错误（Code 128）',
        style: TextStyle(color: Colors.red),
      );
    }
    final data = switch (e.type) {
      KoiBarcodeType.code128 => code128!.caption,
      KoiBarcodeType.code39 =>
        KoiLayoutPlanner.escPosCode39Data(e.data) ?? e.data,
      _ => e.data,
    };
    final widths = capabilities.barcodeWidths[e.width];
    final code93 = e.type == KoiBarcodeType.code93;
    final runs =
        code128?.runs(widths?.narrow ?? e.width) ??
        (widths == null && !code93
            ? const <int>[]
            : koiBinaryBarcodeRuns(
                e.type,
                data,
                narrow: widths?.narrow ?? e.width,
                wide: widths?.wide ?? e.width,
              ));
    final pattern = _barcode(e.type);
    final width = runs.isEmpty
        ? _barcodeWidth(pattern, data, widths?.narrow ?? e.width)
        : runs.fold<int>(0, (sum, run) => sum + run).toDouble();
    final labelStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: 14,
      fontWeight: FontWeight.bold,
      letterSpacing: 2,
      color: color,
    );
    final caption = code93
        ? String.fromCharCodes(
            data.codeUnits.map((byte) => byte < 32 || byte == 127 ? 32 : byte),
          )
        : data;
    final symbol = SizedBox(
      height: e.height.toDouble(),
      width: width,
      child: BarcodeWidget(
        barcode: runs.isEmpty
            ? pattern
            : _DotBarcodePattern(
                name: pattern.name,
                width: width.round(),
                rows: [runs],
              ),
        data: data,
        color: color,
        drawText: runs.isEmpty && e.textPosition != KoiBarcodeTextPosition.none,
        style: labelStyle,
        textPadding: 4,
        errorBuilder: (context, error) => Center(
          child: Text(
            '条码数据错误\n${e.data}',
            style: const TextStyle(color: Colors.red, fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
    return Container(
      alignment: _align(e.align),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: runs.isEmpty
          ? symbol
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (e.textPosition == KoiBarcodeTextPosition.above ||
                    e.textPosition == KoiBarcodeTextPosition.both)
                  Text(caption, style: labelStyle),
                symbol,
                if (e.textPosition == KoiBarcodeTextPosition.below ||
                    e.textPosition == KoiBarcodeTextPosition.both)
                  Text(caption, style: labelStyle),
              ],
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
        // Do not blend adjacent modules when scaling a one-bit dot grid.
        filterQuality: FilterQuality.none,
        color: inkColor,
        colorBlendMode: inkColor == null ? null : BlendMode.srcIn,
      );
    } on Object catch (error) {
      return Text('图片无法预览: $error', style: const TextStyle(color: Colors.red));
    }
  }

  static Widget _flowImage(
    KoiTicketImageElement e,
    int paperWidth,
    KoiEscPosCapabilities capabilities,
  ) {
    return Container(
      alignment: _align(e.align),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _previewImage(
        e.imageBytes,
        width: capabilities.imageWidth(
          e.renderMode,
          paperWidth,
          requestedDots: e.width,
        ),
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
    KoiCodePage codePage,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        KoiLayoutPlanner.divider(e, paperWidthPx.round(), codePage: codePage),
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
    required Map<String, String> tsplPreviewValues,
    required KoiTsplPreviewResources tsplResources,
    required KoiCommandProtocol protocol,
    required double paperWidthPx,
    required Color backgroundColor,
    required Color textColor,
  }) {
    Widget page(KoiLabelDocument label) {
      final resolved = protocol == KoiCommandProtocol.tspl
          ? tsplResources._resolve(label)
          : null;
      final paper = _buildPositionedPreview(
        resolved?.page ?? label,
        tsplPreviewValues: tsplPreviewValues,
        tsplResources: tsplResources,
        paperWidthPx: paperWidthPx,
        backgroundColor: backgroundColor,
        textColor: textColor,
        protocol: protocol,
      );
      if (resolved == null || resolved.notes.isEmpty) return paper;
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          paper,
          for (final note in resolved.notes)
            SizedBox(
              width: paperWidthPx,
              child: RichText(
                text: TextSpan(
                  style: TextStyle(color: textColor, fontSize: 12),
                  children: [
                    const TextSpan(
                      text: '预览提示  ',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    TextSpan(text: note),
                  ],
                ),
              ),
            ),
        ],
      );
    }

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
    required Map<String, String> tsplPreviewValues,
    required KoiTsplPreviewResources tsplResources,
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
    // CPCL sessions also use integral media dimensions. Scaling against
    // fractional dots shifts the last row and column into the paper clip.
    final integerGrid =
        protocol == KoiCommandProtocol.zpl ||
        (protocol == KoiCommandProtocol.cpcl && setup != null);
    final dotsPerMm = switch (protocol) {
      KoiCommandProtocol.zpl => koiZplDotsPerMillimeter(dpi),
      KoiCommandProtocol.tspl => KoiLayoutPlanner.tsplDotsPerMillimeter(dpi),
      _ => dpi / 25.4,
    };
    final rawWidth = (setup?.widthMm ?? 80) * dotsPerMm;
    final scale = labelWidth / (integerGrid ? rawWidth.round() : rawWidth);
    if (integerGrid && setup != null) {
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
              tsplPreviewValues: tsplPreviewValues,
              tsplResources: tsplResources,
            ),
          )
          .toList(),
    );
    if ((protocol == KoiCommandProtocol.zpl ||
            protocol == KoiCommandProtocol.tspl) &&
        setup != null) {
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
      // Keep the paper edge outside the printable dot grid. A decoration
      // border adds layout padding and shifts the origin at every DPI.
      foregroundDecoration: BoxDecoration(
        border: Border.all(
          color: Colors.grey.shade300,
          strokeAlign: BorderSide.strokeAlignOutside,
        ),
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      clipBehavior: Clip.hardEdge,
      child: fields,
    );
  }

  /// 渲染单个绝对定位的标签元素为 Flutter Widget
  static Widget renderPositionedElement(
    KoiLabelElement element,
    Color textColor,
    double scale, {
    KoiLabelDocument? document,
    Map<String, String> tsplPreviewValues = const {},
    KoiTsplPreviewResources tsplResources = const KoiTsplPreviewResources(),
    KoiCommandProtocol protocol = KoiCommandProtocol.tspl,
  }) {
    return switch (element) {
      KoiPositionedTextElement() => _posText(
        element,
        textColor,
        scale,
        protocol,
        tsplPreviewValues,
        tsplResources,
      ),
      KoiPositionedBarcodeElement() => _posBarcode(
        element,
        textColor,
        scale,
        protocol,
        document,
      ),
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
        transparentInk:
            protocol == KoiCommandProtocol.zpl ||
            element is KoiPreparedLabelTextImageElement,
      ),
      KoiLabelBlockTextElement() => _posBlockText(
        element,
        textColor,
        scale,
        protocol,
        tsplResources,
      ),
      KoiLabelCircleElement() => _posCircle(element, textColor, scale),
      KoiLabelEllipseElement() => _posEllipse(element, textColor, scale),
      KoiLabelDiagonalElement() => _posDiagonal(element, textColor, scale),
      KoiLabelPdf417Element() => _posPdf417(
        element,
        textColor,
        scale,
        protocol,
      ),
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
    KoiCommandProtocol protocol,
    Map<String, String> tsplPreviewValues,
    KoiTsplPreviewResources tsplResources,
  ) {
    var text = e.text;
    var simulated = false;
    if (e.tsplDeviceExpression) {
      if (protocol != KoiCommandProtocol.tspl) {
        text = '仅 TSPL 支持设备变量表达式';
      } else {
        try {
          final value = KoiTsplDeviceExpression.parse(e.text)
              .simulate(tsplPreviewValues);
          simulated = value != null;
          text = value ?? '变量当前值由打印机决定';
        } on FormatException {
          // The editor renders incomplete fields while the user is typing.
          text = '设备变量表达式无效';
        }
      }
    }
    final tspl = protocol == KoiCommandProtocol.tspl;
    final metrics = tspl ? koiTsplFontMetrics(e.font) : null;
    final family = tspl ? tsplResources.fontFamilies[e.font] : null;
    Widget glyphs = Text(
      text,
      style: TextStyle(
        fontFamily: family ?? 'monospace',
        fontSize: (metrics?.height ?? e.fontSize) * scale * 0.6,
        fontWeight: e.bold ? FontWeight.bold : FontWeight.normal,
        color: color,
      ),
    );
    // Only printable ASCII has a verifiable one-cell advance in these fonts.
    if (metrics != null &&
        text.isNotEmpty &&
        text.codeUnits.every((c) => c >= 32 && c < 127)) {
      glyphs = SizedBox(
        width: metrics.width * scale * text.length,
        height: metrics.height * scale,
        child: FittedBox(fit: BoxFit.fill, child: glyphs),
      );
    }
    if (simulated) {
      // A preview annotation must not increase the printed advance.
      glyphs = Stack(
        clipBehavior: Clip.none,
        children: [
          glyphs,
          const Positioned(
            top: 0,
            right: 0,
            child: FractionalTranslation(
              translation: Offset(1, 0),
              child: Text('（模拟）', style: TextStyle(fontSize: 10)),
            ),
          ),
        ],
      );
    }
    if (tspl && (e.tsplAlignment == 2 || e.tsplAlignment == 3)) {
      glyphs = FractionalTranslation(
        translation: Offset(e.tsplAlignment == 2 ? -0.5 : -1, 0),
        child: glyphs,
      );
    }
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: koiLabelClockwiseRotation(protocol, e.rotation) * math.pi / 180,
        alignment: Alignment.topLeft,
        child: Transform.scale(
          scaleX: e.xScale.toDouble(),
          scaleY: e.yScale.toDouble(),
          alignment: Alignment.topLeft,
          child: glyphs,
        ),
      ),
    );
  }

  static Widget _posBarcode(
    KoiPositionedBarcodeElement e,
    Color color,
    double scale,
    KoiCommandProtocol protocol,
    KoiLabelDocument? document,
  ) {
    final zpl = protocol == KoiCommandProtocol.zpl;
    final cpclVertical =
        protocol == KoiCommandProtocol.cpcl && e.rotation == 90;
    final Barcode barcode;
    final String data;
    final double width;
    final double height;
    var barHeight = e.height;
    ({String text, int x, int y, int width, int height})? caption;
    if (zpl) {
      try {
        final (:layout, :runs) = KoiZplRenderer.linearBarcodePattern(
          e,
          setup: document?.elements
              .whereType<KoiLabelSetupElement>()
              .firstOrNull,
        );
        barHeight =
            layout.heightDots -
            layout.captionHeightDots -
            layout.captionGapDots;
        final base = switch (layout.type) {
          '128' => _barcode(KoiBarcodeType.code128),
          'CODABAR' => Barcode.codabar(explicitStartStop: true),
          _ => _labelBarcode(layout.type),
        };
        barcode = runs.isEmpty
            ? base
            : _DotBarcodePattern(
                name: base.name,
                width: layout.widthDots,
                rows: [runs],
              );
        data = layout.displayData;
        width = layout.widthDots.toDouble();
        height = layout.heightDots.toDouble();
        if (layout.captionText case final text?) {
          caption = (
            text: text,
            x: layout.captionOffsetDots,
            y: barHeight + layout.captionGapDots,
            width: layout.captionWidthDots,
            height: layout.captionHeightDots,
          );
        }
      } on FormatException catch (error) {
        return Positioned(
          left: e.x * scale,
          top: e.y * scale,
          child: Text(
            error.message,
            style: TextStyle(color: Colors.red, fontSize: 10 * scale),
          ),
        );
      }
    } else {
      final base = _labelBarcode(e.type);
      data =
          protocol == KoiCommandProtocol.cpcl &&
              e.type.toUpperCase() == 'EAN8' &&
              e.data.length == 6
          ? '0${e.data}'
          : e.data;
      final binary = switch (e.type.toUpperCase()) {
        '93' || 'CODE93' => KoiBarcodeType.code93,
        '39' when protocol == KoiCommandProtocol.tspl => KoiBarcodeType.code39,
        '25' ||
        'I2OF5' ||
        'ITF' when protocol == KoiCommandProtocol.tspl => KoiBarcodeType.itf,
        'CODABAR' || 'CODA' when protocol == KoiCommandProtocol.tspl =>
          KoiBarcodeType.codabar,
        _ => null,
      };
      final runs = binary == null
          ? const <int>[]
          : koiBinaryBarcodeRuns(
              binary,
              data,
              narrow: e.narrow,
              wide: binary == KoiBarcodeType.code93
                  ? e.narrow
                  : KoiTsplRenderer.barcodeWideDots(e),
            );
      if (runs.isEmpty) {
        barcode = base;
        width = _barcodeWidth(barcode, data, e.narrow);
      } else {
        final dots = runs.fold(0, (sum, run) => sum + run);
        barcode = _DotBarcodePattern(
          name: base.name,
          width: dots,
          rows: [runs],
        );
        width = dots.toDouble();
      }
      height = e.height.toDouble();
    }
    final pattern = BarcodeWidget(
      barcode: barcode,
      data: data,
      drawText: !zpl && e.readable != 0,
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
    );
    return Positioned(
      left: e.x * scale,
      // CPCL VBARCODE uses a counterclockwise rotation and adds two dots to Y.
      top: (e.y + (cpclVertical ? 2 : 0)) * scale,
      child: Transform.rotate(
        angle: (cpclVertical ? -e.rotation : e.rotation) * math.pi / 180,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width * scale,
          height: height * scale,
          child: caption == null
              ? pattern
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SizedBox(
                      width: width * scale,
                      height: barHeight * scale,
                      child: pattern,
                    ),
                    Positioned(
                      left: caption.x * scale,
                      top: caption.y * scale,
                      width: caption.width * scale,
                      height: caption.height * scale,
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: Text(
                          caption.text,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ],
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
    if (protocol == KoiCommandProtocol.zpl) {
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
      final encoding = document == null ? koiGbk : koiLabelEncoding(document);
      bytes = encoding.encode(e.data);
    } on Object catch (error) {
      if (error is! FormatException && error is! UnsupportedError) rethrow;
      return Positioned(
        left: e.x * scale,
        top: e.y * scale,
        child: const Text('二维码编码不支持', style: TextStyle(color: Colors.red)),
      );
    }
    if (protocol == KoiCommandProtocol.cpcl &&
        e.cellSize >= 1 &&
        e.cellSize <= 65535 &&
        (e.rotation == 0 || e.rotation == 90)) {
      final ({Uint8List bytes, int widthDots}) raster;
      try {
        raster = KoiLayoutPlanner.qrPayloadImage(
          bytes,
          correction: correction,
          moduleDots: 1,
        );
      } on Exception {
        return Positioned(
          left: e.x * scale,
          top: e.y * scale,
          child: const Text('二维码数据超出容量', style: TextStyle(color: Colors.red)),
        );
      }
      final box = KoiLayoutPlanner.cpclQrBox(
        e,
        raster.widthDots - 2 * KoiLayoutPlanner.qrQuietZoneModules,
      );
      return Positioned(
        left: box.left * scale,
        top: box.top * scale,
        child: RotatedBox(
          quarterTurns: e.rotation == 90 ? 3 : 0,
          child: _previewImage(
            raster.bytes,
            threshold: KoiDitherThreshold.defaultValue,
            dither: KoiImageDitherMode.threshold,
            scale: scale * e.cellSize,
            inkColor: color,
          ),
        ),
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
    KoiCommandProtocol protocol,
    KoiTsplPreviewResources tsplResources,
  ) {
    final textAlign = switch (e.align) {
      1 => TextAlign.center,
      2 => TextAlign.right,
      3 => TextAlign.justify,
      _ => TextAlign.left,
    };
    final tspl = protocol == KoiCommandProtocol.tspl;
    final metrics = tspl ? koiTsplFontMetrics(e.font) : null;
    final family = tspl ? tsplResources.fontFamilies[e.font] : null;
    final lineHeight = (metrics?.height ?? 24) * scale * e.yScale.clamp(1, 10);
    final fontSize = lineHeight * 0.6;
    final justify = e.align == 3;

    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: koiLabelClockwiseRotation(protocol, e.rotation) * math.pi / 180,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: e.width * scale,
          height: e.height * scale,
          child: Text(
            justify
                ? e.text
                : KoiLayoutPlanner.blockLines(
                    e.text,
                    e.width,
                    e.xScale,
                  ).join('\n'),
            softWrap: justify,
            overflow: TextOverflow.clip,
            textAlign: textAlign,
            strutStyle: StrutStyle(
              fontSize: lineHeight,
              height: 1,
              leading: e.space > 0 ? e.space * scale / lineHeight : 0,
              forceStrutHeight: true,
            ),
            style: TextStyle(
              fontFamily: family ?? 'monospace',
              fontSize: fontSize,
              color: color,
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
    KoiCommandProtocol protocol,
  ) {
    final Barcode barcode;
    final int width;
    final int height;
    try {
      if (protocol == KoiCommandProtocol.zpl) {
        final pattern = KoiZplRenderer.pdf417Pattern(e);
        width = pattern.plan.widthDots;
        height = pattern.plan.heightDots;
        barcode = _DotBarcodePattern(
          name: 'PDF417',
          width: width ~/ pattern.plan.moduleDots,
          rows: pattern.rows.map(_DotBarcodePattern.moduleRuns).toList(),
        );
      } else {
        width = e.width;
        height = e.height;
        barcode = Barcode.pdf417();
      }
    } on FormatException catch (error) {
      return Positioned(
        left: e.x * scale,
        top: e.y * scale,
        child: Text(
          error.message,
          style: TextStyle(color: Colors.red, fontSize: 10 * scale),
        ),
      );
    }
    final rotation = switch (protocol) {
      KoiCommandProtocol.cpcl || KoiCommandProtocol.tspl => -e.rotation,
      _ => e.rotation,
    };
    return Positioned(
      left: e.x * scale,
      top: e.y * scale,
      child: Transform.rotate(
        angle: rotation * math.pi / 180,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width * scale,
          height: height * scale,
          child: BarcodeWidget(
            barcode: barcode,
            data: e.data,
            drawText: false,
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

class _HostTextPreview extends StatefulWidget {
  const _HostTextPreview({
    required this.document,
    required this.paperWidthPx,
    required this.backgroundColor,
    required this.textColor,
    required this.protocol,
    required this.rasterizeChinese,
    required this.tsplPreviewValues,
    required this.tsplResources,
    required this.dotsPerLine,
  });

  final KoiLabelDocument document;
  final double paperWidthPx;
  final Color backgroundColor;
  final Color textColor;
  final KoiCommandProtocol protocol;
  final bool rasterizeChinese;
  final Map<String, String> tsplPreviewValues;
  final KoiTsplPreviewResources tsplResources;
  final int? dotsPerLine;

  @override
  State<_HostTextPreview> createState() => _HostTextPreviewState();
}

class _HostTextPreviewState extends State<_HostTextPreview> {
  late Future<KoiLabelDocument> _document;

  Future<KoiLabelDocument> _prepare() => koiPrepareLabel(
    widget.document,
    protocol: widget.protocol,
    rasterizeChinese: widget.rasterizeChinese,
    dotsPerLine: widget.dotsPerLine,
  );

  @override
  void initState() {
    super.initState();
    _document = _prepare();
  }

  @override
  void didUpdateWidget(_HostTextPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document) ||
        oldWidget.protocol != widget.protocol ||
        oldWidget.rasterizeChinese != widget.rasterizeChinese ||
        oldWidget.dotsPerLine != widget.dotsPerLine) {
      _document = _prepare();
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
      return KoiPreviewRenderer._buildLabelPreview(
        snapshot.requireData,
        tsplPreviewValues: widget.tsplPreviewValues,
        tsplResources: widget.tsplResources,
        paperWidthPx: widget.paperWidthPx,
        backgroundColor: widget.backgroundColor,
        textColor: widget.textColor,
        protocol: widget.protocol,
      );
    },
  );
}

/// Adapts the command renderer's integer barcode geometry to BarcodeWidget.
class _DotBarcodePattern extends Barcode {
  const _DotBarcodePattern({
    required this.name,
    required this.width,
    required this.rows,
  });

  @override
  final String name;
  final int width;
  final List<List<int>> rows;

  @override
  Iterable<int> get charSet => Iterable.generate(95, (index) => index + 32);

  @override
  Iterable<BarcodeElement> makeBytes(
    Uint8List data, {
    required double width,
    required double height,
    bool drawText = false,
    double? fontHeight,
    double? textPadding,
  }) sync* {
    final dx = width / this.width;
    final labelHeight = drawText ? fontHeight ?? height * 0.2 : 0.0;
    final labelPadding = drawText ? textPadding ?? height * 0.05 : 0.0;
    final dy = math.max(0, height - labelHeight - labelPadding) / rows.length;
    for (var y = 0; y < rows.length; y++) {
      var x = 0;
      final runs = rows[y];
      for (var i = 0; i < runs.length; i++) {
        final length = runs[i];
        if (i.isEven) {
          yield BarcodeBar(
            left: x * dx,
            top: y * dy,
            width: length * dx,
            height: dy,
            black: true,
          );
        }
        x += length;
      }
    }
    if (drawText) {
      yield BarcodeText(
        left: 0,
        top: height - labelHeight,
        width: width,
        height: labelHeight,
        text: utf8.decode(data),
        align: BarcodeTextAlign.center,
      );
    }
  }

  static List<int> moduleRuns(Uint8List modules) {
    final runs = <int>[0];
    var ink = 1;
    for (final module in modules) {
      if (module == ink) {
        runs[runs.length - 1]++;
      } else {
        runs.add(1);
        ink = module;
      }
    }
    return runs;
  }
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
