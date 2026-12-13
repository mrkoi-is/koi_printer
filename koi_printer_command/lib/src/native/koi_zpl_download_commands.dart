part of 'koi_native_commands.dart';

const _zplFieldBytes = 99999;
const _zplHexData = KoiNativeArgument._hex('图像字节（十六进制）', 'AA 55', (
  min: 1,
  max: _zplFieldBytes,
));
const _zplGraphicRow = KoiNativeArgument._integer(
  '每行字节数',
  1,
  _zplFieldBytes,
  '1',
);
const _zplDownloadData = KoiNativeArgument._hex('文件字节（十六进制）', '00 01', (
  min: 1,
  max: 0x7fffffff,
));
const _zplDownloadEncoding = KoiNativeArgument._choice(
  '数据编码',
  ['HEX', 'B64', 'Z64'],
  'HEX',
);
const _zplDownloadTypes = {
  'B': ['BMP'],
  'E': ['TTE'],
  'G': ['GRF'],
  'P': ['PNG'],
  'T': ['TTF', 'OTF'],
  'X': ['PCX'],
  'NRD': ['NRD'],
  'PAC': ['PAC'],
  'C': ['WML'],
  'F': ['HTM'],
  'H': ['GET'],
};

final _zplGlyphHeader = RegExp(
  r'^([0-9a-fA-F]{1,4})\.(\d+)\.(\d+)\.(-?\d+)\.(-?\d+)\.(-?\d+)\.([\s\S]*)$',
);
final _zplCopyright = RegExp(r'^[A-Za-z0-9 ]{1,63}$');

int _zplDownloadCrc(String text) {
  var crc = 0;
  for (final byte in text.codeUnits) {
    crc = _shiftCcittByte(crc ^ (byte << 8));
  }
  return crc;
}

String _zplEncodedDownload(String encoding, String hex) {
  if (encoding == 'HEX') return hex.toUpperCase();
  final bytes = _decodeHex(hex);
  final payload = base64.encode(
    encoding == 'Z64' ? const ZLibEncoder().encodeBytes(bytes) : bytes,
  );
  final crc = _zplDownloadCrc(payload)
      .toRadixString(16)
      .padLeft(4, '0')
      .toUpperCase();
  return ':$encoding:$payload:$crc';
}

void _validateZplGraphicLength(int bytes, int bytesPerRow) {
  if (bytes % bytesPerRow != 0) {
    throw const FormatException('图像字节长度必须包含整数行');
  }
}

void _validateZplDownloadName(String name, String extension) {
  final explicit = name.contains('.') ? name : '$name.$extension';
  _validateZplObject(explicit, extensions: [extension]);
}

Uint8List _zplGraphicField(
  List<String> values,
  KoiZplSyntax syntax,
  String mode,
) {
  final row = int.parse(values[0]);
  final data = values.last;
  final wireBytes = data.length ~/ 2;
  final expanded = mode == 'C' ? int.parse(values[1]) : wireBytes;
  _validateZplGraphicLength(expanded, row);
  final fields = syntax._parameters([
    mode,
    wireBytes,
    expanded,
    row,
  ], trailingDelimiter: true);
  final prefix = ascii.encode('${syntax._format}GF$fields');
  if (mode != 'A') {
    return (BytesBuilder(copy: false)
          ..add(prefix)
          ..add(_decodeHex(data)))
        .takeBytes();
  }
  return (BytesBuilder(copy: false)
        ..add(prefix)
        ..add(ascii.encode(_zplEncodedDownload(values[1], data))))
      .takeBytes();
}

void _validateZplEncodingTable(String hex) {
  if (hex.length % 8 != 0) {
    throw const FormatException('编码表必须由目标与来源各占两字节的配对组成');
  }
  var previous = -1;
  for (var offset = 4; offset < hex.length; offset += 8) {
    final source = int.parse(hex.substring(offset, offset + 4), radix: 16);
    if (source <= previous) {
      throw const FormatException('编码表必须按来源字符码递增排列');
    }
    previous = source;
  }
}

Uint8List _encodeZplBitmapFont(List<String> values, KoiZplSyntax syntax) {
  final name = values[0];
  final height = values[1];
  final width = values[2];
  final base = values[3];
  final space = values[4];
  final copyright = values[5];
  final encoding = values[6];
  final data = values[7];
  _validateZplDownloadName(name, 'FNT');
  final maxHeight = int.parse(height);
  final maxWidth = int.parse(width);
  if (int.parse(base) > maxHeight ||
      int.parse(space) > maxWidth ||
      !_zplCopyright.hasMatch(copyright)) {
    throw const FormatException('基线、空格宽度或版权名称不符合字模定义');
  }
  final parts = data.trim().split('#');
  if (parts.first.isNotEmpty || parts.length < 2 || parts.length > 257) {
    throw const FormatException('输入 1–256 条以 # 开头的字模');
  }
  final codes = <int>{};
  final fields = syntax._parameters(
    [name, 'N', height, width, base, space, parts.length - 1, copyright],
    trailingDelimiter: true,
  );
  final output = StringBuffer('${syntax._control}DB$fields');
  for (final glyph in parts.skip(1)) {
    final match = _zplGlyphHeader.firstMatch(glyph);
    if (match == null) throw const FormatException('字模头无效');
    final rows = int.tryParse(match[2]!);
    final dots = int.tryParse(match[3]!);
    final bitmap = match[7]!.replaceAll(KoiNativeArgument._hexWhitespace, '');
    final code = int.parse(match[1]!, radix: 16);
    if (!codes.add(code) ||
        rows == null ||
        dots == null ||
        rows < 1 ||
        rows > maxHeight ||
        dots < 1 ||
        dots > maxWidth ||
        rows * ((dots + 7) ~/ 8) * 2 != bitmap.length ||
        !KoiNativeArgument._hexDigits.hasMatch(bitmap)) {
      throw const FormatException('字模字符码重复、尺寸越界或位图长度无效');
    }
    final attributes = [for (var i = 1; i <= 6; i++) match[i]!].join('.');
    output
      ..write('#$attributes.')
      ..write(_zplEncodedDownload(encoding, bitmap));
  }
  return Uint8List.fromList(ascii.encode(output.toString()));
}

bool _zplHasPngSignature(String value) =>
    value.toUpperCase().startsWith('89504E470D0A1A0A');

Uint8List _encodeZplObjectDownload({
  required KoiZplSyntax syntax,
  required String name,
  required String type,
  required String mode,
  required String hex,
  String encoding = 'HEX',
  int? rowBytes,
  int? expandedBytes,
}) {
  _validateZplObject(name, extensions: _zplDownloadTypes[type]!);
  if ((type == 'NRD' || type == 'PAC') && !name.startsWith('E:')) {
    throw const FormatException('NRD 和 PAC 文件必须存储在 E 盘');
  }
  final bytes = expandedBytes ?? hex.length ~/ 2;
  if (rowBytes case final row?) _validateZplGraphicLength(bytes, row);
  if (type == 'P' && !_zplHasPngSignature(hex)) {
    throw const FormatException('PNG 文件缺少文件签名');
  }
  final fields = syntax._parameters(
    [name, mode, type, bytes, rowBytes ?? ''],
    trailingDelimiter: true,
  );
  final prefix = '${syntax._control}DY$fields';
  final payload = mode == 'B' || mode == 'C'
      ? _decodeHex(hex)
      : ascii.encode(_zplEncodedDownload(encoding, hex));
  return (BytesBuilder(copy: false)
        ..add(ascii.encode(prefix))
        ..add(payload))
      .takeBytes();
}

final _zplDownloadCommands = <KoiNativeCommand>[
  _zplForm(
    '^GF',
    '写入图像字段（ASCII、B64 或 Z64）',
    arguments: [_zplGraphicRow, _zplDownloadEncoding, _zplHexData],
    encode: (values, syntax) => _zplGraphicField(values, syntax, 'A'),
  ),
  _zplForm(
    '^GF <binary>',
    '写入二进制图像字段',
    arguments: [_zplGraphicRow, _zplHexData],
    encode: (values, syntax) => _zplGraphicField(values, syntax, 'B'),
  ),
  _zplForm(
    '^GF <compressed>',
    '写入已压缩的二进制图像字段',
    arguments: [
      _zplGraphicRow,
      _zplInteger('展开后图像的字节数', 1, _zplFieldBytes, 2),
      _zplHexData,
    ],
    encode: (values, syntax) => _zplGraphicField(values, syntax, 'C'),
  ),
  _zplForm(
    '~DG',
    '保存图像到打印机存储设备',
    device: true,
    arguments: [
      _zplObject('R:LOGO.GRF'),
      _zplGraphicRow,
      _zplDownloadEncoding,
      _zplDownloadData,
    ],
    encode: (values, syntax) {
      final name = values[0];
      final row = values[1];
      final encoding = values[2];
      final hex = values[3];
      _validateZplDownloadName(name, 'GRF');
      final bytes = hex.length ~/ 2;
      _validateZplGraphicLength(bytes, int.parse(row));
      final fields = syntax._parameters([
        name,
        bytes,
        row,
      ], trailingDelimiter: true);
      final payload = _zplEncodedDownload(encoding, hex);
      return Uint8List.fromList(
        ascii.encode('${syntax._control}DG$fields$payload'),
      );
    },
  ),
  _zplForm(
    '~DB',
    '保存带字模和基线信息的位图字体',
    device: true,
    arguments: [
      _zplObject('R:FONT.FNT'),
      _zplInteger('字模最大高度', 1, 32000, 8),
      _zplInteger('字模最大宽度', 1, 32000, 8),
      _zplInteger('基线', 1, 32000, 7),
      _zplInteger('空格宽度', 1, 32000, 4),
      const KoiNativeArgument._text('版权名称', 'EXAMPLE', _ArgumentWire.text, 63),
      _zplDownloadEncoding,
      const KoiNativeArgument._lines(
        '字模（#字符码.高.宽.X.Y.步进.十六进制位图）',
        '#41.1.8.0.0.8.AA\n#42.1.8.0.0.8.55',
        null,
      ),
    ],
    encode: _encodeZplBitmapFont,
  ),
  for (final (id, title, extension) in const [
    ('~DE', '保存字符编码映射表', 'DAT'),
    ('~DS', '保存已转换的 Intellifont 字体', 'FNT'),
    ('~DT', '保存已转换的有限字符 TrueType 字体', 'DAT'),
    ('~DU', '保存已转换的扩展字符 TrueType 字体', 'FNT'),
  ])
    _zplForm(
      id,
      title,
      device: true,
      arguments: [
        _zplObject('R:FONT.$extension'),
        _zplDownloadEncoding,
        if (id == '~DE')
          const KoiNativeArgument._hex('映射表字节', '00 31 00 41', (
            min: 4,
            max: 0x7fffffff,
          ))
        else
          _zplDownloadData,
      ],
      encode: (values, syntax) {
        final name = values[0];
        final encoding = values[1];
        final hex = values[2];
        _validateZplDownloadName(name, extension);
        if (id == '~DE') _validateZplEncodingTable(hex);
        final data = _zplEncodedDownload(encoding, hex);
        final size = hex.length ~/ 2;
        final fields = syntax._parameters([
          name,
          size,
        ], trailingDelimiter: true);
        final mnemonic = id.substring(1);
        return Uint8List.fromList(
          ascii.encode('${syntax._control}$mnemonic$fields$data'),
        );
      },
    ),
  _zplForm(
    '~DY',
    '下载图像、证书或其他设备文件',
    device: true,
    arguments: [
      _zplObject('R:IMAGE.BMP'),
      _zplSelect(
        '文件类型',
        _zplDownloadTypes.keys.where((type) => type != 'G').toList(),
      ),
      _zplDownloadEncoding,
      _zplDownloadData,
    ],
    encode: (values, syntax) {
      final name = values[0];
      final type = values[1];
      final encoding = values[2];
      final hex = values[3];
      return _encodeZplObjectDownload(
        syntax: syntax,
        name: name,
        type: type,
        mode: 'A',
        encoding: encoding,
        hex: hex,
      );
    },
  ),
  _zplForm(
    '~DY <raster>',
    '下载未压缩的 GRF 位图',
    device: true,
    arguments: [
      _zplObject('R:IMAGE.GRF'),
      _zplGraphicRow,
      _zplDownloadEncoding,
      _zplDownloadData,
    ],
    encode: (values, syntax) {
      final name = values[0];
      final row = values[1];
      final encoding = values[2];
      final hex = values[3];
      return _encodeZplObjectDownload(
        syntax: syntax,
        name: name,
        type: 'G',
        mode: 'A',
        rowBytes: int.parse(row),
        encoding: encoding,
        hex: hex,
      );
    },
  ),
  _zplForm(
    '~DY <binary font>',
    '下载二进制 TrueType 或 OpenType 字体',
    device: true,
    arguments: [
      _zplObject('E:FONT.TTF'),
      _zplSelect('文件类型', ['T', 'E']),
      _zplDownloadData,
    ],
    encode: (values, syntax) {
      final name = values[0];
      final type = values[1];
      final hex = values[2];
      return _encodeZplObjectDownload(
        syntax: syntax,
        name: name,
        type: type,
        mode: 'B',
        hex: hex,
      );
    },
  ),
  _zplForm(
    '~DY <png>',
    '按 PNG 格式压缩存储位图',
    device: true,
    arguments: [
      _zplObject('R:IMAGE.PNG'),
      const KoiNativeArgument._hex(
        'PNG 文件字节',
        '89504E470D0A1A0A0000000D49484452000000010000000108000000003A7E9B55'
            '0000000A49444154789C636000000002000148AFA471'
            '0000000049454E44AE426082',
        (min: 8, max: 0x7fffffff),
      ),
    ],
    encode: (values, syntax) => _encodeZplObjectDownload(
      syntax: syntax,
      name: values.first,
      type: 'P',
      mode: 'P',
      encoding: 'Z64',
      hex: values.last,
    ),
  ),
  _zplForm(
    '~DY <ar>',
    '写入 BAR-ONE AR 压缩的图像',
    device: true,
    arguments: [
      _zplObject('R:IMAGE.GRF'),
      _zplGraphicRow,
      _zplInteger('展开后的位图字节数', 1, 0x7fffffff, 2),
      _zplDownloadData,
    ],
    encode: (values, syntax) {
      final name = values[0];
      final row = values[1];
      final size = values[2];
      final hex = values[3];
      return _encodeZplObjectDownload(
        syntax: syntax,
        name: name,
        type: 'G',
        mode: 'C',
        rowBytes: int.parse(row),
        expandedBytes: int.parse(size),
        hex: hex,
      );
    },
  ),
];
