import 'dart:math' as math;

import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';

/// Actual widths in dots for one documented GS w setting.
typedef KoiEscPosBarWidths = ({int narrow, int wide});

/// Explicit Epson APG 10.13 contracts. Select only after confirming that
/// the documented revision applies to the device. Never infer from an alias.
/// A zero denotes an excluded command, not an unknown upper bound.
enum KoiEpsonApg1013 {
  /// TM-J2000 recorded limits.
  j2000('TM-J2000', 4607, 576),

  /// TM-J2100 recorded limits.
  j2100('TM-J2100', 4607, 576),

  /// TM-T90 recorded limits.
  t90('TM-T90', 4095, 288),

  /// TM-L90 recorded limits.
  l90('TM-L90', 4095, 0),

  /// TM-T88IV recorded limits.
  t88IV('TM-T88IV', 2303, 288),

  /// TM-T20 recorded limits.
  t20('TM-T20', 2303, 288),

  /// TM-T88V recorded limits.
  t88V('TM-T88V', 2303, 288),

  /// TM-T70 recorded limits.
  t70('TM-T70', 2303, 288),

  /// TM-U220 recorded limits.
  u220('TM-U220', 0, 288),

  /// TM-P60 recorded limits.
  p60('TM-P60', 0, 0),

  /// TM-U230 recorded limits.
  u230('TM-U230', 0, 0);

  const KoiEpsonApg1013(this.model, this.rasterRows, this.nvHeight);

  /// Exact model identifier in the guide.
  final String model;

  /// GS v 0, pp. 306–307, in dots.
  final int rasterRows;

  /// FS q, p. 302, height in eight-dot units.
  final int nvHeight;
}

/// Optional firmware-specific limits. Missing entries use the legacy defaults.
class KoiEscPosCapabilities {
  /// Defines only the capabilities established for this printer.
  const KoiEscPosCapabilities({
    this.codePageSlots = const {},
    this.barcodeWidths = const {},
    this.imageModes,
    this.maxImageWidthDots,
    this.maxRasterRows,
    this.apg1013,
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

  /// Verified historical command limits, independent of model name matching.
  final KoiEpsonApg1013? apg1013;

  /// The APG raster ceiling does not apply to GS ( L graphics.
  int get rasterRowLimit => math.min(
    maxRasterRows ?? 65535,
    apg1013?.rasterRows ?? 65535,
  );

  /// Intersect configured modes with explicit historical exclusions.
  bool supportsImageMode(KoiImageRenderMode mode) =>
      (mode != KoiImageRenderMode.raster || rasterRowLimit > 0) &&
      (imageModes?.contains(mode) ?? true);

  /// Known cut modes. An empty set means no cutter is available.
  final Set<KoiCutMode>? cutModes;

  /// Model default for the number of lines fed before an automatic cut.
  final int? cutFeedLines;

  /// Sends GS ( k function 165 before the standard native QR sequence.
  final bool selectQrModel2;

  /// Resolves a safe image mode for automatic QR fallback.
  KoiImageRenderMode? get qrImageMode {
    final supported = imageModes;
    if (supported == null) {
      return rasterRowLimit > 0 ? KoiImageRenderMode.raster : null;
    }
    for (final mode in const [
      KoiImageRenderMode.raster,
      KoiImageRenderMode.graphics,
      KoiImageRenderMode.bitImage,
    ]) {
      if (supportsImageMode(mode)) return mode;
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
