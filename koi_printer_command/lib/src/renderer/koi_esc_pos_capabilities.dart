import 'dart:math' as math;

import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';

/// Actual widths in dots for one documented GS w setting.
typedef KoiEscPosBarWidths = ({int narrow, int wide});

/// Optional firmware-specific limits. Missing entries use the legacy defaults.
class KoiEscPosCapabilities {
  /// Defines only the capabilities established for this printer.
  const KoiEscPosCapabilities({
    this.codePageSlots = const {},
    this.barcodeWidths = const {},
    this.imageModes,
    this.maxImageWidthDots,
    this.maxRasterRows,
    this.cutModes,
    this.cutFeedLines,
    this.selectQrModel2 = false,
  });

  /// Maps the text encoding to its slot in this firmware's ESC t table.
  final Map<KoiCodePage, int> codePageSlots;

  /// Maps the GS w argument to the actual narrow and wide dot counts.
  final Map<int, KoiEscPosBarWidths> barcodeWidths;

  /// Known image modes. An empty set means the device cannot print images.
  final Set<KoiImageRenderMode>? imageModes;

  /// Maximum dot width accepted by the device's image commands.
  final int? maxImageWidthDots;

  /// Maximum rows per raster or graphics command.
  final int? maxRasterRows;

  /// Known cut modes. An empty set means no cutter is available.
  final Set<KoiCutMode>? cutModes;

  /// Model default for the number of lines fed before an automatic cut.
  final int? cutFeedLines;

  /// Sends GS ( k function 165 before the standard native QR sequence.
  final bool selectQrModel2;

  /// Resolves a safe image mode for automatic QR fallback.
  KoiImageRenderMode? get qrImageMode {
    final supported = imageModes;
    if (supported == null) return KoiImageRenderMode.raster;
    for (final mode in const [
      KoiImageRenderMode.raster,
      KoiImageRenderMode.graphics,
      KoiImageRenderMode.bitImage,
    ]) {
      if (supported.contains(mode)) return mode;
    }
    return null;
  }

  /// Caps the requested image width to the actual area left by the margin.
  int imageWidth(
    KoiImageRenderMode mode,
    int availableDots, {
    int? requestedDots,
  }) {
    final deviceWidth = math.min(
      math.min(availableDots, maxImageWidthDots ?? availableDots),
      65535,
    );
    final usable = mode == KoiImageRenderMode.bitImage
        ? deviceWidth
        : deviceWidth ~/ 8 * 8;
    return math.min(requestedDots ?? usable, usable);
  }
}

/// Shared QR strategy selection for preflight and encoding.
({KoiQrRenderStrategy strategy, bool payloadRaster, bool supported})
koiEscPosQrPlan(
  KoiQrCodeElement element,
  KoiQrRenderStrategy defaultStrategy,
  bool forceStrategy, {
  required bool supportsNativeQr,
}) {
  final explicit =
      forceStrategy ||
      element.strategyExplicit ||
      element.strategy != KoiQrRenderStrategy.normal;
  final strategy = forceStrategy
      ? defaultStrategy
      : explicit
      ? element.strategy
      : defaultStrategy;
  if (!supportsNativeQr && !explicit) {
    return (
      strategy: KoiQrRenderStrategy.img,
      payloadRaster: true,
      supported: true,
    );
  }
  return (
    strategy: strategy,
    payloadRaster: false,
    supported:
        supportsNativeQr ||
        strategy == KoiQrRenderStrategy.img ||
        strategy == KoiQrRenderStrategy.barcode,
  );
}
