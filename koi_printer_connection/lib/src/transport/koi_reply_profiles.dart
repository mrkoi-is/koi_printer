import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/src/adapter/koi_printer_adapter.dart';
import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';
import 'package:koi_printer_connection/src/model/koi_reply_framing.dart';

part 'koi_native_reply_framing.dart';

const KoiReplyProgress _complete = KoiReplyProgress.complete;
const KoiReplyProgress _incomplete = KoiReplyProgress.incomplete;
const KoiReplyProgress _invalid = KoiReplyProgress.invalid;

final _zplHostStatus = KoiReplyFraming(maxBytes: 128, inspect: _hostStatus);
final _zplBatteryStatus = KoiReplyFraming(maxBytes: 64, inspect: _zplBattery);
final _zplQuery = KoiReplyFraming(maxBytes: 64 * 1024, inspect: _zplStxEtx);
final _zplHostDirectory = KoiReplyFraming(
  maxBytes: 2 * 1024 * 1024,
  inspect: _zplStxEtx,
);
final _zplRfidLog = KoiReplyFraming(
  maxBytes: 2 * 1024 * 1024,
  waitForDeadline: true,
  inspect: (reply) => reply.isEmpty
      ? _incomplete
      : reply.first == 0x02
      ? _zplStxEtx(reply)
      : _complete,
);
final _zplStatus = KoiReplyFraming(
  maxBytes: 2048,
  waitForDeadline: true,
  inspect: (reply) {
    final frame = _zplStxEtx(reply);
    if (frame != _complete) return frame;
    // An ETX-terminated invalid frame cannot be repaired by waiting.
    return KoiZplStatusQuery.parse(reply) == null ? _invalid : _complete;
  },
);
final _sgdHostStatusFrame = KoiReplyFraming(
  maxBytes: 128,
  waitForDeadline: true,
  inspect: _sgdHostStatus,
);
final _sgdSystemStatusFrame = KoiReplyFraming(
  maxBytes: 128,
  waitForDeadline: true,
  inspect: (reply) => _quotedStatus(
    reply,
    (bytes) => KoiZplStatusQuery.parseSgd(bytes) != null,
  ),
);
final _unframedDeviceData = KoiReplyFraming.responseWindow(
  maxBytes: 2 * 1024 * 1024,
);
final _zplIdentification = KoiReplyFraming(
  maxBytes: 4096,
  waitForDeadline: true,
  inspect: _identification,
);
final _zplRamLine = RegExp(r'^[0-9]+,[0-9]+,[0-9]+(?:\r\n|\r|\n)?$');
final _zplRamStatus = KoiReplyFraming(
  maxBytes: 64,
  waitForDeadline: true,
  inspect: (reply) => reply.isEmpty
      ? _incomplete
      : _zplRamLine.hasMatch(String.fromCharCodes(reply))
      ? _complete
      : _invalid,
);

final _tsplExtendedStatus = KoiReplyFraming(
  maxBytes: 8,
  supportsSingleRead: true,
  waitForDeadline: true,
  inspect: (reply) => reply.length < 8
      ? _incomplete
      : KoiTsplExtendedStatus.tryDecode(reply) == null
      ? _invalid
      : _complete,
);
final KoiReplyFraming _tsplNfcFeature = _tsplNfcReply(
  15,
  (bytes) => KoiTsplNfcFeature.tryDecode(bytes) != null,
);
final KoiReplyFraming _tsplNfcStatus = _tsplNfcReply(
  13,
  (bytes) => KoiTsplNfcStatus.tryDecode(bytes) != null,
);
final KoiReplyFraming _tsplDecimalInquiry = _terminatedResponse(
  64,
  0x0d,
  _isDecimalReply,
);
final KoiReplyFraming _tsplFileInquiry = _terminatedResponse(
  2 * 1024 * 1024,
  0x1a,
  _isTsplFileList,
);
final _tsplRtcInquiry = KoiReplyFraming(
  maxBytes: 1,
  supportsSingleRead: true,
  waitForDeadline: true,
  inspect: (reply) => switch (reply) {
    [] => _incomplete,
    [0 || 1 || 0x30 || 0x31] => _complete,
    _ => _invalid,
  },
);
final _tsplCodePageInquiry = KoiReplyFraming(
  maxBytes: 64,
  waitForDeadline: true,
  inspect: (reply) => reply.isEmpty
      ? _incomplete
      : _tsplCodePageLine.hasMatch(String.fromCharCodes(reply))
      ? _complete
      : _invalid,
);
final _tsplCodePageLine = RegExp(r'^[A-Za-z0-9-]+, *[0-9]{3}(?:\r\n|\r|\n)?$');
final List<int> _fileNotFound = ascii.encode('File Not Found\r\n');
final _cpclFileCrc16 = KoiReplyFraming(
  maxBytes: _fileNotFound.length,
  inspect: _cpclCrc16,
);
final _singleByteReply = KoiReplyFraming.fixedLength(1);
final _singleByteStatus = KoiReplyFraming(
  maxBytes: 1,
  supportsSingleRead: true,
  waitForDeadline: true,
  inspect: (reply) => reply.isEmpty
      ? _incomplete
      : reply.length == 1 && reply.single >= 0 && reply.single <= 255
      ? _complete
      : _invalid,
);
final _cpclExtendedStatus = KoiReplyFraming(
  maxBytes: 1,
  supportsSingleRead: true,
  waitForDeadline: true,
  inspect: (reply) => reply.isEmpty
      ? _incomplete
      : KoiCpclStatusReply.tryDecodeSecondary(reply) != null
      ? _complete
      : _invalid,
);
final _cpclLabelCount = KoiReplyFraming.fixedLength(2);
final KoiReplyFraming _cpclChecksum = _nulResponse(
  5,
  (reply) => reply.length == 5,
);
final KoiReplyFraming _cpclVersion = _nulResponse(21, (_) => true);
final KoiReplyFraming _cpclVersionInformation = _nulResponse(
  64 * 1024,
  (reply) => reply.length >= 2,
);
final _escVPaperOrVersion = KoiReplyFraming(
  maxBytes: _cpclVersionInformation.maxBytes,
  inspect: (reply) {
    if (reply.isEmpty) return _incomplete;
    return switch (reply.first) {
      0 || 3 || 12 || 15 => reply.length == 1 ? _complete : _invalid,
      < 32 => _invalid,
      _ => _cpclVersionInformation.inspect(reply),
    };
  },
);
final KoiReplyFraming _cpclCharacterCount = _nulResponse(64, _isDecimalReply);
final KoiReplyFraming _cpclDate = _nulResponse(
  11,
  (reply) => KoiCpclStatusReply.tryDecodeDate(reply) != null,
);
final KoiReplyFraming _cpclTime = _nulResponse(
  9,
  (reply) => KoiCpclStatusReply.tryDecodeTime(reply) != null,
);
final KoiReplyFraming _cpclMaximumLabelHeight = _nulResponse(
  6,
  (reply) =>
      _isDecimalReply(reply) &&
      int.parse(String.fromCharCodes(reply, 0, reply.length - 1)) <= 65535,
);
final _cpclFirmwareVerification = KoiReplyFraming(
  maxBytes: 3,
  inspect: (reply) {
    if (KoiCpclStatusReply.tryDecodeFirmwareVerification(reply) != null) {
      return _complete;
    }
    return switch (reply) {
      [] || [0x79] || [0x79, 0x65] || [0x6e] => _incomplete,
      _ => _invalid,
    };
  },
);
final _cpclCalibration = KoiReplyFraming(maxBytes: 512, inspect: _cpclAutocal);
final _cpclMagneticReader = KoiReplyFraming(
  maxBytes: 4096,
  waitForDeadline: true,
  inspect: (reply) => reply.isEmpty
      ? _incomplete
      : KoiCpclStatusReply.tryDecodeMagneticReaderLines(reply) == null
      ? _invalid
      : _complete,
);
final _escPosRealtimeStatus = KoiReplyFraming(
  maxBytes: 1,
  inspect: _escPosStatusByte,
);
final _escPosPolledStatus = KoiReplyFraming(
  maxBytes: 1,
  supportsSingleRead: true,
  waitForDeadline: true,
  inspect: _escPosStatusByte,
);
final _escPosBasicAsb = KoiReplyFraming(
  maxBytes: 4,
  inspect: (reply) => reply.length < 4
      ? _incomplete
      : KoiEscPosControlReply.isBasicAsbStatus(reply)
      ? _complete
      : _invalid,
);
final _escPosReceiptLayout = RegExp(
  r'^[0-9]{0,3}(?:\x1f[0-9]{0,5}){7}\x1f$',
);
const _signedLayoutField = '(?:[0-9]{0,5}|-[0-9]{1,4})';
final _escPosLabelLayout = RegExp(
  r'^[0-3]?\x1f[0-9]{0,5}\x1f'
  '$_signedLayoutField\\x1f$_signedLayoutField\\x1f[0-9]{0,5}\\x1f'
  '$_signedLayoutField'
  r'\x1f[0-9]{0,5}$',
);
final _escPosCompactLabelLayout = RegExp(r'^(?:[0-9]{3})?$');
final _escPosBuzzerPattern = RegExp(
  r'^[01][0-9]{1,3}(?:\x1f[01][0-9]{1,3}){5}$',
);
final _escPosLogoSettings = <int, RegExp>{
  48: RegExp(r'^20(?:2)?(?:[ -~]{2})?[0-2]?[0-9]{0,3}$'),
  49: RegExp(r'^21(?:2)?(?:[ -~]{2})?[0-2]?$'),
  50: RegExp(r'^22(?:2)?[01]{0,5}$'),
};

final _sgdCatalog = KoiReplyFraming(
  maxBytes: 2 * 1024 * 1024,
  inspect: _allSgd,
);
const _sgdCatalogNames = {'all', 'allc', 'allv', 'allcv'};
final _sgdGet = RegExp(
  r'^(?:! U1 )?(?:getvar|GETVAR) "([ -!#-~]+)"(?:\r\n|\r|\n|\x00| )$',
);
final _cpclFile = RegExp(
  r'^! U1 FILE \S+ (?:CRC16(?: RENAME \S+)?|RENAME \S+ CRC16)'
  r'(?:\r\n|\r|\n|\x00)$',
);
final _cpclFileRead = RegExp(r'^! U1 (?:DIR|TYPE \S+)(?:\r\n|\r|\n|\x00)$');
final _cpclDisplayRequest = RegExp(
  r'^! U1 DISPLAY LCD-DBG INFO(?:\r\n|\r|\n|\x00)$',
);
final _cpclImageDumpRequest = RegExp(
  r'^DUMP-IMAGE (?:BITS|BYTES) [0-9]{1,5}(?: [0-9]{1,5})?(?:\r\n|\r|\n|\x00)$',
);
final _cpclUtilityRequest = RegExp(r'^(?:! U1 )?([A-Z-]+)(?:\r\n|\r|\n|\x00)$');
final _cpclMagneticRequest = RegExp(
  r'^(?:! U1 )?MCR [0-9]{1,5} ([ -~]+)(?:\r\n|\r|\n|\x00)$',
);
final _tsplOutRequest = RegExp(r'^OUTR? [\t -~]+(?:\r\n|\r|\n)$');
final _cpclCalibrationReply = RegExp(
  r'^\r\n(?:Bar|Gap) (?:sense set to [0-9]+ *\r\n|'
  r'not detectable: [0-9]+ *\r\nCurrent value unchanged\.\r\n)'
  r'(?:\r\n){3}$',
);
final _cpclUtilityReplies = <String, KoiReplyFraming>{
  'AUTOCAL': _cpclCalibration,
  'CC': _cpclCharacterCount,
  'CHAR-COUNT': _cpclCharacterCount,
  'CHECKSUM': _cpclChecksum,
  'GET-DATE': _cpclDate,
  'GET-TIME': _cpclTime,
  'MAX-LABEL-HEIGHT': _cpclMaximumLabelHeight,
  'MCR-QUERY': _cpclMagneticReader,
  'NAME': _cpclVersionInformation,
  'VCHECKSUM': _cpclFirmwareVerification,
  'VERSION': _cpclVersion,
};
final _sgdFileRead = RegExp(
  r'^! U1 (?:setvar|do|SETVAR|DO) "file\.(?:dir|type)" "[^"]+"(?:\r\n| )$',
);
final _zplQueryName = RegExp(r'^~HQ(?:HA|JT|MA|MI|OD|PH|PP|SN|UI)$');
final _zplVerificationNumber = RegExp(r'^[0-9]{1,4}$');
final _zplVerificationHex = RegExp(r'^[0-9A-Fa-f]{2}$');
final _zplTrailingNewlines = RegExp(r'[\r\n]+$');
final _tsplRfidReadRequest = RegExp(
  '^RFID READ,(?:[0-9A-F]{1,8}|(?:15693|14443A|FELICA),0,0),[AH],'
  '[0-9]{0,5},[0-9]{1,5},(?:EPC|TID|USR|ACS|KIL|PC|UID|AFI|DSFID|EAS)'
  r'(?:,"[ -~]*")?\r\n$',
);
final _zplDirectoryRequest = RegExp(
  r'^\^HW(?:[REBAZ]:)?[A-Za-z0-9_*?]{0,8}(?:\.[A-Za-z0-9*?]{1,3})?'
  r'(?:,[cd])?$',
);
final _zplResourceRequest = RegExp(
  r'^\^H(?:H|T|F(?:[REBA]:)?[A-Za-z0-9_]{1,8}\.ZPL|'
  r'G(?:[REBA]:)?[A-Za-z0-9_]{1,8}\.GRF|'
  r'Y(?:[REBA]:)?[A-Za-z0-9_]{1,8}\.(?:GRF|PNG))$',
  caseSensitive: false,
);
final _zplDescriptionRequest = RegExp(
  r'^\^HZ(?:[AFLR]|O,(?:[REBA]:)?[A-Z0-9_]{0,16}\.'
  r'(?:FNT|GRF|PNG|ZPL|DAT|ZOB|STO)(?:,[NY])?)$',
  caseSensitive: false,
);
final _identificationLine = RegExp(
  r'^[^,\r\n]+,[^,\r\n]+,[0-9]+,[0-9]+KB(?:,[^\r\n]*)?(?:\r\n)?$',
);
final _zplStatusLines = [
  RegExp(
    r'^[0-9]{3},[01],[01],[0-9]{4},[0-9]{3},[01],[01],[01],000,[01],[01],[01]$',
  ),
  RegExp(
    '^[0-9]{3},[0-9],[01],[01],[01],[0-9KSA],[0-9],[01],[0-9]{8},'
    r'[01],[0-9]{3}$',
  ),
  RegExp(r'^[0-9]{4},[01]$'),
];

/// Selects firmware-independent framing for complete, standalone requests.
///
/// Supply [zplSyntax] for a ZPL host query with custom prefix or delimiter
/// bytes, or [cpclSyntax] for a CPCL utility query with a custom session key.
/// Use the returned rule as `framing` on `KoiFramedPrinterAdapter` and send the
/// original request bytes. For RFID READ or ^HV in a print job, select the rule
/// using the single instruction and send the complete job with that rule.
/// A null result means there is no recognized rule.
KoiReplyFraming? koiReplyFramingForRequest(
  List<int> request, {
  KoiZplSyntax? zplSyntax,
  KoiCpclSyntax? cpclSyntax,
}) {
  final activeZpl = zplSyntax ?? const KoiZplSyntax.standard();
  if (_zplVerificationRequest(request, activeZpl) case final framing?) {
    return framing;
  }
  if (zplSyntax != null) {
    return _shortAscii(request)
        ? _zplReply(ascii.decode(request), zplSyntax)
        : null;
  }
  final cclKey = cpclSyntax?.startKey;
  if (request case [final key, 0x20, 0x55, 0x31, 0x20, ...]
      when cclKey != null &&
          cclKey != 0 &&
          cclKey != 0x21 &&
          key == cclKey &&
          request.length <= 192) {
    return koiReplyFramingForRequest([0x21, ...request.skip(1)]);
  }
  switch (request) {
    case [0x1d, 0x28, 0x6b, 3, 0, final selector && >= 48 && <= 54, 82, 48]:
      final family = KoiEscPosSymbolFamily.values[selector - 48];
      return _symbolFraming(family);
    case [0x1d, 0x28, 0x4c, 2, 0, 48, final function]:
      final kind = switch (function) {
        0 || 48 => KoiEscPosGraphicsCapacityKind.nvTotal,
        3 || 51 => KoiEscPosGraphicsCapacityKind.nvFree,
        4 || 52 => KoiEscPosGraphicsCapacityKind.downloadFree,
        _ => null,
      };
      if (kind == null) return null;
      return _graphicsFraming(kind);
    case [0x1d, 0x28, 0x43, 3, 0, 0, 3 || 4 || 51 || 52, 0]:
      final available = request[6] == 4 || request[6] == 52;
      return _nvCapacity(available: available);
    case [
      0x1c,
      0x67,
      0x32,
      0,
      final addressLow && >= 0 && <= 255,
      final addressHigh && >= 0 && <= 3,
      0,
      0,
      final countLow && >= 0 && <= 255,
      final countHigh && >= 0 && <= 4,
    ]:
      final address = (addressHigh << 8) + addressLow;
      final count = (countHigh << 8) + countLow;
      if (count == 0 || address + count > 1024) return null;
      return _selectedFraming(KoiEscPosReplyField.byteCount, count);
    case [0x10, 0x04, 7 || 18, 1 || 2]:
    case [0x10, 0x04, 8, 3]:
      return _escPosRealtimeStatus;
    case [0x10, 0x04, 1 || 2 || 3 || 4]:
      return _escPosPolledStatus;
    case [0x10, 0x14, 2, 1, 8]:
      return _fixedFraming(KoiNativeReplyFormat.escPosShutdown);
    case [0x10, 0x14, 3, 0, 0, 0, 1, 0]:
      return _fixedFraming(KoiNativeReplyFormat.escPosBuzzerStop);
    case [0x10, 0x14, 7, 1]:
      return _escPosBasicAsb;
    case [0x10, 0x14, 7, 2]:
      return _fixedFraming(KoiNativeReplyFormat.escPosExtendedAsb);
    case [0x10, 0x14, 7, 4]:
      return _fixedFraming(KoiNativeReplyFormat.escPosOffline);
    case [0x10, 0x14, 7, 5]:
      return _fixedFraming(KoiNativeReplyFormat.escPosBattery);
    case [0x10, 0x14, 8, 1, 3, 20, 1, 6, 2, 8]:
      return _fixedFraming(KoiNativeReplyFormat.escPosClear);
    case [0x1d, 0x49, 1 || 2 || 3 || 49 || 50 || 51]:
    case [0x1d, 0x72, 1 || 2 || 4 || 49 || 50 || 52]:
    case [0x1b, 0x75, 0 || 48]:
      return _fixedFraming(KoiNativeReplyFormat.escPosStatus);
    case [0x1d, 0x49, final id && (33 || 35 || 36 || 96 || 110)]:
      return _selectedFraming(KoiEscPosReplyField.id, id);
    case [0x1d, 0x49, 65 || 66 || 67 || 68 || 69 || 111 || 112]:
      return _fixedFraming(KoiNativeReplyFormat.escPosIdentity);
    case [0x1d, 0x67, 0x32, 0, _, _]:
      return _fixedFraming(KoiNativeReplyFormat.escPosCounter);
    case [0x1c, 0x28, 0x45, 3, 0, 61, 2, final selector && (48 || 49 || 50)]:
      return _selectedFraming(KoiEscPosReplyField.logo, selector);
    case [0x1c, 0x28, 0x4c, 2, 0, 48, 48]:
      return _fixedFraming(KoiNativeReplyFormat.escPosLabelPosition);
    case [0x1c, 0x28, 0x4c, 2, 0, 34, final selector && (64 || 80)]:
      return _selectedFraming(KoiEscPosReplyField.label, selector);
    case [0x1d, 0x28, 0x45, 2, 0, 50, final selector && (64 || 80)]:
      return _selectedFraming(KoiEscPosReplyField.receipt, selector);
    case [0x1d, 0x28, 0x45, 2, 0, 100, final pattern && >= 1 && <= 5]:
      return _selectedFraming(KoiEscPosReplyField.pattern, pattern);
    case [0x1d, 0x28, 0x45, 3, 0, 1, 73, 78]:
      return _fixedFraming(KoiNativeReplyFormat.escPosSettingsMode);
    case [0x1d, 0x28, 0x45, 2, 0, 4, _]:
      return _fixedFraming(KoiNativeReplyFormat.escPosMemorySwitch);
    case [0x1d, 0x28, 0x45, 2, 0, 6 || 12 || 16, final item]:
      final field = switch (request[5]) {
        6 => KoiEscPosReplyField.customized,
        12 => KoiEscPosReplyField.serial,
        _ => KoiEscPosReplyField.usb,
      };
      return _selectedFraming(field, item);
    case [0x1d, 0x28, 0x45, 2, 0, 14, final item && (48 || 49 || 70 || 73)]:
      return _selectedFraming(KoiEscPosReplyField.bluetooth, item);
    case [0x1d, 0x28, 0x48, 6, 0, 48, 48, ...final processId]
        when processId.length == 4 &&
            processId.every((byte) => byte >= 32 && byte <= 126):
      final expected = String.fromCharCodes(processId);
      return _processFraming(expected);
    case [0x1b, 0x21, 0x3f]:
    case [0x1b, 0x68]:
      return _singleByteStatus;
    case [0x1b, 0x7d, 0x52, 0x31]:
      return _singleByteReply;
    case [0x1b, 0x21, 0x53]:
      return _tsplExtendedStatus;
    case [0x1b, 0x69]:
      return _cpclExtendedStatus;
    case [0x1b, 0x76]:
      return _escVPaperOrVersion;
    case [0x1b, 0x4a, 0x52, 0x55]:
      return _cpclLabelCount;
    case [0x1b, 0x49]:
      return _unframedDeviceData;
    case [0x7e, 0x21, 0x40 || 0x41]:
      return _tsplDecimalInquiry;
    case [0x7e, 0x21, 0x43]:
      return _tsplRtcInquiry;
    case [0x7e, 0x21, 0x46]:
      return _tsplFileInquiry;
    case [0x7e, 0x21, 0x49]:
      return _tsplCodePageInquiry;
    case [0x7e, 0x21, 0x54]:
      return _unframedDeviceData;
  }
  // OUT can carry two BASIC expressions of up to 2048 characters each.
  // Keep the short-request bound below for the other text commands.
  if (request case [0x4f, 0x55, 0x54, ...] when request.length <= 4112) {
    if (request.every((byte) => byte >= 0 && byte <= 127)) {
      final output = _tsplOutRequest.firstMatch(ascii.decode(request));
      if (output?.end == request.length) return _unframedDeviceData;
    }
  }
  if (request case [0x52, 0x46, 0x49, 0x44, 0x20, ...]
      when request.length <= 4160 && _asciiBytes(request)) {
    if (_tsplRfidReadRequest.firstMatch(ascii.decode(request))?.end ==
        request.length) {
      return _unframedDeviceData;
    }
  }
  if (!_shortAscii(request)) return null;
  final text = ascii.decode(request);
  if (_zplReply(text, const KoiZplSyntax.standard()) case final framing?) {
    return framing;
  }
  if (text == 'LABELRATIO\r\n' ||
      _cpclDisplayRequest.hasMatch(text) ||
      _cpclImageDumpRequest.hasMatch(text)) {
    return _unframedDeviceData;
  }
  if (text == 'NFC FEATURE\r\n') return _tsplNfcFeature;
  if (text == 'NFC STATUS\r\n') return _tsplNfcStatus;
  if (text == 'NFC READ\r\n' || text == 'FILES\r\n') return _unframedDeviceData;
  if (_cpclMagneticRequest.firstMatch(text) case final match?) {
    if (_cpclMagneticReplyIsDirect(match[1]!)) return _cpclMagneticReader;
  }
  if (_cpclUtilityRequest.firstMatch(text) case final match?) {
    if (_cpclUtilityReplies[match[1]] case final framing?) return framing;
  }
  if (_cpclFile.hasMatch(text)) return _cpclFileCrc16;
  if (_cpclFileRead.hasMatch(text) || _sgdFileRead.hasMatch(text)) {
    return _unframedDeviceData;
  }
  if (_sgdGet.firstMatch(text) case final match?) {
    final name = match[1]!;
    return _sgdFraming(name);
  }
  return null;
}

bool _shortAscii(List<int> bytes) =>
    bytes.isNotEmpty && bytes.length <= 192 && _asciiBytes(bytes);

bool _asciiBytes(List<int> bytes) =>
    bytes.every((byte) => byte >= 0 && byte <= 127);

KoiReplyFraming? _zplVerificationRequest(List<int> bytes, KoiZplSyntax syntax) {
  // The optional header and trailer are at most 3072 bytes each, with three
  // characters per byte in field-hex mode.
  if (bytes.length < 3 ||
      bytes.length > 18500 ||
      bytes.first != syntax.formatPrefix ||
      !_asciiBytes(bytes)) {
    return null;
  }
  final prefix = String.fromCharCode(syntax.formatPrefix);
  final head = '${prefix}HV';
  final hex = '${prefix}FH';
  var command = ascii.decode(bytes).replaceFirst(_zplTrailingNewlines, '');
  if (command.startsWith('${prefix}XA') && command.endsWith('${prefix}XZ')) {
    command = command
        .substring(3, command.length - 3)
        .replaceFirst(_zplTrailingNewlines, '');
    while (command.isNotEmpty &&
        !command.startsWith(prefix) &&
        command[0].trim().isEmpty) {
      command = command.substring(1);
    }
  }
  if (command.endsWith('${prefix}FS')) {
    command = command.substring(0, command.length - 3);
  }
  String? hexIndicator;
  if (command.startsWith(hex) && command.length >= 6) {
    final explicitIndicator = !command.startsWith(head, 3);
    hexIndicator = explicitIndicator ? command[3] : '_';
    command = command.substring(explicitIndicator ? 4 : 3);
  }
  if (!command.startsWith(head)) return null;

  final data = command.substring(3);
  if (data.codeUnits.any(
    (byte) => byte == syntax.formatPrefix || byte == syntax.controlPrefix,
  )) {
    return null;
  }
  final fields = data.split(String.fromCharCode(syntax.delimiter));
  if (fields.length > 5 ||
      fields
          .take(2)
          .any(
            (value) =>
                value.isNotEmpty && !_zplVerificationNumber.hasMatch(value),
          )) {
    return null;
  }
  String valueAt(int index) => index < fields.length ? fields[index] : '';
  final count = int.tryParse(valueAt(1)) ?? 64;
  final mode = valueAt(4);
  if (count < 1 || count > 256 || !const {'', 'F', 'L'}.contains(mode)) {
    return null;
  }

  final header = _zplVerificationMarker(valueAt(2), hexIndicator);
  final trailer = _zplVerificationMarker(valueAt(3), hexIndicator);
  if (header == null ||
      trailer == null ||
      header.length > 3072 ||
      trailer.length > 3072) {
    return null;
  }
  return _verificationFraming(header, trailer, count, perLabel: mode == 'L');
}

List<int>? _zplVerificationMarker(String value, String? indicator) {
  if (indicator == null || !value.contains(indicator)) return value.codeUnits;
  final decoded = <int>[];
  for (var index = 0; index < value.length; index++) {
    if (value[index] != indicator) {
      decoded.add(value.codeUnitAt(index));
      continue;
    }
    if (index + 2 >= value.length) return null;
    final hex = value.substring(index + 1, index + 3);
    if (!_zplVerificationHex.hasMatch(hex)) return null;
    decoded.add(int.parse(hex, radix: 16));
    index += 2;
  }
  return decoded;
}

final _zbiProgram = RegExp(r'^[REBA]:[A-Za-z0-9_]{1,8}\.(BAS|BAE)$');

KoiReplyFraming? _zplReply(String request, KoiZplSyntax syntax) {
  if (request.codeUnitAt(0) == syntax.controlPrefix) {
    final mnemonic = request.substring(1);
    return switch (mnemonic) {
      'HS' => _zplHostStatus,
      'HB' => _zplBatteryStatus,
      'HQES' => _zplStatus,
      'HD' || 'HU' || 'JI' => _unframedDeviceData,
      'HL' => _zplRfidLog,
      'HM' => _zplRamStatus,
      'HI' => _zplIdentification,
      _ => _zplQueryName.hasMatch('~$mnemonic') ? _zplQuery : null,
    };
  }
  final prefix = String.fromCharCode(syntax.formatPrefix);
  if (!request.startsWith(prefix)) return null;
  final command = _standaloneZplCommand(request, prefix);
  if (!command.startsWith(prefix) || command.length < 3) return null;
  final mnemonic = command.substring(1, 3);
  final parameters = command.substring(3);
  final delimiter = String.fromCharCode(syntax.delimiter);
  if (mnemonic == 'JI') {
    // The console defaults to on. A separate echo flag only affects input.
    final fields = parameters.split(delimiter);
    if (fields.length > 4 ||
        !_zbiProgram.hasMatch(fields.first) ||
        (fields.length > 1 && !const ['', 'Y'].contains(fields[1])) ||
        (fields.length > 2 && !const ['', 'Y', 'N'].contains(fields[2]))) {
      return null;
    }
    if (fields.length == 4 && fields.last.isNotEmpty) {
      final kb = int.tryParse(fields.last, radix: 10);
      if (kb == null || kb < 20 || kb > 1024) return null;
    }
    return _unframedDeviceData;
  }
  if (mnemonic == 'HR') {
    if (parameters.codeUnits.any(
      (byte) =>
          (byte < 32 && byte != syntax.delimiter) ||
          byte == syntax.formatPrefix ||
          byte == syntax.controlPrefix,
    )) {
      return null;
    }
    final fields = parameters.split(delimiter);
    if (fields.length <= 9 &&
        fields.take(2).every((part) => part.length <= 64)) {
      return _zplCalibrationReply(
        KoiZplCalibrationReply(
          fields.first,
          fields.length > 1 ? fields[1] : '',
        ),
      );
    }
    return null;
  }
  if (mnemonic == 'HL' && parameters.isEmpty) return _zplRfidLog;
  if (delimiter != ',' && parameters.contains(',')) return null;
  final body = '^$mnemonic${parameters.replaceAll(delimiter, ',')}';
  if (_zplDirectoryRequest.hasMatch(body)) return _zplHostDirectory;
  if (_zplResourceRequest.hasMatch(body) ||
      _zplDescriptionRequest.hasMatch(body)) {
    return _unframedDeviceData;
  }
  return null;
}

bool _cpclMagneticReplyIsDirect(String options) {
  final tokens = options.split(RegExp(' +'));
  for (var i = 0; i < tokens.length; i++) {
    switch (tokens[i]) {
      case 'QUERY':
        return false;
      case 'DEL' || 'EPREFIX' || 'PREFIX' || 'POSTFIX':
        i++;
    }
  }
  return true;
}

KoiReplyFraming _zplCalibrationReply(KoiZplCalibrationReply markers) {
  return KoiReplyFraming(
    maxBytes: 2 * 1024 * 1024,
    waitForDeadline: true,
    inspect: (reply) {
      final lines = const LineSplitter()
          .convert(String.fromCharCodes(reply).trim())
          .map((line) => line.trim())
          .toList();
      if (lines.length < 3) return _incomplete;
      if (lines.first != markers.start) return _invalid;
      return lines.last == markers.end ? _complete : _incomplete;
    },
  );
}

String _standaloneZplCommand(String request, String prefix) {
  var text = request.trimRight();
  if (text.startsWith('${prefix}XA') && text.endsWith('${prefix}XZ')) {
    text = text.substring(3, text.length - 3).trimRight();
    while (text.isNotEmpty &&
        !text.startsWith('${prefix}H') &&
        text[0].trim().isEmpty) {
      text = text.substring(1);
    }
  }
  if (text.endsWith('${prefix}FS')) {
    text = text.substring(0, text.length - 3).trimRight();
  }
  return text;
}

KoiReplyProgress _escPosStatusByte(List<int> reply) => reply.isEmpty
    ? _incomplete
    : KoiEscPosStatusQuery.isStatusResponse(reply)
    ? _complete
    : _invalid;

/// Interprets an ESC/POS `DLE EOT 2` reply for the legacy adapter API.
KoiPrinterHardwareState koiEscPosOfflineCauseState(List<int> reply) {
  if (!KoiEscPosStatusQuery.isStatusResponse(reply)) {
    return KoiPrinterHardwareState.unknown;
  }
  final offline = KoiEscPosStatusQuery.parseOfflineCause(reply.single);
  if (offline.coverOpen) return KoiPrinterHardwareState.coverOpen;
  if (offline.paperEnd) return KoiPrinterHardwareState.outOfPaper;
  if (offline.errorOccurred || offline.feedButtonPressed) {
    return KoiPrinterHardwareState.error;
  }
  return KoiPrinterHardwareState.ready;
}

KoiReplyFraming _nulResponse(
  int maxBytes,
  bool Function(List<int>) accepts,
) => _terminatedResponse(maxBytes, 0, accepts);

bool _matchesEscPosPaperLayout(
  List<int> reply,
  int selector, {
  required bool label,
}) {
  if (reply.length < 5 || reply[0] != 0x37) return false;
  final fields = String.fromCharCodes(reply, 2, reply.length - 1).split('\x1f');
  if (fields.length < 2) return false;
  final type = fields.first;
  final expectedType = selector.toString();
  if (type != expectedType &&
      !(label && reply[1] == 0x39 && type == '0$expectedType')) {
    return false;
  }
  final data = fields.skip(1).join('\x1f');
  return switch (reply[1]) {
    0x4b => label && _escPosLabelLayout.hasMatch(data),
    0x39 when label =>
      fields.length == 2 && _escPosCompactLabelLayout.hasMatch(data),
    0x39 => _escPosReceiptLayout.hasMatch(data),
    _ => false,
  };
}

KoiReplyFraming _terminatedResponse(
  int maxBytes,
  int endMarker,
  bool Function(List<int>) accepts,
) => KoiReplyFraming(
  maxBytes: maxBytes,
  inspect: (bytes) {
    final terminator = bytes.indexOf(endMarker);
    if (terminator < 0) return _incomplete;
    return terminator == bytes.length - 1 && accepts(bytes)
        ? _complete
        : _invalid;
  },
);

bool _isTsplFileList(List<int> reply) {
  var hasFilename = false;
  for (final byte in reply.take(reply.length - 1)) {
    if (byte == 13) {
      if (!hasFilename) return false;
      hasFilename = false;
    } else {
      if (byte < 32 || byte > 126) return false;
      hasFilename = true;
    }
  }
  return !hasFilename;
}

bool _isDecimalReply(List<int> reply) =>
    reply.length >= 2 &&
    reply.take(reply.length - 1).every((byte) => byte >= 0x30 && byte <= 0x39);

KoiReplyProgress _cpclAutocal(List<int> bytes) {
  final reply = String.fromCharCodes(bytes);
  if (!reply.endsWith('\r\n\r\n\r\n\r\n')) return _incomplete;
  return _cpclCalibrationReply.hasMatch(reply) ? _complete : _invalid;
}

KoiReplyFraming _tsplNfcReply(int maxBytes, bool Function(List<int>) accepts) =>
    KoiReplyFraming(
      maxBytes: maxBytes,
      waitForDeadline: true,
      inspect: (reply) => accepts(reply) ? _complete : _invalid,
    );

bool _escPosBluetoothValue(List<int> reply, int item) {
  if (reply.length < 5 ||
      reply[0] != 0x37 ||
      reply[1] != 0x4a ||
      reply[2] != item) {
    return false;
  }
  final value = reply.getRange(3, reply.length - 1);
  return switch (item) {
    48 =>
      value.length == 12 &&
          value.every(
            (byte) => byte >= 48 && byte <= 57 || byte >= 65 && byte <= 70,
          ),
    49 => value.length >= 4 && value.every((byte) => byte >= 32 && byte <= 255),
    70 =>
      value.length == 10 && value.every((byte) => byte >= 32 && byte <= 255),
    _ => value.length == 1 && (value.single == 48 || value.single == 49),
  };
}

KoiReplyProgress _cpclCrc16(List<int> reply) {
  if (KoiCpclFileReply.isFileNotFound(reply)) return _complete;
  if (reply.length < 5 ||
      (reply.length < _fileNotFound.length &&
          reply.indexed.every(
            (entry) => _fileNotFound[entry.$1] == entry.$2,
          ))) {
    return _incomplete;
  }
  return KoiCpclFileReply.tryDecodeCrc16(reply) == null ? _invalid : _complete;
}

KoiReplyProgress _identification(List<int> reply) {
  if (reply.any(
    (byte) => (byte < 32 || byte > 126) && byte != 13 && byte != 10,
  )) {
    return _invalid;
  }
  return _identificationLine.hasMatch(String.fromCharCodes(reply))
      ? _complete
      : _incomplete;
}

KoiReplyProgress _hostStatus(List<int> bytes) {
  var start = 0;
  for (final validate in _zplStatusLines) {
    if (start == bytes.length) return _incomplete;
    if (bytes[start] != 2) return _invalid;
    final end = bytes.indexOf(3, start + 1);
    final body = bytes.getRange(start + 1, end < 0 ? bytes.length : end);
    if (body.any((byte) => byte < 32 || byte > 126)) return _invalid;
    if (end < 0) return _incomplete;
    if (!validate.hasMatch(String.fromCharCodes(body))) return _invalid;
    final next = end + 1;
    if (next == bytes.length) return _incomplete;
    if (bytes[next] != 13) return _invalid;
    if (next + 1 == bytes.length) return _incomplete;
    if (bytes[next + 1] != 10) return _invalid;
    start = next + 2;
  }
  return start == bytes.length ? _complete : _invalid;
}

KoiReplyProgress _zplStxEtx(List<int> bytes) {
  if (bytes.isEmpty) return _incomplete;
  if (bytes.first != 2) return _invalid;
  final end = bytes.indexOf(3, 1);
  if (end < 0) return _incomplete;
  if (end != bytes.length - 1 || end == 1 || bytes.indexOf(2, 1) != -1) {
    return _invalid;
  }
  return _complete;
}

KoiReplyProgress _zplBattery(List<int> bytes) {
  if (bytes.isEmpty) return _incomplete;
  if (bytes.first != 2) return _invalid;
  final end = bytes.indexOf(3, 1);
  if (end < 0 || end + 1 == bytes.length) return _incomplete;
  if (bytes[end + 1] != 13) return _invalid;
  if (end + 2 == bytes.length) return _incomplete;
  return KoiZplStatusQuery.parseBatteryStatus(bytes) != null
      ? _complete
      : _invalid;
}

KoiReplyProgress _quotedStatus(
  List<int> bytes,
  bool Function(List<int>) validate,
) {
  if (bytes.isEmpty) return _incomplete;
  if (bytes.first != 34) return _invalid;
  if (bytes.length < 2 || bytes.last != 34) return _incomplete;
  return validate(bytes) ? _complete : _invalid;
}

KoiReplyProgress _sgdHostStatus(List<int> bytes) => _quotedStatus(bytes, (
  data,
) {
  final lines = String.fromCharCodes(data, 1, data.length - 1).split('\r\n');
  return lines.length == _zplStatusLines.length &&
      lines.indexed.every(
        (entry) => _zplStatusLines[entry.$1].hasMatch(entry.$2),
      );
});

KoiReplyProgress _allSgd(List<int> bytes) {
  final end = bytes.length;
  if (end < 2 || bytes[end - 2] != 34 || bytes.last != 34) return _incomplete;
  if (end == 2) return _complete;
  if (end < 4 || bytes[end - 4] != 13 || bytes[end - 3] != 10) {
    return _incomplete;
  }
  return _validSgdLines(bytes, end: end - 2) ? _complete : _invalid;
}

KoiReplyProgress _sgdValue(List<int> bytes, String name) {
  if (bytes.length < 2) return _incomplete;
  if (bytes.first == 34) {
    // Zebra can return literal quotes inside values. Only the outermost
    // quotes can be interpreted once the response window has ended.
    if (bytes.contains(0)) return _invalid;
    return bytes.last == 34 ? _complete : _incomplete;
  }
  final header = ascii.encode('$name.\r\n');
  if (bytes.length < header.length) return _incomplete;
  for (var index = 0; index < header.length; index++) {
    if (bytes[index] != header[index]) return _invalid;
  }
  return _validSgdLines(bytes, end: bytes.length) ? _complete : _incomplete;
}

bool _validSgdLines(List<int> bytes, {required int end}) {
  var atStart = true;
  for (var index = 0; index < end; index++) {
    final byte = bytes[index];
    if (atStart && byte == 34) return false;
    if (byte == 13) {
      if (++index >= end || bytes[index] != 10) return false;
      atStart = true;
    } else if (byte == 0 || byte == 10) {
      return false;
    } else {
      atStart = false;
    }
  }
  return end >= 2 && bytes[end - 2] == 13 && bytes[end - 1] == 10;
}

/// The router already inspected explicit frames. Never run a caller's
/// potentially stateful inspector a second time after completing a read.
KoiDeviceReply koiClassifyReply(
  List<int> request,
  List<int> raw, {
  required KoiReplyFraming? framing,
  required bool strict,
  required int session,
  required int currentSession,
}) {
  final rule = framing ?? koiReplyFramingForRequest(request);
  final verified =
      KoiEscPosHandshake.forRequest(request) != null ||
      (rule != null &&
          rule.verifiesIntegrity &&
          raw.length <= rule.maxBytes &&
          (framing != null || rule.inspect(raw) == KoiReplyProgress.complete));
  return KoiDeviceReply(
    raw,
    sessionId: session,
    strict: strict,
    integrity: session != currentSession
        ? KoiReplyIntegrity.invalid
        : verified
        ? KoiReplyIntegrity.complete
        : KoiReplyIntegrity.unknown,
  );
}
