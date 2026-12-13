part of 'koi_native_commands.dart';

String _encodeCisdfHex(int value, int digits) =>
    value.toRadixString(16).padLeft(digits, '0').toUpperCase();

int _cisdfChecksum(List<int> data) {
  var sum = 0;
  for (final byte in data) {
    sum = (sum + byte) & 0xffff;
  }
  // The binary example in the Link-OS guide uses the 16-bit complement.
  return (-sum) & 0xffff;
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
      const KoiNativeArgument._choice('校验字节和', ['0', '1'], '1'),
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
      final data = _decodeHex(values.last);
      final fields = [
        '! $session',
        if (hasCrc) _encodeCisdfHex(values[1] == '1' ? _cisdfCrc(data) : 0, 4),
        filename,
        _encodeCisdfHex(data.length, 8),
        _encodeCisdfHex(
          values[values.length - 2] == '1' ? _cisdfChecksum(data) : 0,
          4,
        ),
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
