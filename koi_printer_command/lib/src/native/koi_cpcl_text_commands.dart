part of 'koi_native_commands.dart';

enum _CpclTextKind { bitmap, trueType, group, scaled, fitted }

const _cpclTextAliases = [
  'TEXT',
  'T',
  'VTEXT',
  'VT',
  'TEXT90',
  'T90',
  'TEXT180',
  'T180',
  'TEXT270',
  'T270',
];
const _cpclScaledAliases = ['SCALE-TEXT', 'ST', 'VSCALE-TEXT', 'VST'];
const _cpclFittedAliases = ['SCALE-TO-FIT', 'STF', 'VSCALE-TO-FIT', 'VSTF'];
const _cpclTextBitmap = KoiNativeArgument._text(
  '预缩放字体名称或编号',
  '7',
  _ArgumentWire.text,
  44,
);
const _cpclTextSize = KoiNativeArgument._integer('预缩放字体字号', 0, 65535, '0');
const _cpclTextTtf = KoiNativeArgument._text(
  '字体文件',
  'VERAMONO.TTF',
  _ArgumentWire.text,
  44,
);
const _cpclTextGroup = KoiNativeArgument._integer('字体组编号', 0, 9, '0');
const _cpclTextContent = KoiNativeArgument._text(
  '文字',
  'Sample',
  _ArgumentWire.text,
  8191,
);
const _cpclTextBytes = KoiNativeArgument._hex('当前编码的文字字节', '41 42 43', (
  min: 0,
  max: 8191,
));
const _cpclConcatEnd = 'ENDCONCAT';
final _cpclCountSyntax = RegExp(r'^[+-]?[0-9]{1,20}$');

List<String> _cpclTextVerbs(_CpclTextKind kind) => switch (kind) {
  _CpclTextKind.scaled => _cpclScaledAliases,
  _CpclTextKind.fitted => _cpclFittedAliases,
  _ => _cpclTextAliases,
};

List<KoiNativeArgument> _cpclFontArguments(_CpclTextKind kind) =>
    switch (kind) {
      _CpclTextKind.bitmap => const [_cpclTextBitmap, _cpclTextSize],
      _CpclTextKind.trueType => const [
        _cpclTextTtf,
        KoiNativeArgument._integer('横向尺寸（点）', 10, 1450, '20'),
        KoiNativeArgument._integer('纵向尺寸（点）', 10, 1450, '20'),
      ],
      _CpclTextKind.group => const [_cpclTextGroup],
      _CpclTextKind.scaled => const [
        _cpclTextTtf,
        KoiNativeArgument._integer('横向字号（磅）', 0, 65535, '18'),
        KoiNativeArgument._integer('纵向字号（磅）', 0, 65535, '18'),
      ],
      _CpclTextKind.fitted => const [
        _cpclTextTtf,
        KoiNativeArgument._decimal('文字区域宽度（当前单位）', 0, 65535, '150', 4),
        KoiNativeArgument._decimal('文字区域高度（当前单位）', 0, 65535, '35', 4),
      ],
    };

void _validateCpclFont(String name, _CpclTextKind kind) {
  final extension = name.contains('.')
      ? name.split('.').last.toUpperCase()
      : '';
  final extensions = switch (kind) {
    _CpclTextKind.bitmap => const ['', 'CPF'],
    _CpclTextKind.trueType => const ['TTF', 'FNT'],
    _ => const ['TTF', 'FNT', 'CSF'],
  };
  if (!_cpclFontName.hasMatch(name) || !extensions.contains(extension)) {
    throw const FormatException('字体名称或扩展名与所选字体类型不符');
  }
}

String _cpclTextHeader(String verb, _CpclTextKind kind, List<String> values) {
  if (kind == _CpclTextKind.group) return '$verb FG ${values.join(' ')}';
  _validateCpclFont(values.first, kind);
  return '$verb ${values.join(' ')}';
}

String _cpclTextIdSuffix(_CpclTextKind kind) => switch (kind) {
  _CpclTextKind.trueType => ' <TrueType>',
  _CpclTextKind.group => ' FG',
  _ => '',
};

KoiNativeCommand _cpclTextForm(
  String verb,
  _CpclTextKind kind, {
  bool binary = false,
}) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '$verb${_cpclTextIdSuffix(kind)}${binary ? ' <bytes>' : ''}',
  switch (kind) {
    _CpclTextKind.bitmap => '使用预缩放字体打印文字',
    _CpclTextKind.trueType => '按点尺寸打印 TrueType 文字',
    _CpclTextKind.group => '从字体组选择字号并打印文字',
    _CpclTextKind.scaled => '按磅值缩放字体并打印文字',
    _CpclTextKind.fitted => '将一行文字缩放至指定区域',
  },
  [
    ..._cpclFontArguments(kind),
    ..._cpclSymbolPosition,
    if (binary) _cpclTextBytes else _cpclTextContent,
  ],
  const [],
  encodeCpclValues: (values, syntax) {
    final data = binary ? _decodeHex(values.last) : ascii.encode(values.last);
    if (data.any((byte) => const [0, 10, 13].contains(byte))) {
      throw const FormatException('单行文字不能包含空字节或换行');
    }
    final heading = _cpclTextHeader(
      verb,
      kind,
      values.sublist(0, values.length - 1),
    );
    return _cpclBinaryLine(heading, data, syntax);
  },
);

Uint8List _encodeCpclFontGroup(
  String id,
  List<String> values,
  KoiCpclSyntax syntax,
) {
  final group = values[0];
  final entries = values[1];
  final pairs = entries.trim().split(RegExp(r'[ \t\n]+'));
  if (pairs.length.isOdd || pairs.length < 2 || pairs.length > 20) {
    throw const FormatException('一个字体组须包含 1–10 对字体名称和字号');
  }
  for (var i = 0; i < pairs.length; i += 2) {
    _validateCpclFont(pairs[i], _CpclTextKind.bitmap);
    pairs[i + 1] = _cpclTextSize.validate(pairs[i + 1]);
  }
  return ascii.encode('$id $group ${pairs.join(' ')}${syntax._lineEnding}');
}

KoiNativeCommand _cpclMultilineForm(String verb, _CpclTextKind kind) =>
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      '$verb${switch (kind) {
        _CpclTextKind.scaled => ' <scaled>',
        _CpclTextKind.fitted => ' <fitted>',
        _ => _cpclTextIdSuffix(kind),
      }}',
      '以相同字体和行距打印多行文字',
      [
        const KoiNativeArgument._decimal('行距（当前单位）', 0, 65535, '24', 4),
        KoiNativeArgument._choice(
          '文字指令',
          _cpclTextVerbs(kind),
          _cpclTextVerbs(kind).first,
        ),
        ..._cpclFontArguments(kind),
        ..._cpclSymbolPosition,
        const KoiNativeArgument._lines(
          '多行文字',
          'First line\nSecond line',
          null,
        ),
        const KoiNativeArgument._choice(
          '文字指令换行与结束标记',
          [
            'ENDMULTILINE',
            'ENDML',
            'NEWLINE + ENDMULTILINE',
            'NEWLINE + ENDML',
          ],
          'ENDMULTILINE',
        ),
      ],
      const [],
      allowTrailingExample: true,
      encodeCpclValues: (values, syntax) {
        final option = values.last;
        final content = values[values.length - 2];
        if (content.split('\n').any((line) => line.length > 8191)) {
          throw const FormatException('每行文字最多 8191 字节');
        }
        final data = _cpclMultilineBytes(content, syntax);
        _checkCpclSymbolData(data, 'ENDML', allowEmpty: true, syntax: syntax);
        _checkCpclSymbolData(
          data,
          'ENDMULTILINE',
          allowEmpty: true,
          syntax: syntax,
        );
        final text = _cpclTextHeader(
          values[1],
          kind,
          values.sublist(2, values.length - 2),
        );
        final separator = option.startsWith('NEWLINE + ')
            ? syntax._lineEnding
            : ' ';
        return _cpclSymbolBlock(
          '$verb ${values.first}$separator$text',
          data,
          option.endsWith('ENDML') ? 'ENDML' : 'ENDMULTILINE',
          syntax,
          fixedEnd: false,
        );
      },
    );

final _cpclConcatGroup = RegExp(r'^FG +([0-9]+) +(\S+) (.*)$');
final _cpclConcatScaled = RegExp(
  r'^(SCALE-TEXT|ST|VSCALE-TEXT|VST) +(\S+) +(\S+) +(\S+) +(\S+) (.*)$',
);
final _cpclConcatBitmap = RegExp(r'^(\S+) +(\S+) +(\S+) (.*)$');

String _validateCpclConcatLine(String line) {
  if (_cpclConcatGroup.firstMatch(line) case final match?) {
    _cpclTextGroup.validate(match[1]!);
    _cpclSymbolPosition.first.validate(match[2]!);
    return match[3]!;
  }
  if (_cpclConcatScaled.firstMatch(line) case final match?) {
    _validateCpclFont(match[2]!, _CpclTextKind.scaled);
    final font = _cpclFontArguments(_CpclTextKind.scaled);
    font[1].validate(match[3]!);
    font[2].validate(match[4]!);
    _cpclSymbolPosition.first.validate(match[5]!);
    return match[6]!;
  }
  if (_cpclConcatBitmap.firstMatch(line) case final match?) {
    _validateCpclFont(match[1]!, _CpclTextKind.bitmap);
    _cpclTextSize.validate(match[2]!);
    _cpclSymbolPosition.first.validate(match[3]!);
    return match[4]!;
  }
  throw const FormatException('CONCAT 每行须指定字体、偏移和文字');
}

Uint8List _encodeCpclConcat(
  String verb,
  List<String> values,
  KoiCpclSyntax syntax,
) {
  final x = values[0];
  final y = values[1];
  final entries = values[2];
  final lines = entries.split('\n');
  if (lines.length > 40) throw const FormatException('CONCAT 最多支持 40 个文字段');
  var length = 0;
  for (final line in lines) {
    length += _validateCpclConcatLine(line).length;
  }
  if (length > 2024) throw const FormatException('CONCAT 文字合计最多 2024 字节');
  return _cpclSymbolBlock(
    '$verb $x $y',
    _cpclMultilineBytes(entries, syntax),
    _cpclConcatEnd,
    syntax,
    fixedEnd: false,
  );
}

final _cpclTextCommands = <KoiNativeCommand>[
  for (final kind in _CpclTextKind.values)
    for (final verb in _cpclTextVerbs(kind)) ...[
      _cpclTextForm(verb, kind),
      _cpclTextForm(verb, kind, binary: true),
    ],
  for (final verb in const ['MULTILINE', 'ML'])
    for (final kind in _CpclTextKind.values) _cpclMultilineForm(verb, kind),
  for (final verb in const ['ENDMULTILINE', 'ENDML'])
    KoiNativeCommandCatalog._line(KoiCommandProtocol.cpcl, verb, '结束多行文字'),
  for (final verb in const ['FONT-GROUP', 'FG', '! U1 FONT-GROUP', '! U1 FG'])
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      verb,
      '为自动调整字号配置字体组',
      const [
        _cpclTextGroup,
        KoiNativeArgument._lines(
          '字体和字号（每行一对）',
          '7 0\n0 3',
          640,
        ),
      ],
      const [],
      deviceOperation: true,
      cpclOpensSession: verb.startsWith('! '),
      encodeCpclValues: (values, syntax) =>
          _encodeCpclFontGroup(verb, values, syntax),
    ),
  for (final verb in const ['CONCAT', 'VCONCAT'])
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      verb,
      '将不同字体或字号的文字拼接到一行',
      const [
        ..._cpclSymbolPosition,
        KoiNativeArgument._lines(
          '文字段（每行指定字体和偏移）',
          '7 0 0 SAMPLE\nST VERAMONO.TTF 18 18 0 LABEL',
          null,
        ),
      ],
      const [],
      encodeCpclValues: (values, syntax) =>
          _encodeCpclConcat(verb, values, syntax),
    ),
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    _cpclConcatEnd,
    '结束拼接文字',
  ),
  KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    'COUNT',
    '按批次增减前一字段末尾的数字',
    const [
      KoiNativeArgument._text('增量（最多 20 位，可带符号）', '1', _ArgumentWire.text, 21),
    ],
    const [0x43, 0x4f, 0x55, 0x4e, 0x54, 0x20],
    suffix: '\r\n',
    validateValues: (values) {
      if (!_cpclCountSyntax.hasMatch(values.single)) {
        throw const FormatException('批次增量须为带可选符号的 1–20 位数字');
      }
    },
  ),
  for (final verb in const [
    'COUNTRY',
    'CHAR-SET',
    '! U1 COUNTRY',
    '! U1 CHAR-SET',
  ])
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      verb,
      '设置内置编码或自定义字符映射',
      const [
        KoiNativeArgument._text(
          '代码页或不带扩展名的 DAT 映射名',
          'CHINA',
          _ArgumentWire.text,
          38,
        ),
      ],
      ascii.encode('$verb '),
      suffix: '\r\n',
      deviceOperation: true,
      validateValues: (values) {
        if (!_cpclFontName.hasMatch(values.single) ||
            values.single.contains('.')) {
          throw const FormatException('输入代码页名称或不带 DAT 扩展名的映射名称');
        }
      },
    ),
];
