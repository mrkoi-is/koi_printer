import 'package:flutter/foundation.dart';
import 'package:koi_printer/koi_printer.dart';

/// Explicitly selected profile for a ZPL II printer connected over TCP.
const exampleZplProfileId = 'zpl_203_tcp';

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

/// Selects the example label protocol from the connected printer profile.
KoiPrintConfig examplePrintConfig(
  KoiPrintConfig config, {
  required bool label,
  KoiPrinterProfile? labelProfile,
}) {
  var protocol = KoiCommandProtocol.escPos;
  if (label) {
    protocol = labelProfile?.protocols.contains(KoiCommandProtocol.zpl) == true
        ? KoiCommandProtocol.zpl
        : KoiCommandProtocol.tspl;
  }
  return config.copyWith(
    renderer: config.renderer.copyWith(protocol: protocol),
    cutBehavior: label ? KoiCutBehavior.noCut : config.cutBehavior,
  );
}
