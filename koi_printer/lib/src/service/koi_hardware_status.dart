import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// Detailed, protocol-aware hardware status. Unknown never means ready.
class KoiHardwareStatus {
  /// Creates a status snapshot with independently reported device faults.
  const KoiHardwareStatus({
    required this.state,
    this.faults = const {},
    this.raw = const [],
  });

  /// Ready, unknown, unsupported, or a device fault.
  final KoiPrinterHardwareState state;

  /// All faults positively reported by the device, without guessing overheat.
  final Set<String> faults;

  /// Raw response bytes useful for model-specific diagnostics.
  final List<int> raw;
}

/// Performs only status queries supported by the selected protocol.
Future<KoiHardwareStatus> koiQueryHardwareStatus(
  KoiPrinterAdapter adapter,
  KoiCommandProtocol protocol,
) async {
  if (protocol != KoiCommandProtocol.escPos) {
    return const KoiHardwareStatus(state: KoiPrinterHardwareState.unsupported);
  }
  if (!adapter.isReady) {
    return const KoiHardwareStatus(state: KoiPrinterHardwareState.unknown);
  }
  try {
    final offlineBytes = await adapter.sendAndReceive(
      KoiEscPosStatusQuery.queryOfflineCause(),
    );
    if (!KoiEscPosStatusQuery.isStatusResponse(offlineBytes)) {
      return const KoiHardwareStatus(state: KoiPrinterHardwareState.unknown);
    }
    final status = KoiEscPosStatusQuery.parseOfflineCause(offlineBytes.single);
    final faults = <String>{
      if (status.coverOpen) 'coverOpen',
      if (status.paperEnd) 'outOfPaper',
      if (status.feedButtonPressed) 'feedButtonPressed',
    };
    final raw = List<int>.of(offlineBytes);
    if (status.errorOccurred) {
      faults.add('deviceError');
      try {
        final errors = await adapter.sendAndReceive(
          KoiEscPosStatusQuery.queryErrorStatus(),
        );
        raw.addAll(errors);
        if (KoiEscPosStatusQuery.isStatusResponse(errors)) {
          final parsed = KoiEscPosStatusQuery.parseErrorStatus(errors.single);
          if (parsed.recoverableError) faults.add('recoverableError');
          if (parsed.cutterError) faults.add('cutterError');
          if (parsed.unrecoverableError) faults.add('unrecoverableError');
          if (parsed.autoRecoverableError) faults.add('autoRecoverableError');
        }
      } on Object {
        // The first reply already established a fault. Missing details do not
        // invalidate it.
      }
    }
    return KoiHardwareStatus(
      state: faults.isEmpty
          ? KoiPrinterHardwareState.ready
          : KoiPrinterHardwareState.error,
      faults: Set.unmodifiable(faults),
      raw: List.unmodifiable(raw),
    );
  } on Object {
    return const KoiHardwareStatus(state: KoiPrinterHardwareState.unknown);
  }
}
