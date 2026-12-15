part of 'koi_reply_profiles.dart';

/// Sends catalog queries without guessing the protocol from the wire bytes.
extension KoiNativeQuery on KoiFramedPrinterAdapter {
  /// Exchanges a standalone query using its response contract.
  ///
  /// An explicit [framing] overrides the catalog frame. Epson block
  /// acknowledgements retain priority. Use sendChunks for commands with no
  /// direct reply. A NAK is only meaningful in an existing block exchange.
  Future<KoiDeviceReply> queryNative(
    KoiNativeRequest request, {
    Duration timeout = const Duration(seconds: 2),
    KoiReplyFraming? framing,
    bool strict = false,
    int? expectedPayloadBytes,
  }) async {
    final reply = request.reply;
    if (reply == null || reply == KoiNativeReplyFormat.escPosRetry) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'queryNative',
        message: 'The command has no standalone reply.',
      );
    }
    return sendAndReceive(
      request.bytes,
      timeout: timeout,
      strict: strict,
      framing: reply is KoiEscPosHandshake
          ? null
          : framing ??
                koiReplyFramingForNativeRequest(
                  request,
                  expectedPayloadBytes: expectedPayloadBytes,
                ),
    );
  }
}

/// Resolves the frame of an encoded command, including its parameter values.
///
/// For an in-job query such as ^HV or RFID READ pass this frame with the
/// complete job to [KoiFramedPrinterAdapter.sendAndReceive]. Writes, NAK and
/// Epson handshakes have no standalone frame.
/// [expectedPayloadBytes] must come from independently known field data,
/// never from the maximum count in a verification request.
KoiReplyFraming? koiReplyFramingForNativeRequest(
  KoiNativeRequest request, {
  int? expectedPayloadBytes,
}) => switch (request.reply) {
  null || KoiEscPosHandshake() => null,
  final KoiNativeReplyFormat format => _fixedFraming(format),
  final KoiEscPosSymbolFamily family => _symbolFraming(family),
  final KoiEscPosGraphicsCapacityKind kind => _graphicsFraming(kind),
  KoiEscPosSelectedReply(:final field, :final value) => _selectedFraming(
    field,
    value,
  ),
  KoiEscPosProcessReply(:final id) => _processFraming(id),
  KoiSgdReply(:final name) => _sgdFraming(name),
  final KoiZplCalibrationReply markers => _zplCalibrationReply(markers),
  KoiZplVerificationReply(
    :final header,
    :final trailer,
    :final count,
    :final perLabel,
  ) =>
    _verificationFraming(
      header,
      trailer,
      count,
      perLabel: perLabel,
      exact: expectedPayloadBytes,
    ),
};

KoiReplyFraming? _fixedFraming(KoiNativeReplyFormat format) => switch (format) {
  KoiNativeReplyFormat.escPosRetry => null,
  KoiNativeReplyFormat.responseWindow => _unframedDeviceData,
  KoiNativeReplyFormat.singleByte => _singleByteReply,
  KoiNativeReplyFormat.singleByteStatus => _singleByteStatus,
  KoiNativeReplyFormat.escPosRealtimeStatus => _escPosRealtimeStatus,
  KoiNativeReplyFormat.escPosPolledStatus => _escPosPolledStatus,
  KoiNativeReplyFormat.escPosBasicAsb => _escPosBasicAsb,
  KoiNativeReplyFormat.escPosPaper => KoiReplyFraming(
    maxBytes: 1,
    inspect: (bytes) => switch (bytes) {
      [] => _incomplete,
      [0 || 3 || 12 || 15] => _complete,
      _ => _invalid,
    },
  ),
  KoiNativeReplyFormat.tsplExtendedStatus => _tsplExtendedStatus,
  KoiNativeReplyFormat.tsplDecimal => _tsplDecimalInquiry,
  KoiNativeReplyFormat.tsplRtc => _tsplRtcInquiry,
  KoiNativeReplyFormat.tsplFiles => _tsplFileInquiry,
  KoiNativeReplyFormat.tsplCodePage => _tsplCodePageInquiry,
  KoiNativeReplyFormat.tsplNfcFeature => _tsplNfcFeature,
  KoiNativeReplyFormat.tsplNfcStatus => _tsplNfcStatus,
  KoiNativeReplyFormat.zplHostStatus => _zplHostStatus,
  KoiNativeReplyFormat.zplBattery => _zplBatteryStatus,
  KoiNativeReplyFormat.zplQuery => _zplQuery,
  KoiNativeReplyFormat.zplStatus => _zplStatus,
  KoiNativeReplyFormat.zplDirectory => _zplHostDirectory,
  KoiNativeReplyFormat.zplRfidLog => _zplRfidLog,
  KoiNativeReplyFormat.zplRam => _zplRamStatus,
  KoiNativeReplyFormat.zplIdentification => _zplIdentification,
  KoiNativeReplyFormat.cpclExtendedStatus => _cpclExtendedStatus,
  KoiNativeReplyFormat.cpclLabelCount => _cpclLabelCount,
  KoiNativeReplyFormat.cpclChecksum => _cpclChecksum,
  KoiNativeReplyFormat.cpclVersion => _cpclVersion,
  KoiNativeReplyFormat.cpclVersionInformation => _cpclVersionInformation,
  KoiNativeReplyFormat.cpclCharacterCount => _cpclCharacterCount,
  KoiNativeReplyFormat.cpclDate => _cpclDate,
  KoiNativeReplyFormat.cpclTime => _cpclTime,
  KoiNativeReplyFormat.cpclMaximumLabelHeight => _cpclMaximumLabelHeight,
  KoiNativeReplyFormat.cpclFirmwareVerification => _cpclFirmwareVerification,
  KoiNativeReplyFormat.cpclCalibration => _cpclCalibration,
  KoiNativeReplyFormat.cpclMagneticReader => _cpclMagneticReader,
  KoiNativeReplyFormat.cpclFileCrc16 => _cpclFileCrc16,
  KoiNativeReplyFormat.escPosShutdown => _nulResponse(
    3,
    (reply) => switch (reply) {
      [0x3b, 0x30, 0] => true,
      _ => false,
    },
  ),
  KoiNativeReplyFormat.escPosBuzzerStop => _nulResponse(
    4,
    (reply) => switch (reply) {
      [0x37, 0x54, 0x40, 0] => true,
      _ => false,
    },
  ),
  KoiNativeReplyFormat.escPosExtendedAsb => _nulResponse(
    4,
    (reply) => KoiEscPosControlReply.tryDecodeExtendedAsb(reply) != null,
  ),
  KoiNativeReplyFormat.escPosOffline => _nulResponse(
    13,
    (reply) => KoiEscPosControlReply.tryDecodeOfflineCause(reply) != null,
  ),
  KoiNativeReplyFormat.escPosBattery => _nulResponse(
    5,
    (reply) => KoiEscPosControlReply.tryDecodeBatteryStatus(reply) != null,
  ),
  KoiNativeReplyFormat.escPosClear => _nulResponse(
    3,
    (reply) => switch (reply) {
      [0x37, 0x25, 0] => true,
      _ => false,
    },
  ),
  KoiNativeReplyFormat.escPosStatus => KoiReplyFraming(
    maxBytes: 1,
    inspect: (reply) => reply.isEmpty
        ? _incomplete
        : reply.length == 1 &&
              reply.single >= 0 &&
              reply.single <= 255 &&
              (reply.single & 0x90) == 0
        ? _complete
        : _invalid,
  ),
  KoiNativeReplyFormat.escPosIdentity => _nulResponse(
    82,
    (reply) => reply.length >= 2 && reply[0] == 0x5f,
  ),
  KoiNativeReplyFormat.escPosCounter => _nulResponse(
    12,
    (reply) => KoiEscPosControlReply.tryDecodeMaintenanceCounter(reply) != null,
  ),
  KoiNativeReplyFormat.escPosLabelPosition => _nulResponse(
    5,
    (reply) => switch (reply) {
      [0x37, 0x38, >= 0x40 && <= 0x7f, >= 0x40 && <= 0x7f, 0] => true,
      _ => false,
    },
  ),
  KoiNativeReplyFormat.escPosSettingsMode => _nulResponse(
    3,
    KoiEscPosControlReply.isUserSettingModeNotice,
  ),
  KoiNativeReplyFormat.escPosMemorySwitch => _nulResponse(
    11,
    (reply) => koiTryDecodeEscPosMemorySwitch(reply) != null,
  ),
  KoiNativeReplyFormat.escPosNvUsed => _nvCapacity(available: false),
  KoiNativeReplyFormat.escPosNvAvailable => _nvCapacity(available: true),
};

KoiReplyFraming _selectedFraming(KoiEscPosReplyField field, int value) =>
    switch (field) {
      KoiEscPosReplyField.byteCount => _nulResponse(
        value + 2,
        (reply) =>
            KoiEscPosNvUserMemoryReply.tryDecodeLegacyRead(
              reply,
              byteCount: value,
            ) !=
            null,
      ),
      KoiEscPosReplyField.id => _nulResponse(
        83,
        (reply) => reply.length >= 3 && reply[0] == 0x3d && reply[1] == value,
      ),
      KoiEscPosReplyField.logo => _nulResponse(
        14,
        (reply) =>
            reply.length >= 3 &&
            reply[0] == 0x37 &&
            reply[1] == 0x48 &&
            (reply.length == 3 ||
                _escPosLogoSettings[value]!.hasMatch(
                  String.fromCharCodes(reply, 2, reply.length - 1),
                )),
      ),
      KoiEscPosReplyField.label => _nulResponse(
        43,
        (reply) => _matchesEscPosPaperLayout(reply, value, label: true),
      ),
      KoiEscPosReplyField.receipt => _nulResponse(
        52,
        (reply) => _matchesEscPosPaperLayout(reply, value, label: false),
      ),
      KoiEscPosReplyField.pattern => _nulResponse(
        34,
        (reply) =>
            reply.length >= 5 &&
            reply[0] == 0x37 &&
            (reply[1] == 0x39 || reply[1] == 0x26) &&
            reply[2] == 0x30 + value &&
            reply[3] == 0x1f &&
            _escPosBuzzerPattern.hasMatch(
              String.fromCharCodes(reply, 4, reply.length - 1),
            ),
      ),
      KoiEscPosReplyField.bluetooth => _nulResponse(
        20,
        (reply) => _escPosBluetoothValue(reply, value),
      ),
      KoiEscPosReplyField.customized => _settingFraming(
        KoiEscPosSettingReplyKind.customized,
        value,
      ),
      KoiEscPosReplyField.serial => _settingFraming(
        KoiEscPosSettingReplyKind.serial,
        value,
      ),
      KoiEscPosReplyField.usb => _settingFraming(
        KoiEscPosSettingReplyKind.usb,
        value,
      ),
    };

KoiReplyFraming _nvCapacity({required bool available}) => _nulResponse(
  11,
  (reply) {
    final data = KoiEscPosNvUserMemoryReply.tryDecode(reply);
    return data?.capacityBytes != null && data!.availableCapacity == available;
  },
);

KoiReplyFraming _symbolFraming(KoiEscPosSymbolFamily family) => _nulResponse(
  18,
  (reply) =>
      KoiEscPosSymbolSize.tryDecode(reply, expectedFamily: family) != null,
);

KoiReplyFraming _graphicsFraming(KoiEscPosGraphicsCapacityKind kind) =>
    _nulResponse(
      11,
      (reply) => KoiEscPosGraphicsCapacity.tryDecode(reply)?.kind == kind,
    );

KoiReplyFraming _processFraming(String expected) => _nulResponse(
  7,
  (reply) => KoiEscPosControlReply.tryDecodeProcessId(reply) == expected,
);

KoiReplyFraming _settingFraming(KoiEscPosSettingReplyKind kind, int item) =>
    _nulResponse(
      13,
      (reply) => kind.tryDecode(reply)?.item == item,
    );

KoiReplyFraming _sgdFraming(String name) {
  if (name == 'device.host_status') return _sgdHostStatusFrame;
  if (name == 'zpl.system_status') return _sgdSystemStatusFrame;
  if (name == 'rfid.log.entries') return _zplRfidLog;
  if (name == 'device.super_host_status' || name == 'file.dir') {
    return _unframedDeviceData;
  }
  return _sgdCatalogNames.contains(name)
      ? _sgdCatalog
      : KoiReplyFraming(
          maxBytes: 2 * 1024 * 1024,
          waitForDeadline: true,
          inspect: (reply) => _sgdValue(reply, name),
        );
}

KoiReplyFraming _verificationFraming(
  List<int> header,
  List<int> trailer,
  int count, {
  required bool perLabel,
  int? exact,
}) {
  if (exact != null && (exact < 0 || exact > count || perLabel)) {
    throw ArgumentError.value(exact, 'expectedPayloadBytes');
  }
  return KoiReplyFraming(
    verifiesIntegrity: exact != null,
    maxBytes: perLabel
        ? _unframedDeviceData.maxBytes
        : count + header.length + trailer.length,
    waitForDeadline: true,
    inspect: (reply) {
      for (var i = 0; i < header.length && i < reply.length; i++) {
        if (reply[i] != header[i]) return _invalid;
      }
      if (reply.isEmpty || reply.length < header.length + trailer.length) {
        return _incomplete;
      }
      if (exact != null) {
        final payload = reply.length - header.length - trailer.length;
        if (payload < exact) return _incomplete;
        if (payload > exact) return _invalid;
      }
      for (var i = 0; i < trailer.length; i++) {
        if (reply[reply.length - trailer.length + i] != trailer[i]) {
          return _incomplete;
        }
      }
      return _complete;
    },
  );
}
