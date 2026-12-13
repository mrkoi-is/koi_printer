import 'dart:convert';
import 'dart:typed_data';

/// Maximum metric GAP or BLINE height in the TSC programming guide.
const koiTsplMaxMediaMarkMm = 127;

/// Model-dependent speed selections listed by the TSPL programming guide.
const koiTsplSpeedChoices = [
  '1',
  '1.5',
  '2',
  '2.5',
  '3',
  '3.5',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '10',
  '11',
  '12',
  '13',
  '14',
  '15',
  '16',
  '17',
  '18',
];

const _tsplSingleRatio = {
  '128',
  '128M',
  'EAN128',
  'EAN128M',
  'EAN13',
  'EAN13+2',
  'EAN13+5',
  'EAN8',
  'EAN8+2',
  'EAN8+5',
  'POST',
  'UPCA',
  'UPCA+2',
  'UPCA+5',
  'UPA+5',
  'UPCE',
  'UPCE+2',
  'UPCE+5',
  'UPE+5',
  'EAN14',
  'PLANET',
  'CODE49',
};
const _tsplTripleRatio = {'93', 'MSI', 'MSIC', 'PLESSEY'};

/// Normalizes positioned-label aliases to TSPL BARCODE identifiers.
String koiTsplLabelBarcodeType(String type) => switch (type.toUpperCase()) {
  'CODABAR' => 'CODA',
  'I2OF5' || 'ITF' => '25',
  final canonical => canonical,
};

/// Returns the default wide bar used by the SDK for a native barcode.
int koiTsplDefaultBarWidth(String type, int narrow) => switch (type) {
  'CPOST' => narrow * 7 ~/ 3,
  _ when _tsplSingleRatio.contains(type) => narrow,
  _ when _tsplTripleRatio.contains(type) => narrow * 3,
  _ => narrow * 2,
};

/// Treats the label model's legacy 2/2 default as a protocol-specific ratio.
int koiTsplLabelBarcodeWide(String type, int narrow, int wide) =>
    narrow == 2 && wide == 2 ? koiTsplDefaultBarWidth(type, narrow) : wide;

/// Checks the ratio for a native TSPL symbology.
bool koiTsplBarWidthValid(String type, int narrow, int wide) {
  if (_tsplSingleRatio.contains(type)) return narrow == wide;
  if (_tsplTripleRatio.contains(type)) return narrow * 3 == wide;
  if (type == 'CPOST') return narrow * 7 == wide * 3;
  return narrow * 2 == wide || narrow * 3 == wide || narrow * 5 == wide * 2;
}

final _tsplTextEscape = RegExp(r'\\\[(?:"|R|L)\]');

/// Identifies literal data that would be interpreted as a TSPL escape.
bool koiTsplHasQuotedEscape(String data) => _tsplTextEscape.hasMatch(data);

/// Returns the byte length after inserting TSPL quote and line escapes.
int koiTsplQuotedDataLength(List<int> data) =>
    data.length +
    3 *
        data
            .where((byte) => byte == 0x22 || byte == 0x0d || byte == 0x0a)
            .length;

/// Encodes a TSPL command with a quoted or byte-counted payload.
Uint8List koiTsplLabelLine(
  String command,
  List<String> fields,
  List<int> data, {
  bool counted = false,
  int? quotedLimit,
}) {
  final header = ascii.encode('$command ${fields.join(',')},');
  final result = BytesBuilder(copy: false)..add(header);
  if (counted) {
    result.add(data);
  } else {
    if (data.contains(0) || koiTsplHasQuotedEscape(latin1.decode(data))) {
      throw const FormatException('TSPL 引号内容包含空字节或已有转义序列');
    }
    if (quotedLimit != null && koiTsplQuotedDataLength(data) > quotedLimit) {
      throw FormatException('TSPL 转义后的内容最多 $quotedLimit 字节');
    }
    result.addByte(0x22);
    for (final byte in data) {
      switch (byte) {
        case 0x22:
          result.add(const [0x5c, 0x5b, 0x22, 0x5d]);
        case 0x0d:
          result.add(const [0x5c, 0x5b, 0x52, 0x5d]);
        case 0x0a:
          result.add(const [0x5c, 0x5b, 0x4c, 0x5d]);
        default:
          result.addByte(byte);
      }
    }
    result.addByte(0x22);
  }
  return (result..add(const [0x0d, 0x0a])).takeBytes();
}
