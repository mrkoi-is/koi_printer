import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/src/encoding/koi_gbk.dart';
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';

/// A location-aware compiler diagnostic.
class KoiDiagnostic {
  /// Creates a [KoiDiagnostic] instance.
  const KoiDiagnostic(
    this.code,
    this.message, {
    this.path = 'document',
    this.property,
    this.isError = true,
  });

  /// Stable machine-readable diagnostic code.
  final String code;

  /// Human-readable explanation of the diagnostic.
  final String message;

  /// Document or indexed element path associated with this diagnostic.
  final String path;

  /// Optional property name within the diagnostic location.
  final String? property;

  /// Whether this diagnostic prevents transmission.
  final bool isError;
  @override
  String toString() =>
      '$code at $path${property == null ? '' : '.$property'}: $message';
}

/// Shared physical layout inputs; preview pixels are derived from these dots.
class KoiLayout {
  /// Creates a [KoiLayout] instance.
  const KoiLayout({required this.widthDots, required this.dpi});

  /// Effective printable width in printhead dots.
  final int widthDots;

  /// Physical printhead resolution used for dot-to-length conversion.
  final int dpi;
}

/// Typed compiler output. List access is read-only for migrating 0.2 callers.
class KoiRenderResult extends ListBase<List<int>> {
  /// Creates a [KoiRenderResult] instance.
  factory KoiRenderResult({
    required List<List<int>> chunks,
    required KoiLayout layout,
    List<KoiDiagnostic> diagnostics = const [],
  }) {
    final checked = List<KoiDiagnostic>.of(diagnostics);
    if (chunks.any((chunk) => chunk.any((byte) => byte < 0 || byte > 255))) {
      checked.add(
        const KoiDiagnostic(
          'invalidByte',
          'Encoded byte outside 0..255',
          property: 'chunks',
        ),
      );
    }
    if (!checked.any((d) => d.isError) &&
        (chunks.isEmpty || chunks.every((chunk) => chunk.isEmpty))) {
      checked.add(
        const KoiDiagnostic(
          'emptyOutput',
          'Renderer produced no bytes',
          property: 'chunks',
        ),
      );
    }
    return KoiRenderResult._(
      checked.any((d) => d.isError)
          ? const []
          : List.unmodifiable(chunks.map(List<int>.unmodifiable)),
      layout,
      List.unmodifiable(checked),
    );
  }

  KoiRenderResult._(this.chunks, this.layout, this.diagnostics);

  /// Immutable protocol byte blocks, empty when compilation fails.
  final List<List<int>> chunks;

  /// Physical metrics shared by preview and protocol compilation.
  final KoiLayout layout;

  /// Compiler errors and warnings with document or element locations.
  final List<KoiDiagnostic> diagnostics;

  /// Whether compilation has no error diagnostics.
  bool get isValid => !diagnostics.any((d) => d.isError);

  /// Throws a format error containing all blocking diagnostics.
  void throwIfInvalid() {
    if (!isValid) throw FormatException(diagnostics.join('\n'));
  }

  @override
  int get length => chunks.length;
  @override
  set length(int value) => throw UnsupportedError('Immutable render result');
  @override
  List<int> operator [](int index) => chunks[index];
  @override
  void operator []=(int index, List<int> value) =>
      throw UnsupportedError('Immutable render result');
}

/// Decode, composite onto white paper, resize and binarize once for all
/// protocols.
img.Image koiNormalizeImage(
  Uint8List bytes, {
  int? width,
  int threshold = 128,
  KoiImageDitherMode dither = KoiImageDitherMode.threshold,
}) {
  var source = img.decodeImage(bytes);
  if (source == null) throw const FormatException('Invalid image');
  if (width != null && width <= 0) {
    throw const FormatException('Invalid image width');
  }
  if (width != null && source.width > width) {
    source = img.copyResize(source, width: width);
  }
  source = source.convert(format: img.Format.uint8, numChannels: 4);
  final w = source.width;
  final h = source.height;
  final gray = List<double>.generate(w * h, (i) {
    final p = source!.getPixel(i % w, i ~/ w);
    return (p.r * .299 + p.g * .587 + p.b * .114) * p.a / 255 +
        255 * (1 - p.a / 255);
  });
  final output = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      final v = gray[i] < threshold ? 0 : 255;
      output.setPixelRgb(x, y, v, v, v);
      if (dither == KoiImageDitherMode.floydSteinberg) {
        final error = gray[i] - v;
        if (x + 1 < w) gray[i + 1] += error * 7 / 16;
        if (y + 1 < h) {
          if (x > 0) gray[i + w - 1] += error * 3 / 16;
          gray[i + w] += error * 5 / 16;
          if (x + 1 < w) gray[i + w + 1] += error / 16;
        }
      }
    }
  }
  return output;
}

/// Validate before the first protocol byte is emitted.
KoiRenderResult koiCompile(
  KoiPrintDocument document,
  KoiCommandProtocol protocol,
  List<List<int>> Function() encode, {
  int? dotsPerLine,
  KoiQrRenderStrategy? qrStrategy,
  bool forceQrStrategy = false,
}) {
  final errors = <KoiDiagnostic>[];
  final elements = switch (document) {
    KoiTicketDocument() => document.elements,
    KoiLabelDocument() => document.elements,
  };
  final setup = elements.whereType<KoiLabelSetupElement>().firstOrNull;
  final width =
      dotsPerLine ??
      (document is KoiTicketDocument
          ? document.paperSize.widthDots
          : ((setup?.widthMm ?? 80) * (setup?.dpi ?? 203) / 25.4).round());
  final layout = KoiLayout(
    widthDots: width,
    dpi: document is KoiTicketDocument
        ? document.paperSize.dpi
        : setup?.dpi ?? 203,
  );
  void fail(String code, String message, String path, [String? property]) =>
      errors.add(KoiDiagnostic(code, message, path: path, property: property));
  if ((protocol == KoiCommandProtocol.escPos) !=
      (document is KoiTicketDocument)) {
    fail(
      'protocolMismatch',
      'Document is incompatible with $protocol',
      'document',
    );
  }
  if (elements.isEmpty) {
    fail('emptyDocument', 'No printable elements', 'document');
  }
  if (width <= 0) {
    fail(
      'invalidSize',
      'Printable width must be positive',
      'document',
      'paperSize',
    );
  }
  if (document is KoiLabelDocument &&
      (setup == null ||
          elements.first is! KoiLabelSetupElement ||
          elements.whereType<KoiLabelSetupElement>().length != 1)) {
    fail(
      'labelSetup',
      'Exactly one leading label setup is required',
      'document',
    );
  }
  for (var i = 0; i < elements.length; i++) {
    final e = elements[i];
    final path = 'elements[$i]';
    void unsupported(String property) => fail(
      'unsupported',
      '$protocol cannot reliably express $property',
      path,
      property,
    );
    final parameter = switch (e) {
      KoiPositionedTextElement() => e.font,
      KoiLabelBlockTextElement() => e.font,
      KoiPositionedBarcodeElement() => e.type,
      KoiPositionedQrCodeElement() => e.eccLevel,
      _ => null,
    };
    if (parameter != null &&
        !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(parameter)) {
      fail('invalidParameter', 'Invalid protocol parameter', path);
    }
    if (e is KoiPositionedTextElement || e is KoiLabelBlockTextElement) {
      final (rotation, xScale, yScale) = switch (e) {
        KoiPositionedTextElement() => (e.rotation, e.xScale, e.yScale),
        KoiLabelBlockTextElement() => (e.rotation, e.xScale, e.yScale),
        _ => throw StateError('Exhaustive text types'),
      };
      if (![0, 90, 180, 270].contains(rotation) ||
          xScale < 1 ||
          yScale < 1 ||
          xScale > 10 ||
          yScale > 10) {
        fail('invalidTextSize', 'Invalid text rotation or scale', path);
      }
    }
    if (e is KoiPositionedBarcodeElement) {
      if (e.data.isEmpty ||
          e.data.codeUnits.any((c) => c < 32 || c > 126) ||
          e.height <= 0 ||
          e.narrow <= 0 ||
          e.wide <= 0 ||
          ![0, 1].contains(e.readable) ||
          ![0, 90, 180, 270].contains(e.rotation)) {
        fail(
          'invalidBarcode',
          'Invalid label barcode dimensions or data',
          path,
        );
      }
      final numeric = ['EAN13', 'EAN8', 'UPCA', 'UPCE', 'I2OF5', 'ITF'];
      if (numeric.contains(e.type.toUpperCase()) &&
          !RegExp(r'^\d+$').hasMatch(e.data)) {
        fail('barcodeCharacters', 'Digits required', path, 'data');
      }
      final lengths = switch (e.type.toUpperCase()) {
        'EAN13' => [12, 13],
        'EAN8' => [7, 8],
        'UPCA' => [11, 12],
        'UPCE' => [6, 7, 8],
        _ => null,
      };
      if (lengths != null && !lengths.contains(e.data.length) ||
          ['ITF', 'I2OF5'].contains(e.type.toUpperCase()) &&
              e.data.length.isOdd) {
        fail('barcodeLength', 'Invalid symbol length', path, 'data');
      }
      if (e.type.toUpperCase() == '39' &&
              !RegExp(r'^[0-9A-Z .$/+%\-]+$').hasMatch(e.data) ||
          e.type.toUpperCase() == 'CODABAR' &&
              !RegExp(r'^[A-Da-d][0-9$+\-./:]*[A-Da-d]$').hasMatch(e.data)) {
        fail('barcodeCharacters', 'Invalid symbol characters', path, 'data');
      }
      if (![
        '128',
        '39',
        '93',
        'EAN13',
        'EAN8',
        'UPCA',
        'UPCE',
        'I2OF5',
        'ITF',
        'CODABAR',
      ].contains(e.type.toUpperCase())) {
        unsupported('type');
      }
    }
    if (e is KoiPositionedQrCodeElement &&
        (e.data.isEmpty ||
            e.cellSize < 1 ||
            e.cellSize > 10 ||
            !['L', 'M', 'Q', 'H'].contains(e.eccLevel) ||
            ![0, 90, 180, 270].contains(e.rotation))) {
      fail('invalidQr', 'Invalid label QR parameters', path);
    }
    if (protocol == KoiCommandProtocol.tspl) {
      if (e is KoiPositionedTextElement) {
        if (e.bold) unsupported('bold');
        if (e.fontSize != 24) unsupported('fontSize');
      }
      if (e is KoiLabelPdf417Element &&
          (e.errorLevel != 1 || e.columns != 3 || e.rows != 0)) {
        unsupported('errorLevel/columns/rows; use verified TSPL option syntax');
      }
    }
    if (e is KoiLabelPdf417Element &&
        e.option.isNotEmpty &&
        !RegExp(r'^[A-Z]\d+(,[A-Z]\d+)*$').hasMatch(e.option)) {
      fail('invalidParameter', 'Invalid PDF417 option syntax', path, 'option');
    }
    final feed = switch (e) {
      KoiSpacerElement() => e.lines,
      KoiCutElement() => e.feedLines,
      _ => null,
    };
    if (feed != null && (feed < 0 || feed > 255)) {
      fail('invalidFeed', 'Feed lines must be in 0..255', path, 'lines');
    }
    if (e is KoiTicketForEachElement || e is KoiLabelForEachElement) {
      fail('unexpandedTemplate', 'Expand template before rendering', path);
    }
    // Validate original strings before layout can truncate a column or repeat
    // a divider. Only regular text may contain LF or CRLF line breaks.
    void checkText(String value, String property, {bool multiline = false}) {
      final text = multiline ? value.replaceAll('\r\n', '\n') : value;
      if (text.codeUnits.any(
        (c) => c == 127 || (c < 32 && !(multiline && c == 10)),
      )) {
        fail('invalidText', 'Control character in ticket text', path, property);
      }
    }

    if (e is KoiTextElement) {
      checkText(e.text, 'text', multiline: true);
    } else if (e is KoiDividerElement) {
      checkText(e.char, 'char');
    } else if (e is KoiTextRowElement) {
      if (e.columns.isEmpty || e.columns.any((c) => c.ratio <= 0)) {
        fail(
          'invalidRatio',
          'Column weights must be positive',
          path,
          'columns',
        );
      }
      for (var j = 0; j < e.columns.length; j++) {
        checkText(e.columns[j].text, 'columns[$j].text');
      }
    }
    if (e is KoiQrCodeElement) {
      final strategy = forceQrStrategy
          ? (qrStrategy ?? e.strategy)
          : (e.strategyExplicit || e.strategy != KoiQrRenderStrategy.normal
                ? e.strategy
                : qrStrategy ?? KoiQrRenderStrategy.normal);
      try {
        final payload =
            e.rawData ??
            (e.encoding == KoiQrEncoding.gbk
                ? koiGbk.encode(e.data)
                : utf8.encode(e.data));
        if (payload.isEmpty || payload.any((b) => b < 0 || b > 255)) {
          fail('invalidQr', 'QR payload must contain octets', path, 'data');
        }
        if (payload.length > 7089) {
          fail(
            'qrLength',
            'QR payload exceeds protocol capacity',
            path,
            'data',
          );
        }
        if (payload.isNotEmpty &&
            payload.length <= 7089 &&
            strategy != KoiQrRenderStrategy.barcode) {
          final modules = strategy == KoiQrRenderStrategy.img
              ? KoiLayoutPlanner.qrModules(e.data, correction: e.correction)
              : KoiLayoutPlanner.qrPayloadModules(
                  payload,
                  correction: e.correction,
                );
          if (modules * e.size.value > width) {
            fail('qrWidth', 'QR symbol exceeds printable width', path, 'size');
          }
        }
        if (strategy == KoiQrRenderStrategy.original && payload.length > 255) {
          fail(
            'unsupported',
            'Legacy QR length cannot be represented',
            path,
            'data',
          );
        }
        if (strategy == KoiQrRenderStrategy.zk &&
                e.encoding != KoiQrEncoding.gbk ||
            strategy == KoiQrRenderStrategy.img &&
                e.encoding == KoiQrEncoding.gbk) {
          unsupported('encoding');
        }
        if (strategy == KoiQrRenderStrategy.barcode) {
          if (payload.any((byte) => byte < 32 || byte > 126) ||
              e.data.contains('{') ||
              e.data.contains('}') ||
              payload.length > 253) {
            fail(
              'unsupported',
              '1D fallback requires printable ASCII without control prefixes, '
                  'at most 253 bytes',
              path,
              'data',
            );
          }
          if (e.size != KoiQrSize.size6 ||
              e.correction != KoiQrCorrection.medium) {
            unsupported('size/correction in 1D fallback');
          }
        }
        if (e.rawData != null &&
            {
              KoiQrRenderStrategy.img,
              KoiQrRenderStrategy.barcode,
              KoiQrRenderStrategy.zk,
            }.contains(strategy)) {
          fail(
            'unsupported',
            'Raw payload unsupported by selected QR strategy',
            path,
            'rawData',
          );
        }
      } on Object catch (error) {
        fail('invalidQr', error.toString(), path, 'data');
      }
    }
    if (e is KoiBarcodeElement) {
      final text = e.data;
      if (text.isEmpty ||
          text.codeUnits.any((c) => c < 32 || c > 126) ||
          e.height < 1 ||
          e.height > 255 ||
          e.width < 2 ||
          e.width > 6) {
        fail('invalidBarcode', 'Invalid barcode data or dimensions', path);
      }
      final length =
          text.length +
          (e.type == KoiBarcodeType.code128 && !text.startsWith('{') ? 2 : 0);
      if (length > 255 ||
          (e.type == KoiBarcodeType.code128 &&
              text.contains('{') &&
              !RegExp(r'^\{[ABC][^{}]*$').hasMatch(text))) {
        fail(
          'barcodeLength',
          'Invalid Code128 control sequence or byte length',
          path,
          'data',
        );
      }
      if (e.type == KoiBarcodeType.code128 &&
          (text.startsWith('{C') || text.startsWith('{A'))) {
        unsupported('controlPrefix; use explicit raw bytes for Code A/C');
      }
      if (e.type == KoiBarcodeType.codabar &&
          !RegExp(r'^[A-Da-d][0-9$+\-./:]*[A-Da-d]$').hasMatch(text)) {
        fail(
          'barcodeCharacters',
          'CODABAR needs start/stop and valid data',
          path,
          'data',
        );
      }
      final numeric = {
        KoiBarcodeType.upcA,
        KoiBarcodeType.upcE,
        KoiBarcodeType.jan13,
        KoiBarcodeType.jan8,
        KoiBarcodeType.itf,
      };
      if (numeric.contains(e.type) && !RegExp(r'^\d+$').hasMatch(text)) {
        fail('barcodeCharacters', 'Digits required', path, 'data');
      }
      final lengths = switch (e.type) {
        KoiBarcodeType.upcA => [11, 12],
        KoiBarcodeType.upcE => [6, 7, 8],
        KoiBarcodeType.jan13 => [12, 13],
        KoiBarcodeType.jan8 => [7, 8],
        _ => null,
      };
      if (lengths != null && !lengths.contains(text.length)) {
        fail('barcodeLength', 'Invalid symbol length', path, 'data');
      }
      if (e.type == KoiBarcodeType.itf && text.length.isOdd) {
        fail('barcodeLength', 'ITF requires even length', path, 'data');
      }
      if (e.type == KoiBarcodeType.code39 &&
          !RegExp(r'^[0-9A-Z .$/+%\-]+$').hasMatch(text)) {
        fail('barcodeCharacters', 'Invalid CODE39 character', path, 'data');
      }
    }
    if (e is KoiRawBytesElement && e.bytes.any((b) => b < 0 || b > 255)) {
      fail('invalidByte', 'Raw byte out of range', path);
    }
    if (e is KoiLabelSetupElement &&
        (e.widthMm <= 0 || e.heightMm <= 0 || e.dpi <= 0)) {
      fail('invalidSize', 'Invalid media dimensions', path);
    }
    if (e is KoiLabelPrintElement && e.copies <= 0) {
      fail(
        'copies',
        'Print copies must be positive',
        path,
      );
    }
    if (protocol != KoiCommandProtocol.escPos) {
      final text = switch (e) {
        KoiPositionedTextElement() => e.text,
        KoiLabelBlockTextElement() => e.text,
        KoiPositionedBarcodeElement() => e.data,
        KoiPositionedQrCodeElement() => e.data,
        KoiLabelPdf417Element() => e.data,
        _ => null,
      };
      if (text != null &&
          (text.contains('"') ||
              text.contains('\r') ||
              (e is! KoiLabelBlockTextElement && text.contains('\n')) ||
              text.codeUnits.any((c) => c < 32 && c != 10))) {
        fail(
          'invalidText',
          'Unsupported protocol delimiter in ordinary data',
          path,
        );
      }
    }
    if (protocol == KoiCommandProtocol.cpcl) {
      if (e is KoiLabelSetupElement) {
        if (e.direction != KoiLabelDirection.forward) unsupported('direction');
        if (e.referenceX != 0 || e.referenceY != 0) unsupported('reference');
        if (e.paperType != KoiLabelPaperType.gap) {
          unsupported('paperType');
        }
      }
      if (e is KoiLabelBlockTextElement) {
        if (e.align != 0) unsupported('align');
        if (e.fit != 0) unsupported('fit');
      }
      if (e is KoiLabelPrintElement && e.sets != 1) unsupported('sets');
      if (e is KoiLabelBeepElement && e.level != 0) unsupported('level');
      if (e is KoiLabelPdf417Element) {
        if (e.width != 200 || e.height != 100) unsupported('width/height');
        if (e.option.isNotEmpty) unsupported('option');
        if (![0, 90].contains(e.rotation)) unsupported('rotation');
      }
      if (e is KoiLabelCircleElement || e is KoiLabelEllipseElement) {
        fail('unsupported', 'No verified native CPCL mapping', path);
      }
      if (e is KoiPositionedBarcodeElement && ![0, 90].contains(e.rotation)) {
        fail(
          'unsupported',
          'CPCL supports horizontal or vertical barcode only',
          path,
          'rotation',
        );
      }
      if (e is KoiPositionedQrCodeElement && e.rotation != 0) {
        fail('unsupported', 'CPCL rotated QR is unsupported', path, 'rotation');
      }
    }
    if (e is KoiTicketImageElement || e is KoiLabelImageElement) {
      try {
        final data = e is KoiTicketImageElement
            ? e.imageBytes
            : (e as KoiLabelImageElement).imageBytes;
        final decoded = img.decodeImage(data);
        if (decoded == null) {
          fail('invalidImage', 'Image cannot be decoded', path);
        } else if (e is KoiTicketImageElement) {
          final maxWidth = e.width ?? width;
          final normalized = koiNormalizeImage(
            data,
            width: maxWidth,
            threshold: e.threshold,
            dither: e.ditherMode,
          );
          final encodedWidth = e.renderMode == KoiImageRenderMode.raster
              ? (normalized.width + 7) ~/ 8
              : normalized.width;
          if (encodedWidth > 65535 ||
              (e.renderMode == KoiImageRenderMode.raster &&
                  normalized.height > 65535)) {
            fail(
              'imageSize',
              'Image exceeds protocol field capacity',
              path,
              'width/height',
            );
          }
        }
      } on Object catch (error) {
        fail('invalidImage', error.toString(), path);
      }
    }
  }
  if (errors.isNotEmpty) {
    return KoiRenderResult(chunks: [], layout: layout, diagnostics: errors);
  }
  try {
    final chunks = encode();
    if (chunks.isEmpty || chunks.every((c) => c.isEmpty)) {
      fail('emptyOutput', 'Renderer produced no bytes', 'document');
    }
    if (chunks.any((c) => c.any((b) => b < 0 || b > 255))) {
      fail('invalidByte', 'Encoded byte outside 0..255', 'document');
    }
    return KoiRenderResult(
      chunks: errors.isEmpty ? chunks : [],
      layout: layout,
      diagnostics: errors,
    );
  } on Object catch (error) {
    fail('encoding', error.toString(), 'document');
    return KoiRenderResult(chunks: [], layout: layout, diagnostics: errors);
  }
}

/// Frozen physical and protocol overrides for compilation.
class KoiRenderContext {
  /// Creates a [KoiRenderContext] instance.
  const KoiRenderContext({this.dotsPerLine, this.qrStrategy});

  /// Optional printable dot width override.
  final int? dotsPerLine;

  /// Native QR strategy override; null permits device defaults.
  final KoiQrRenderStrategy? qrStrategy;
}

/// PNG representation of the exact image preprocessing used by the encoders.
Uint8List koiPreviewImageBytes(
  Uint8List bytes, {
  int? width,
  int threshold = 128,
  KoiImageDitherMode dither = KoiImageDitherMode.threshold,
}) => koiPreviewImageData(
  bytes,
  width: width,
  threshold: threshold,
  dither: dither,
).bytes;

/// Normalized PNG and actual dot dimensions, shared with preview geometry.
({Uint8List bytes, int widthDots, int heightDots}) koiPreviewImageData(
  Uint8List bytes, {
  int? width,
  int threshold = 128,
  KoiImageDitherMode dither = KoiImageDitherMode.threshold,
}) {
  final image = koiNormalizeImage(
    bytes,
    width: width,
    threshold: threshold,
    dither: dither,
  );
  return (
    bytes: Uint8List.fromList(img.encodePng(image)),
    widthDots: image.width,
    heightDots: image.height,
  );
}
