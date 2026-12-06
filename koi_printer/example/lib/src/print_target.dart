import 'package:flutter/foundation.dart';
import 'package:koi_printer/koi_printer.dart';

/// A role can still be connected to the old printer while a rebind is pending.
/// Check both the saved selection and the live endpoint before using it.
KoiPrinterAdapter? boundPrinter(
  KoiPrinterManager manager, {
  required bool label,
  KoiConnectionConfig? expected,
}) {
  final binding = label
      ? manager.storage.getLabelPrinter()
      : manager.storage.getTicketPrinter();
  final adapter = label ? manager.labelAdapter : manager.ticketAdapter;
  final config = adapter?.config;
  if (binding == null || config == null) return null;
  final selected = binding.config.toMap();
  if (expected != null && !mapEquals(expected.toMap(), selected)) return null;
  final resolved = koiResolveConnectionConfig(
    binding.config,
    label ? manager.labelProfile : manager.ticketProfile,
  );
  return mapEquals(config.toMap(), resolved.toMap()) ? adapter : null;
}

/// These examples use TSPL labels without a cutter and ESC/POS receipts.
KoiPrintConfig examplePrintConfig(
  KoiPrintConfig config, {
  required bool label,
}) => config.copyWith(
  renderer: config.renderer.copyWith(
    protocol: label ? KoiCommandProtocol.tspl : KoiCommandProtocol.escPos,
  ),
  cutBehavior: label ? KoiCutBehavior.noCut : config.cutBehavior,
);
