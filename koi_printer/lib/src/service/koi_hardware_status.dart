import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// Detailed, protocol-aware hardware status. Unknown never means ready.
class KoiHardwareStatus {
  /// Creates a status snapshot with independently reported device faults.
  const KoiHardwareStatus({
    required this.state,
    this.faults = const {},
    this.warnings = const {},
    this.raw = const [],
  });

  /// Operational state, including busy when the printer is occupied.
  final KoiPrinterHardwareState state;

  /// All faults positively reported by the device, without guessing overheat.
  final Set<String> faults;

  /// Observed warning flags that can coexist with a ready state.
  final Set<String> warnings;

  /// Raw response bytes useful for model-specific diagnostics.
  final List<int> raw;
}

const _unknownStatus = KoiHardwareStatus(
  state: KoiPrinterHardwareState.unknown,
);

/// Performs only status queries supported by the selected protocol.
Future<KoiHardwareStatus> koiQueryHardwareStatus(
  KoiPrinterAdapter adapter,
  KoiCommandProtocol protocol,
) async {
  if (!adapter.isReady) {
    return _unknownStatus;
  }
  final session = adapter.sessionId;
  final result = await (switch (protocol) {
    KoiCommandProtocol.escPos => _queryEscPosStatus(adapter, session),
    KoiCommandProtocol.tspl => _queryStatusFrame(adapter, const [
      0x1b,
      0x21,
      0x53,
    ], _decodeTsplStatus),
    KoiCommandProtocol.cpcl => _queryStatusFrame(adapter, const [
      0x1b,
      0x68,
    ], _decodeCpclStatus),
    KoiCommandProtocol.zpl => _queryStatusFrame(
      adapter,
      KoiZplStatusQuery.queryPrinterStatus(),
      _decodeZplStatus,
    ),
  });
  return adapter.isReady && adapter.sessionId == session
      ? result
      : _unknownStatus;
}

Future<KoiHardwareStatus> _queryEscPosStatus(
  KoiPrinterAdapter adapter,
  int session,
) async {
  try {
    final offlineBytes = (await adapter.sendAndReceive(
      KoiEscPosStatusQuery.queryOfflineCause(),
    )).data!;
    if (!adapter.isReady || adapter.sessionId != session) return _unknownStatus;
    if (!KoiEscPosStatusQuery.isStatusResponse(offlineBytes)) {
      return KoiHardwareStatus(
        state: KoiPrinterHardwareState.unknown,
        raw: List.unmodifiable(offlineBytes),
      );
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
        final errors = (await adapter.sendAndReceive(
          KoiEscPosStatusQuery.queryErrorStatus(),
        )).data!;
        raw.addAll(errors);
        if (KoiEscPosStatusQuery.isStatusResponse(errors)) {
          final parsed = KoiEscPosStatusQuery.parseErrorStatus(errors.single);
          if (parsed.recoverableError) faults.add('recoverableError');
          if (parsed.cutterError) faults.add('cutterError');
          if (parsed.unrecoverableError) faults.add('unrecoverableError');
          if (parsed.autoRecoverableError) faults.add('autoRecoverableError');
        }
      } on Object catch (error) {
        if (error is KoiConnectionException && error.reply != null) {
          raw.addAll(error.reply!.rawBytes);
        }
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
  } on Object catch (error) {
    return _statusReadFailure(error);
  }
}

Future<KoiHardwareStatus> _queryStatusFrame(
  KoiPrinterAdapter adapter,
  List<int> query,
  KoiHardwareStatus? Function(List<int>) decode,
) async {
  try {
    final raw = (await adapter.sendAndReceive(query)).data!;
    return decode(raw) ??
        KoiHardwareStatus(state: KoiPrinterHardwareState.unknown, raw: raw);
  } on Object catch (error) {
    return _statusReadFailure(error);
  }
}

KoiHardwareStatus _statusReadFailure(Object error) => KoiHardwareStatus(
  raw: error is KoiConnectionException
      ? error.reply?.rawBytes ?? const []
      : const [],
  state:
      error is KoiConnectionException &&
          error.code == KoiConnectionErrorCode.unsupported
      ? KoiPrinterHardwareState.unsupported
      : KoiPrinterHardwareState.unknown,
);

KoiHardwareStatus? _decodeCpclStatus(List<int> raw) {
  final status = KoiCpclStatusReply.tryDecodePrimary(raw);
  if (status == null) return null;
  return _labelStatus(
    raw,
    faults: {
      if (status.paperOut) 'outOfPaper',
      if (status.headOpen) 'coverOpen',
    },
    warnings: {
      if (status.batteryLow) 'batteryLow',
      // ESC h bit 4 stays set until an explicit ESC N. A read must
      // not acknowledge the reset on behalf of the caller.
      if (status.resetPending) 'resetPending',
    },
    busy: status.busy,
  );
}

KoiHardwareStatus? _decodeTsplStatus(List<int> raw) {
  final status = KoiTsplExtendedStatus.tryDecode(raw);
  if (status == null) return null;
  return _labelStatus(
    raw,
    faults: {
      if (status.activity == KoiTsplPrinterActivity.error ||
          status.mechanismErrorFlags != 0 ||
          status.mediaErrorFlags != 0)
        'deviceError',
      if (status.printheadOverheated) 'printheadOverTemperature',
      if (status.motorOverheated) 'motorOverTemperature',
      if (status.printheadError) 'printheadError',
      if (status.cutterJammed) 'cutterError',
      if (status.insufficientMemory) 'insufficientMemory',
      if (status.paperEmpty) 'outOfPaper',
      if (status.paperJammed) 'paperJam',
      if (status.ribbonEmpty) 'ribbonOut',
      if (status.ribbonJammed) 'ribbonJam',
      if (status.printheadOpen) 'coverOpen',
    },
    warnings: {
      if (status.warningFlags & 0x14 != 0) 'deviceWarning',
      if (status.paperLow) 'paperLow',
      if (status.ribbonLow) 'ribbonLow',
      if (status.receiveBufferFull) 'receiveBufferFull',
      if (status.unhealthyDots) 'badPrintheadElement',
    },
    busy:
        status.activity != KoiTsplPrinterActivity.normal ||
        status.receiveBufferFull,
  );
}

KoiHardwareStatus? _decodeZplStatus(List<int> raw) {
  final status = KoiZplStatusQuery.parse(raw);
  if (status == null) return null;
  final (errorUpper, errorLower) = status.errors;
  final (warningUpper, warningLower) = status.warnings;
  return _labelStatus(
    raw,
    faults: {
      if (errorUpper != 0 || errorLower != 0) 'deviceError',
      for (final (mask, fault) in _zplErrors)
        if (errorLower & mask != 0) fault,
    },
    warnings: {
      if (warningUpper != 0 || warningLower & ~0xfff != 0) 'deviceWarning',
      for (final (mask, warning) in _zplWarnings)
        if (warningLower & mask != 0) warning,
    },
  );
}

KoiHardwareStatus _labelStatus(
  List<int> raw, {
  required Set<String> faults,
  required Set<String> warnings,
  bool busy = false,
}) => KoiHardwareStatus(
  state: faults.isNotEmpty
      ? KoiPrinterHardwareState.error
      : busy
      ? KoiPrinterHardwareState.busy
      : KoiPrinterHardwareState.ready,
  faults: Set.unmodifiable(faults),
  warnings: Set.unmodifiable(warnings),
  raw: raw,
);

// Zebra ~HQES error group 1, in nibble order from right to left.
const _zplErrors = [
  (0x00001, 'outOfPaper'),
  (0x00002, 'ribbonOut'),
  (0x00004, 'coverOpen'),
  (0x00008, 'cutterError'),
  (0x00010, 'printheadOverTemperature'),
  (0x00020, 'motorOverTemperature'),
  (0x00040, 'badPrintheadElement'),
  (0x00080, 'printheadDetectionError'),
  (0x00100, 'invalidFirmwareConfig'),
  (0x00200, 'printheadThermistorOpen'),
  (0x01000, 'paperJamDuringRetract'),
  (0x02000, 'presenterNotRunning'),
  (0x04000, 'paperFeedError'),
  (0x08000, 'clearPaperPathFailed'),
  (0x10000, 'paused'),
  (0x20000, 'retractTimedOut'),
  (0x40000, 'blackMarkCalibrationError'),
  (0x80000, 'blackMarkNotFound'),
];

const _zplWarnings = [
  (0x001, 'calibrateMedia'),
  (0x002, 'cleanPrinthead'),
  (0x004, 'replacePrinthead'),
  (0x008, 'paperLow'),
  (0x010, 'paperBeforeHead'),
  (0x020, 'blackMarkDetected'),
  (0x040, 'paperAfterHead'),
  (0x080, 'presenterLoopReady'),
  (0x100, 'presenterSensor'),
  (0x200, 'retractReady'),
  (0x400, 'paperRetracting'),
  (0x800, 'paperAtBin'),
];
