part of 'koi_native_commands.dart';

const _tsplRotation = KoiNativeArgument._choice('旋转角度', [
  '0',
  '90',
  '180',
  '270',
], '0');
const _tsplAlignment = KoiNativeArgument._choice('对齐方式（空值为省略）', [
  '',
  '0',
  '1',
  '2',
  '3',
], '');
const _tsplLabelFont = KoiNativeArgument._text(
  '内部字体编号或字体文件名',
  '0',
  _ArgumentWire.text,
  64,
);
const _tsplLabelFontWidth = KoiNativeArgument._decimal(
  '横向倍率或宽度（磅）',
  0,
  65535,
  '12',
  4,
);
const _tsplLabelFontHeight = KoiNativeArgument._decimal(
  '纵向倍率或高度（磅）',
  0,
  65535,
  '12',
  4,
);
const _tsplLabelData = KoiNativeArgument._text(
  '内容',
  'SAMPLE',
  _ArgumentWire.text,
  8191,
);
const _tsplLabelBytes = KoiNativeArgument._hex('内容字节（十六进制）', '41 42 43', (
  min: 0,
  max: 8191,
));
final _tsplBitmapFont = RegExp(
  r'^(?:[1-8]|[^.]+\.(?:BF2|EFT|FNT))$',
  caseSensitive: false,
);

void _validateTsplLabelFont(String font, String width, String height) {
  _tsplCheckFilename(font, _tsplFilename);
  if (_tsplBitmapFont.hasMatch(font) &&
      [width, height].any((scale) {
        final factor = int.tryParse(scale);
        return factor == null || factor < 1 || factor > 10;
      })) {
    throw const FormatException('位图字体的缩放倍率须为 1–10 的整数');
  }
  if (double.parse(width) <= 0 || double.parse(height) <= 0) {
    throw const FormatException('字体尺寸必须大于零');
  }
}

KoiNativeCommand _tsplLabelText({
  required bool block,
  required bool binary,
  bool expression = false,
}) {
  final mnemonic = block ? 'BLOCK' : 'TEXT';
  return KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    expression ? 'TEXT <expression>' : '$mnemonic${binary ? ' <bytes>' : ''}',
    expression
        ? '在指定位置打印设备变量表达式'
        : block
        ? '在指定区域打印段落'
        : '在指定位置打印文字',
    [
      ..._tsplImagePosition,
      if (block) ...const [_tsplWidth, _tsplHeight],
      _tsplLabelFont,
      _tsplRotation,
      _tsplLabelFontWidth,
      _tsplLabelFontHeight,
      if (block)
        const KoiNativeArgument._integer('行距增量（点）', -65535, 65535, '0'),
      _tsplAlignment,
      if (block)
        const KoiNativeArgument._choice('缩小字号以适应区域', ['', '0', '1'], ''),
      if (expression)
        const KoiNativeArgument._text(
          '设备变量表达式（计数器、时钟或设备信息）',
          '@1',
          _ArgumentWire.text,
          8191,
        )
      else if (binary)
        _tsplLabelBytes
      else if (block)
        const KoiNativeArgument._lines(
          '段落数据',
          'First line\nSecond line',
          4092,
        )
      else
        _tsplLabelData,
    ],
    const [],
    encodeValues: (values) {
      final fontIndex = block ? 4 : 2;
      final font = values[fontIndex];
      final width = values[fontIndex + 2];
      final height = values[fontIndex + 3];
      _validateTsplLabelFont(font, width, height);
      final align = values[fontIndex + (block ? 5 : 4)];
      final fit = block ? values[10] : '';
      final fields = [
        ...values.take(fontIndex),
        '"$font"',
        values[fontIndex + 1],
        width,
        height,
        if (block) values[8],
        if (align.isNotEmpty) align else if (fit.isNotEmpty) '0',
        if (fit.isNotEmpty) fit,
      ];
      if (expression) return koiTsplExpressionLine(fields, values.last);
      final data = binary ? _decodeHex(values.last) : ascii.encode(values.last);
      return koiTsplLabelLine(
        mnemonic,
        fields,
        data,
        quotedLimit: block ? 4092 : null,
      );
    },
  );
}

const _tsplBarcodeText = {
  '128': 'ABC123',
  '128M': '!104ABC123',
  'EAN128': '0101234567890128',
  'EAN128M': '!105!1020101234567890128',
  '25': '123456',
  '25C': '12345',
  '25S': '123456',
  '25I': '123456',
  '39': 'ABC123',
  '39C': 'ABC123',
  '39S': 'ABC123',
  '93': 'ABC123',
  'EAN13': '123456789012',
  'EAN13+2': '12345678901201',
  'EAN13+5': '12345678901212345',
  'EAN8': '1234567',
  'EAN8+2': '123456701',
  'EAN8+5': '123456712345',
  'CODA': 'A12345B',
  'POST': '12345',
  'UPCA': '12345678901',
  'UPCA+2': '1234567890112',
  'UPCA+5': '1234567890112345',
  'UPA+5': '1234567890112345',
  'UPCE': '123456',
  'UPCE+2': '12345612',
  'UPCE+5': '12345612345',
  'UPE+5': '12345612345',
  'MSI': '123456',
  'MSIC': '123456',
  'PLESSEY': '123456',
  'CPOST': '1234567890',
  'ITF14': '1234567890123',
  'EAN14': '1234567890123',
  '11': '12345-7',
  'TELEPEN': 'TSPL123',
  'TELEPENN': '123456',
  'PLANET': '12345678901',
  'CODE49': 'TSPL 49',
  'DPI': '12345678901',
  'DPL': '1234567890123',
  'LOGMARS': 'ABC123',
};
const _tsplBarFixedDigits = {
  'EAN13': 12,
  'EAN13+2': 14,
  'EAN13+5': 17,
  'EAN8': 7,
  'EAN8+2': 9,
  'EAN8+5': 12,
  'UPCA': 11,
  'UPCA+2': 13,
  'UPCA+5': 16,
  'UPA+5': 16,
  'UPCE': 6,
  'UPCE+2': 8,
  'UPCE+5': 11,
  'UPE+5': 11,
  'ITF14': 13,
  'EAN14': 13,
  'DPI': 11,
  'DPL': 13,
};
const _tsplBarDigitLimits = {'TELEPENN': 60, 'PLANET': 38};
const _tsplBarAsciiLimits = {'TELEPEN': 30, 'CODE49': 81};
final _tsplCode39 = RegExp(r'^[0-9A-Z .$/+%\-]+$');
final _tsplCode11 = RegExp(r'^[0-9\-]+$');
final _tsplCodabar = RegExp(r'^[A-D]?[0-9\-$:/.+]+[A-D]?$');

enum _TsplCode128Set { a, b, c }

// TSC pp. 56 and 61. Only the listed !ddd sequences are controls. The
// exclamation mark itself is also a data character in sets A and B.
final _tspl128Control = RegExp('!(09[6-9]|10[0-5])');

bool _tsplManual128Valid(String text) {
  var current = _TsplCode128Set.b;
  _TsplCode128Set? shift;
  var hasData = false;
  var i = 0;
  while (i < text.length) {
    final control = _tspl128Control.matchAsPrefix(text, i);
    if (control != null) {
      if (shift != null) return false;
      final code = int.parse(control[1]!);
      if (current == _TsplCode128Set.c && code < 100) return false;
      switch (code) {
        case 96 || 97 || 102:
          hasData = true;
        case 98:
          shift = current == _TsplCode128Set.a
              ? _TsplCode128Set.b
              : _TsplCode128Set.a;
        case 99:
          current = _TsplCode128Set.c;
        case 100:
          // In B this is FNC4, which leaves the set unchanged.
          current = _TsplCode128Set.b;
        case 101:
          // Likewise FNC4 in A.
          current = _TsplCode128Set.a;
        case 103 || 104 || 105:
          if (i != 0) return false;
          current = _TsplCode128Set.values[code - 103];
      }
      i = control.end;
      continue;
    }
    final byte = text.codeUnitAt(i++);
    switch (shift ?? current) {
      case _TsplCode128Set.a:
        if (byte > 95) return false;
      case _TsplCode128Set.b:
        if (byte < 32 || byte > 127) return false;
      case _TsplCode128Set.c:
        if (!_cpclAsciiDigit(byte) ||
            i == text.length ||
            !_cpclAsciiDigit(text.codeUnitAt(i++))) {
          return false;
        }
    }
    shift = null;
    hasData = true;
  }
  return hasData && shift == null;
}

void _validateTsplLinearData(String type, List<int> data) {
  final digits = data.every(_cpclAsciiDigit);
  final length = data.length;
  final text = latin1.decode(data);
  final bool valid;
  if (_tsplBarFixedDigits[type] case final count?) {
    valid = digits && length == count;
  } else if (_tsplBarDigitLimits[type] case final maximum?) {
    valid = digits && length <= maximum;
  } else if (_tsplBarAsciiLimits[type] case final maximum?) {
    valid = data.every((byte) => byte <= 127) && length <= maximum;
  } else {
    valid = switch (type) {
      '128M' || 'EAN128M' => _tsplManual128Valid(text),
      '25' => digits && length.isEven,
      '25C' => digits && length.isOdd,
      '25S' || '25I' || 'MSI' || 'MSIC' || 'PLESSEY' || 'CPOST' => digits,
      'POST' => digits && const [5, 9, 11].contains(length),
      '39S' || 'LOGMARS' => _tsplCode39.hasMatch(text),
      '11' => _tsplCode11.hasMatch(text),
      'CODA' => _tsplCodabar.hasMatch(text),
      _ => data.every((byte) => byte <= 127),
    };
  }
  if (!valid || data.isEmpty) throw FormatException('数据不符合 $type 的字符集或长度要求');
}

KoiNativeCommand _tsplBarcodeForm({String? type, bool binary = false}) {
  final selected = type ?? '128';
  final narrow = switch (selected) {
    'POST' => 1,
    'CPOST' => 3,
    _ => 2,
  };
  final wide = koiTsplDefaultBarWidth(selected, narrow);
  return KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    'BARCODE${type == null ? '' : ' $type'}${binary ? ' <bytes>' : ''}',
    '绘制一维条码${type == null ? '' : ' $type'}',
    [
      ..._tsplImagePosition,
      if (type == null)
        KoiNativeArgument._choice(
          '码制',
          _tsplBarcodeText.keys.toList(),
          selected,
        ),
      _tsplHeight,
      const KoiNativeArgument._choice('可读文字', ['0', '1', '2', '3'], '1'),
      _tsplRotation,
      KoiNativeArgument._integer('窄条宽度（点）', 1, 65535, '$narrow'),
      KoiNativeArgument._integer('宽条宽度（点）', 1, 65535, '$wide'),
      _tsplAlignment,
      if (binary)
        _tsplLabelBytes
      else
        KoiNativeArgument._text(
          '内容',
          _tsplBarcodeText[selected]!,
          _ArgumentWire.text,
          8191,
        ),
    ],
    const [],
    encodeValues: (values) {
      final flavor = type ?? values[2];
      final start = type == null ? 3 : 2;
      final height = values[start];
      final readable = values[start + 1];
      final rotation = values[start + 2];
      final narrow = values[start + 3];
      final wide = values[start + 4];
      final align = values[start + 5];
      final content = values[start + 6];
      final data = binary ? _decodeHex(content) : ascii.encode(content);
      final limit = koiTsplNarrowLimit(flavor);
      if (limit != null && int.parse(narrow) > limit) {
        throw FormatException('$flavor 的窄条宽度不得超过 $limit 点');
      }
      if (!koiTsplBarWidthValid(flavor, int.parse(narrow), int.parse(wide))) {
        throw FormatException('窄条和宽条的比例不适用于 $flavor');
      }
      _validateTsplLinearData(flavor, data);
      return koiTsplLabelLine('BARCODE', [
        values[0],
        values[1],
        '"$flavor"',
        height,
        readable,
        rotation,
        narrow,
        wide,
        if (align.isNotEmpty) align,
      ], data);
    },
  );
}

final _tsplLabelCommands = <KoiNativeCommand>[
  for (final block in const [false, true])
    for (final binary in const [false, true])
      _tsplLabelText(block: block, binary: binary),
  _tsplLabelText(block: false, binary: false, expression: true),
  _tsplBarcodeForm(),
  _tsplBarcodeForm(binary: true),
  for (final type in _tsplBarcodeText.keys) _tsplBarcodeForm(type: type),
];
