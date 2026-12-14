part of 'koi_native_commands.dart';

String _encodeCisdfHex(int value, int digits) =>
    value.toRadixString(16).padLeft(digits, '0').toUpperCase();

int _cisdfChecksum(List<int> data, String mode) {
  if (mode == '0') return 0;
  var sum = 0;
  for (final byte in data) {
    sum = (sum + byte) & 0xffff;
  }
  // CPCL pp. 312, 315 specify the positive sum, but the example on p. 314
  // and ZPL pp. 652–653 example 1 use its 16-bit complement. Keep that
  // default for existing callers. ZPL example 2 truncates to one byte first;
  // p. 652 still requires a four-digit field, so 0x118 becomes "00E8".
  return switch (mode) {
    '1' => (-sum) & 0xffff,
    '2' => sum,
    '3' => (-sum) & 0xff,
    _ => throw const FormatException('无效的校验和模式'),
  };
}

int _cisdfCrc(List<int> data) {
  var crc = 0;
  for (final byte in data) {
    crc = _shiftCcittByte(crc) ^ byte;
  }
  return crc;
}

KoiNativeCommand _cisdfTransferForm(
  KoiCommandProtocol protocol,
  String session,
) {
  final hasCrc = session != 'CISDF';
  return KoiNativeCommand._(
    protocol,
    '! $session',
    session == 'CISDFRCRC16' ? '上传定长文件到 R 盘' : '上传定长文件到 E 盘',
    [
      _cpclFile,
      if (hasCrc) const KoiNativeArgument._choice('校验 CRC16', ['0', '1'], '1'),
      if (protocol == KoiCommandProtocol.zpl)
        const KoiNativeArgument._choice(
          '校验和（0 关闭，1 兼容补码，2 正和，3 八位补码）',
          ['0', '1', '2', '3'],
          '1',
        )
      else
        const KoiNativeArgument._choice(
          '校验和（0 关闭，1 兼容补码，2 正和）',
          ['0', '1', '2'],
          '1',
        ),
      const KoiNativeArgument._hex('文件数据（十六进制）', '00 0A 0D FF', (
        min: 0,
        max: 0xffffffff,
      )),
    ],
    const [],
    deviceOperation: true,
    cpclOpensSession: true,
    encodeValues: (values) {
      final filename = values.first;
      _validateCpclFilename(filename);
      // P1134473-11EN p.652 requires an extension and storage on E:.
      // P1073699-001 p.313 explicitly permits bare names and ignores drives
      // in CPCL. Preserve that behavior only for the CPCL entry.
      if (protocol == KoiCommandProtocol.zpl &&
          (!filename.contains('.') ||
              (filename.contains(':') &&
                  !filename.toUpperCase().startsWith('E:')))) {
        throw const FormatException('ZPL CISDFCRC16 需要文件扩展名，盘符仅支持 E: 或省略');
      }
      final data = _decodeHex(values.last);
      final fields = [
        '! $session',
        if (hasCrc) _encodeCisdfHex(values[1] == '1' ? _cisdfCrc(data) : 0, 4),
        filename,
        _encodeCisdfHex(data.length, 8),
        _encodeCisdfHex(_cisdfChecksum(data, values[values.length - 2]), 4),
      ];
      return (BytesBuilder(copy: false)
            ..add(ascii.encode('${fields.join('\r\n')}\r\n'))
            ..add(data))
          .takeBytes();
    },
  );
}

final _cpclTransferCommands = <KoiNativeCommand>[
  for (final session in const ['CISDF', 'CISDFCRC16', 'CISDFRCRC16'])
    _cisdfTransferForm(KoiCommandProtocol.cpcl, session),
];
