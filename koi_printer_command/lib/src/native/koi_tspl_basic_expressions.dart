part of 'koi_native_commands.dart';

final _tsplBasicVariableName = RegExp(r'^[A-Za-z][A-Za-z0-9_]*\$?$');
final _tsplBasicCharacter = RegExp(r'^[A-Za-z0-9_@$.+\-*/\\^=<>&% \t]$');
const _tsplBasicQuotedEscape = r'\["]';

KoiNativeArgument _tsplBasicExpression(String label, String example) =>
    KoiNativeArgument._text(label, example, _ArgumentWire.text, 2048);

KoiNativeArgument _tsplBasicVariable(String label, String example) =>
    KoiNativeArgument._text(label, example, _ArgumentWire.text, 64);

void _checkTsplBasicVariable(String value, {bool? string}) {
  if (!_tsplBasicVariableName.hasMatch(value) ||
      (string != null && value.endsWith(r'$') != string)) {
    throw const FormatException(r'请输入有效的 BASIC 变量名，并按需要添加 $ 后缀');
  }
}

String _quoteTsplBasic(String text) =>
    '"${text.replaceAll('"', _tsplBasicQuotedEscape)}"';

Uint8List _tsplBasicLine(String line) =>
    Uint8List.fromList(ascii.encode('$line\r\n'));

List<String> _splitTsplBasicExpressions(
  String source, {
  bool allowList = false,
  bool inlineStatement = false,
}) {
  var quoted = false;
  var depth = 0;
  var first = 0;
  final expressions = <String>[];
  for (var index = 0; index < source.length; index++) {
    final character = source[index];
    if (quoted && source.startsWith(_tsplBasicQuotedEscape, index)) {
      index += _tsplBasicQuotedEscape.length - 1;
    } else if (character == '"') {
      quoted = !quoted;
    } else if (!quoted) {
      switch (character) {
        case '(':
          depth++;
        case ')':
          if (--depth < 0) throw const FormatException('BASIC 括号未配对');
        case ',' when depth == 0 && allowList:
          expressions.add(source.substring(first, index).trim());
          first = index + 1;
        case ',' when depth != 0 || inlineStatement:
        case ';' when inlineStatement:
          break;
        default:
          if (!_tsplBasicCharacter.hasMatch(character)) {
            throw const FormatException('BASIC 表达式中存在无效字符或多余参数');
          }
      }
    }
  }
  if (quoted || depth != 0) {
    throw const FormatException('BASIC 表达式的引号或括号未配对');
  }
  expressions.add(source.substring(first).trim());
  if (expressions.any((expression) => expression.isEmpty)) {
    throw const FormatException('BASIC 表达式不能为空');
  }
  return expressions;
}

String _tsplBasicOperand(String expression) =>
    _splitTsplBasicExpressions(expression).single;

KoiNativeCommand _tsplBasicFunction(
  String name,
  String label,
  List<KoiNativeArgument> arguments, {
  String? id,
  bool device = false,
  void Function(List<String>)? validate,
}) {
  final returnsString = name.endsWith(r'$');
  return _tsplSetup(
    id ?? '$name()',
    label,
    device: device,
    arguments: [
      _tsplBasicVariable('结果变量', returnsString ? r'RESULT$' : 'RESULT'),
      ...arguments,
    ],
    encode: (values) {
      final destination = values.first;
      _checkTsplBasicVariable(destination, string: returnsString);
      final operands = [
        for (final (index, value) in values.skip(1).indexed)
          if (value.trim().isNotEmpty || arguments[index].example.isNotEmpty)
            _tsplBasicOperand(value),
      ];
      validate?.call(operands);
      return _tsplBasicLine('$destination=$name(${operands.join(',')})');
    },
  );
}

KoiNativeArgument _tsplBasicOptional(String label) =>
    _tsplBasicExpression('$label（可省略）', '');

void _tsplBasicIntegerLiteral(String operand, int min, int max) {
  final value = num.tryParse(operand);
  if (value != null && (value % 1 != 0 || value < min || value > max)) {
    throw FormatException('数值常量须为 $min 至 $max 的整数');
  }
}

final KoiNativeArgument _tsplBasicText = _tsplBasicExpression(
  '字符串表达式',
  r'TEXT$',
);
final KoiNativeArgument _tsplBasicNumber = _tsplBasicExpression('数值表达式', 'N');
const _tsplBasicHandle = KoiNativeArgument._choice('文件句柄', ['0', '1'], '0');
final KoiNativeArgument _tsplBasicPosition = _tsplBasicExpression('字符位置', '1');
final KoiNativeArgument _tsplBasicCount = _tsplBasicExpression('字符数', '3');
final KoiNativeArgument _tsplBasicByteCount = _tsplBasicExpression('字节数', '6');
final KoiNativeArgument _tsplBasicNeedle = _tsplBasicExpression(
  '查找表达式',
  '"ABC"',
);

final _tsplBasicFunctions = <KoiNativeCommand>[
  _tsplBasicFunction('ABS', '计算绝对值', [_tsplBasicNumber], id: 'ABS( )'),
  _tsplBasicFunction('ASC', '取得字符串首字符的 ASCII 值', [
    _tsplBasicText,
  ], id: 'ASC( )'),
  _tsplBasicFunction(
    r'CHR$',
    '从 ASCII 值生成字符',
    [_tsplBasicNumber],
    id: r'CHR$( )',
    validate: (values) => _tsplBasicIntegerLiteral(values.single, 0, 255),
  ),
  _tsplBasicFunction(r'XOR$', '按字节对字符串执行异或', [
    _tsplBasicText,
    _tsplBasicExpression('异或掩码表达式', r'MASK$'),
  ], id: r'XOR$( )'),
  for (final (name, label) in const [
    ('EOF', '判断是否到达文件结尾'),
    ('LOC', '读取文件的当前偏移'),
  ])
    _tsplBasicFunction(
      name,
      label,
      [_tsplBasicHandle],
      id: '$name( )',
      device: true,
    ),
  _tsplBasicFunction(
    'LOF',
    '读取文件长度',
    [_tsplBasicExpression('文件名表达式', '"DATA.DAT"')],
    id: 'LOF( )',
    device: true,
  ),
  _tsplBasicFunction(
    r'FREAD$',
    '从文件读取指定字节数',
    [_tsplBasicHandle, _tsplBasicByteCount],
    id: r'FREAD$( )',
    device: true,
  ),
  for (final (name, label) in const [
    ('INP', '从串口读取一个字节的数值'),
    (r'INP$', '从串口读取一个字符'),
  ])
    _tsplBasicFunction(
      name,
      label,
      [
        _tsplSelect('串口号', const ['1']),
      ],
      id: '$name( )',
      device: true,
    ),
  _tsplBasicFunction('LOB', '读取通信缓冲区中的剩余字节数', [], id: 'LOB( )', device: true),
  _tsplBasicFunction(
    'GETKEY',
    '等待面板按键并读取键值',
    [],
    id: 'GETKEY( )',
    device: true,
  ),
  _tsplBasicFunction('INT', '截断数值的小数位', [_tsplBasicNumber], id: 'INT( )'),
  for (final (name, label) in const [
    (r'LEFT$', '从字符串左侧取字符'),
    (r'RIGHT$', '从字符串右侧取字符'),
  ])
    _tsplBasicFunction(name, label, [
      _tsplBasicText,
      _tsplBasicCount,
    ], id: '$name( )'),
  _tsplBasicFunction('LEN', '读取字符串长度', [_tsplBasicText], id: 'LEN( )'),
  _tsplBasicFunction(r'MID$', '读取字符串的指定区段', [
    _tsplBasicText,
    _tsplBasicPosition,
    _tsplBasicCount,
  ], id: r'MID$( )'),
  _tsplBasicFunction(r'STR$', '将数值转为字符串', [_tsplBasicNumber], id: r'STR$( )'),
  _tsplBasicFunction('STRCOMP', '比较两个字符串', [
    _tsplBasicText,
    _tsplBasicExpression('右侧表达式', r'OTHER$'),
    _tsplSelect('比较方式', const ['', '0', '1']),
  ], id: 'STRCOMP( )'),
  _tsplBasicFunction('INSTR', '查找字符串的位置', [
    _tsplBasicOptional('起始位置表达式'),
    _tsplBasicText,
    _tsplBasicNeedle,
  ], id: 'INSTR( )'),
  for (final (name, label) in const [
    (r'TRIM$', '删除字符串两端的指定字符'),
    (r'LTRIM$', '删除字符串左侧的指定字符'),
    (r'RTRIM$', '删除字符串右侧的指定字符'),
  ])
    _tsplBasicFunction(name, label, [
      _tsplBasicText,
      _tsplBasicOptional('要删除的字符表达式'),
    ], id: '$name( )'),
  _tsplBasicFunction('TEXTPIXEL', '计算打印文字的像素宽度', [
    _tsplBasicText,
    _tsplBasicExpression('字体表达式', '"3"'),
    _tsplBasicExpression('字号表达式', '3'),
  ], id: 'TEXTPIXEL( )'),
  _tsplBasicFunction('BARCODEPIXEL', '计算一维条码的像素宽度', [
    _tsplBasicText,
    _tsplBasicExpression('码制表达式', '"39"'),
    _tsplBasicExpression('窄条宽度表达式', '2'),
    _tsplBasicExpression('宽条宽度表达式', '6'),
  ], id: 'BARCODEPIXEL( )'),
  _tsplBasicFunction('VAL', '从字符串读取数值', [_tsplBasicText], id: 'VAL( )'),
  _tsplBasicFunction(r'NOW$', '读取打印机当前日期时间', [], id: r'NOW$( )', device: true),
  _tsplBasicFunction(r'FORMAT$', '将日期或数值格式化为字符串', [
    _tsplBasicExpression('值表达式', r'NOW$()'),
    _tsplBasicOptional('格式表达式'),
  ], id: r'FORMAT$( )'),
  _tsplBasicFunction('DATEADD', '增加日期或时间的指定单位', [
    _tsplBasicExpression('间隔单位表达式', '"yyyy"'),
    _tsplBasicExpression('间隔数量表达式', '1'),
    _tsplBasicExpression('起始日期表达式', 'NOW'),
  ]),
  _tsplBasicFunction('FSEARCH', '在打开的文件中查找字符串', [
    _tsplBasicHandle,
    _tsplBasicNeedle,
  ], device: true),
  _tsplBasicFunction('TOUCHPRESS', '读取屏幕区域的触摸状态', [
    _tsplBasicExpression('左边界表达式', '0'),
    _tsplBasicExpression('上边界表达式', '0'),
    _tsplBasicExpression('右边界表达式', '100'),
    _tsplBasicExpression('下边界表达式', '100'),
  ], device: true),
  _tsplBasicFunction('MULTIKEY', '读取键盘扫描码的按键状态', [
    _tsplBasicExpression('扫描码表达式', '28'),
  ], device: true),
  _tsplBasicFunction(
    r'RECORDSET$',
    '读取表格的指定单元格',
    [
      _tsplBasicExpression('表格名称表达式', '"DATA.CSV"'),
      _tsplBasicExpression('行号表达式', '1'),
      _tsplBasicExpression('列号或列名表达式', '"Name"'),
      _tsplBasicOptional('分隔符表达式'),
    ],
    id: r'RECORDSET$ ( )',
    device: true,
  ),
  _tsplBasicFunction(r'REPLACE$', '替换字符串中的子串', [
    _tsplBasicText,
    _tsplBasicNeedle,
    _tsplBasicExpression('替换值表达式', '"XYZ"'),
  ]),
  _tsplBasicFunction('GETSENSOR', '读取传感器电平或测量值', [
    _tsplBasicExpression('传感器名称表达式', '"GAP"'),
    _tsplBasicOptional('传感器强度表达式'),
  ], device: true),
  _tsplBasicFunction(r'GETSETTING$', '读取设备配置或信息', [
    _tsplBasicExpression('应用名称表达式', '"SYSTEM"'),
    _tsplBasicExpression('配置节表达式', '"INFORMATION"'),
    _tsplBasicExpression('键名称表达式', '"DPI"'),
    _tsplBasicOptional('默认值表达式'),
  ], device: true),
];
