part of 'koi_native_commands.dart';

/// One encoded instruction and the response selected by its validated values.
///
/// [bytes] cannot be modified independently of [reply]. When composing a
/// program, pass the resulting syntax to the next instruction.
final class KoiNativeRequest {
  KoiNativeRequest._(
    Uint8List payload,
    this.reply,
    this.zplSyntax,
    this.cpclSyntax,
  ) : bytes = payload.asUnmodifiableView();

  /// Original wire bytes, including any session-specific syntax.
  final Uint8List bytes;

  /// Null for writes and operations that defer the response to a later query.
  final KoiNativeReply? reply;

  /// ZPL syntax after executing this instruction.
  final KoiZplSyntax zplSyntax;

  /// CPCL syntax after executing this instruction.
  final KoiCpclSyntax cpclSyntax;
}

/// Transport-independent response contract for a native instruction.
///
/// The catalog selects it from validated fields, before any transport is
/// involved. This also disambiguates instructions with identical wire bytes.
sealed class KoiNativeReply {}

typedef _ReplyBuilder = KoiNativeReply Function(List<String> values);

_ReplyBuilder _fixedReply(KoiNativeReply reply) =>
    (_) => reply;

/// Responses with no additional request-specific parameters.
enum KoiNativeReplyFormat implements KoiNativeReply {
  /// Binary or text data with no reliable terminator.
  responseWindow,

  /// One byte, e.g. the current CPCL session key.
  singleByte,

  /// One status byte; additional bytes during the response window are invalid.
  singleByteStatus,

  /// Retry within a running Epson block transfer, never a standalone query.
  escPosRetry,

  /// ESC/POS real-time status from an extended DLE EOT command.
  escPosRealtimeStatus,

  /// ESC/POS DLE EOT status for selectors 1 through 4.
  escPosPolledStatus,

  /// ESC/POS status or printer ID with reserved bits.
  escPosStatus,

  /// ESC/POS paper sensor status, distinct from CPCL ESC v.
  escPosPaper,

  /// Shutdown acknowledgement.
  escPosShutdown,

  /// Buzzer stop acknowledgement.
  escPosBuzzerStop,

  /// Buffer clear acknowledgement.
  escPosClear,

  /// Basic automatic status back.
  escPosBasicAsb,

  /// Extended automatic status back.
  escPosExtendedAsb,

  /// Offline cause.
  escPosOffline,

  /// Battery status.
  escPosBattery,

  /// Text printer ID.
  escPosIdentity,

  /// Maintenance counter.
  escPosCounter,

  /// Label paper position.
  escPosLabelPosition,

  /// User settings mode notice.
  escPosSettingsMode,

  /// Memory switch value.
  escPosMemorySwitch,

  /// Occupied NV user memory.
  escPosNvUsed,

  /// Remaining NV user memory.
  escPosNvAvailable,

  /// Eight-byte TSPL status.
  tsplExtendedStatus,

  /// TSPL decimal counter.
  tsplDecimal,

  /// TSPL real-time clock availability.
  tsplRtc,

  /// TSPL file listing.
  tsplFiles,

  /// TSPL code page and country.
  tsplCodePage,

  /// TSPL NFC capability.
  tsplNfcFeature,

  /// TSPL NFC status.
  tsplNfcStatus,

  /// CPCL secondary status.
  cpclExtendedStatus,

  /// CPCL label counter.
  cpclLabelCount,

  /// CPCL application checksum.
  cpclChecksum,

  /// CPCL short version.
  cpclVersion,

  /// CPCL application name or full version.
  cpclVersionInformation,

  /// CPCL received character count.
  cpclCharacterCount,

  /// CPCL clock date.
  cpclDate,

  /// CPCL clock time.
  cpclTime,

  /// CPCL maximum label height.
  cpclMaximumLabelHeight,

  /// CPCL firmware verification result.
  cpclFirmwareVerification,

  /// CPCL calibration result.
  cpclCalibration,

  /// CPCL magnetic reader tracks.
  cpclMagneticReader,

  /// CPCL CRC16 or missing-file response.
  cpclFileCrc16,

  /// ZPL three-record host status.
  zplHostStatus,

  /// ZPL battery status.
  zplBattery,

  /// ZPL host query with STX and ETX.
  zplQuery,

  /// ZPL detailed printer status.
  zplStatus,

  /// ZPL object directory.
  zplDirectory,

  /// ZPL RFID log.
  zplRfidLog,

  /// ZPL RAM statistics.
  zplRam,

  /// ZPL printer identification.
  zplIdentification,
}

/// ESC/POS replies that depend on a numeric argument of the command.
enum KoiEscPosReplyField {
  /// Printer identification selector.
  id,

  /// Requested number of NV bytes.
  byteCount,

  /// Position of the logo.
  logo,

  /// Label layout unit.
  label,

  /// Receipt layout unit.
  receipt,

  /// Buzzer pattern number.
  pattern,

  /// Customized setting index.
  customized,

  /// Serial setting index.
  serial,

  /// USB setting index.
  usb,

  /// Bluetooth setting index.
  bluetooth;

  KoiEscPosSelectedReply _select(List<String> fields) =>
      KoiEscPosSelectedReply(this, int.parse(fields.last));
}

/// An ESC/POS response constrained by an item, unit or length.
final class KoiEscPosSelectedReply implements KoiNativeReply {
  /// Associates a validated selector with the response that uses it.
  const KoiEscPosSelectedReply(this.field, this.value);

  /// Meaning of [value].
  final KoiEscPosReplyField field;

  /// Value selected by the request.
  final int value;
}

/// The printer must echo this process ID.
final class KoiEscPosProcessReply implements KoiNativeReply {
  /// Captures the four-character process identifier.
  const KoiEscPosProcessReply(this.id);

  /// Expected identifier.
  final String id;
}

/// Zebra SGD variable or branch read.
final class KoiSgdReply implements KoiNativeReply {
  /// Uses the effective device variable name.
  const KoiSgdReply(this.name);

  /// Requested variable or branch.
  final String name;
}

KoiSgdReply _sgdVariableReply(List<String> fields) =>
    KoiSgdReply(fields.single);

/// The markers around a ZPL RFID calibration report.
final class KoiZplCalibrationReply implements KoiNativeReply {
  /// Empty fields select the printer defaults.
  KoiZplCalibrationReply(String start, String end)
    : start = start.isEmpty ? 'start' : start,
      end = end.isEmpty ? 'end' : end;

  /// First line of the report.
  final String start;

  /// Last line of the report.
  final String end;
}

/// The decoded binary delimiters and limits of a ZPL host verification reply.
final class KoiZplVerificationReply implements KoiNativeReply {
  /// Snapshots the delimiters so that later edits do not affect this reply.
  KoiZplVerificationReply(
    List<int> header,
    List<int> trailer, {
    required this.count,
    required this.perLabel,
  }) : header = List.unmodifiable(header),
       trailer = List.unmodifiable(trailer);

  /// Bytes before the field.
  final List<int> header;

  /// Bytes after the field.
  final List<int> trailer;

  /// Maximum number of bytes in one field.
  final int count;

  /// Whether multiple labels can produce repeated fields.
  final bool perLabel;
}

_ReplyBuilder _zplVerificationReply({required bool binary}) => (fields) {
  List<int> marker(String field) =>
      binary ? _decodeHex(field) : field.codeUnits;
  return KoiZplVerificationReply(
    marker(fields[2]),
    marker(fields[3]),
    count: int.tryParse(fields[1]) ?? 64,
    perLabel: fields[4] == 'L',
  );
};

KoiNativeReply _escPosIdentity(List<String> fields) {
  final id = int.parse(fields.single);
  return switch (id) {
    1 || 2 || 3 || 49 || 50 || 51 => KoiNativeReplyFormat.escPosStatus,
    33 ||
    35 ||
    36 ||
    96 ||
    110 => KoiEscPosSelectedReply(KoiEscPosReplyField.id, id),
    _ => KoiNativeReplyFormat.escPosIdentity,
  };
}
