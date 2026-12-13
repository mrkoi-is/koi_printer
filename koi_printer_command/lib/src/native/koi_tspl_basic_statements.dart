part of 'koi_native_commands.dart';

final KoiNativeArgument _tsplBasicLabel = _tsplBasicVariable(
  '程序标签（最多 8 字符）',
  'START',
);
final _tsplBasicLabelName = RegExp(r'^[A-Za-z0-9_]{1,8}$');
final KoiNativeArgument _tsplBasicCondition = _tsplBasicExpression(
  '条件表达式',
  'I<10',
);
final KoiNativeArgument _tsplBasicOpenFilename = _tsplQuoted(
  '设备端文件名',
  'DATA.DAT',
);
const _tsplBasicVolume = KoiNativeArgument._choice('存储位置（默认 DRAM）', [
  '',
  'F',
  'E',
], '');
const _tsplBasicPunctuation = KoiNativeArgument._choice('参数分隔符', [
  ',',
  ';',
], ',');

final _tsplBasicStatements = <KoiNativeCommand>[
  _tsplSetup(
    '<assignment>',
    '为 BASIC 变量赋值',
    device: false,
    arguments: [
      _tsplBasicVariable('变量名', 'I'),
      _tsplBasicExpression('值表达式', '0'),
    ],
    encode: (values) {
      final variable = values[0];
      final source = values[1];
      _checkTsplBasicVariable(variable);
      return _tsplBasicLine('$variable=${_tsplBasicOperand(source)}');
    },
  ),
  for (final (id, label) in const [
    ('END', '结束 BASIC 程序'),
    ('NEXT', '结束 FOR 循环体'),
    ('EXITFOR', '退出当前 FOR 循环'),
    ('WEND', '结束 WHILE 循环体'),
    ('DO', '开始后置条件循环或无条件循环'),
    ('LOOP', '结束前置条件循环或无条件循环'),
    ('EXITDO', '退出当前 DO 循环'),
    ('ELSE', '开始条件语句的备用分支'),
    ('ENDIF', '结束多行条件语句'),
    ('END IF', '结束多行条件语句'),
    ('RETURN', '从子程序返回'),
  ])
    _tsplSetup(id, label, device: false),
  _tsplSetup(
    'FOR',
    '开始计数循环',
    device: false,
    arguments: [
      _tsplBasicVariable('循环变量（最多 8 字符）', 'I'),
      _tsplBasicExpression('起始值表达式', '1'),
      _tsplBasicExpression('终止值表达式', '10'),
      _tsplBasicOptional('步长表达式'),
    ],
    encode: (values) {
      final variable = values[0];
      final initial = values[1];
      final limit = values[2];
      final step = values[3];
      _checkTsplBasicVariable(variable, string: false);
      if (variable.length > 8 || num.tryParse(step) == 0) {
        throw const FormatException('循环变量最多 8 字符，循环步长不能为零');
      }
      final suffix = step.trim().isEmpty
          ? ''
          : ' STEP ${_tsplBasicOperand(step)}';
      final from = _tsplBasicOperand(initial);
      final to = _tsplBasicOperand(limit);
      return _tsplBasicLine('FOR $variable=$from TO $to$suffix');
    },
  ),
  for (final (id, label) in const [
    ('WHILE', '条件为真时开始循环'),
    ('DO WHILE', '进入循环前判断是否为真'),
    ('DO UNTIL', '进入循环前判断终止条件'),
    ('LOOP WHILE', '循环体后判断是否继续'),
    ('LOOP UNTIL', '循环体后判断终止条件'),
  ])
    _tsplSetup(
      id,
      label,
      device: false,
      arguments: [_tsplBasicCondition],
      encode: (values) =>
          _tsplBasicLine('$id ${_tsplBasicOperand(values.single)}'),
    ),
  _tsplSetup(
    'IF',
    '开始条件分支或执行单行条件语句',
    device: false,
    arguments: [
      _tsplBasicCondition,
      _tsplBasicOptional('THEN 同行语句'),
      _tsplBasicOptional('ELSE 同行语句'),
    ],
    encode: _encodeTsplBasicIf,
  ),
  _tsplSetup(
    'ELSEIF',
    '在另一条件成立时进入分支',
    device: false,
    arguments: [_tsplBasicCondition],
    encode: (values) =>
        _tsplBasicLine('ELSEIF ${_tsplBasicOperand(values.single)} THEN'),
  ),
  for (final (id, label, prefix) in const [
    (':LABEL', '定义程序标签', ':'),
    ('GOTO', '跳到程序标签', 'GOTO '),
    ('GOSUB', '调用指定标签处的子程序', 'GOSUB '),
  ])
    _tsplSetup(
      id,
      label,
      device: false,
      arguments: [_tsplBasicLabel],
      encode: (values) {
        final target = values.single;
        if (!_tsplBasicLabelName.hasMatch(target)) {
          throw const FormatException('程序标签须为 1–8 个字母、数字或下划线');
        }
        return _tsplBasicLine('$prefix$target');
      },
    ),
  _tsplSetup(
    'REM',
    '加入 BASIC 注释',
    device: false,
    arguments: [_tsplBasicExpression('注释', 'Program comment')],
  ),
  for (final expression in const [false, true])
    _tsplSetup(
      expression ? 'OPEN <expression>' : 'OPEN',
      '以指定句柄打开设备端文件',
      arguments: [
        _tsplBasicVolume,
        if (expression)
          _tsplBasicExpression('文件名表达式', r'FILE$')
        else
          _tsplBasicOpenFilename,
        _tsplBasicHandle,
      ],
      encode: (values) {
        final location = values[0];
        final name = values[1];
        final handle = values[2];
        if (!expression) _tsplCheckFilename(name, _tsplFilename);
        final source = expression
            ? _tsplBasicOperand(name)
            : _quoteTsplBasic(name);
        final prefix = location.isEmpty ? '' : '$location,';
        return _tsplBasicLine('OPEN $prefix$source,$handle');
      },
    ),
  _tsplSetup('CLOSE', '关闭设备端文件的指定句柄', arguments: [_tsplBasicHandle]),
  _tsplSetup(
    'SEEK',
    '设置设备端文件的当前位置',
    arguments: [_tsplBasicHandle, _tsplBasicExpression('偏移量表达式', '0')],
    encode: (values) =>
        _tsplBasicLine('SEEK ${values[0]},${_tsplBasicOperand(values[1])}'),
  ),
  for (final (id, label, read) in const [
    ('READ', '按字段从文件读取变量', true),
    ('WRITE', '按字段写入文件', false),
    ('GET', '从文件读取字符或 ASCII 值', true),
    ('PUT', '向文件写入字符或 ASCII 值', false),
  ])
    _tsplSetup(
      id,
      label,
      arguments: [
        _tsplBasicHandle,
        _tsplBasicExpression(
          read ? '结果变量（用逗号分隔）' : '值表达式（用逗号分隔）',
          read ? r'ITEM$,N' : '"A",49',
        ),
      ],
      encode: (values) {
        final operands = _splitTsplBasicExpressions(values[1], allowList: true);
        if (read) operands.forEach(_checkTsplBasicVariable);
        return _tsplBasicLine('$id ${values[0]},${operands.join(',')}');
      },
    ),
  _tsplSetup(
    'COPY',
    '复制设备端文件',
    arguments: [
      _tsplSelect('源存储位置（默认 DRAM）', const ['', 'F', 'E', 'U']),
      _tsplQuoted('源文件', 'DATA.DAT'),
      _tsplSelect('目标存储位置（默认 DRAM）', const ['', 'F'], 'F'),
      _tsplQuoted('目标文件', 'BACKUP.DAT'),
    ],
    encode: (values) {
      final source = values[0];
      final original = values[1];
      final target = values[2];
      final copy = values[3];
      _tsplCheckFilename(original, _tsplFilename);
      _tsplCheckFilename(copy, _tsplFilename);
      final arguments = [
        if (source.isNotEmpty) source,
        _quoteTsplBasic(original),
        if (target.isNotEmpty) target,
        _quoteTsplBasic(copy),
      ];
      return _tsplBasicLine('COPY ${arguments.join(',')}');
    },
  ),
  _tsplSetup('BEEP', '触发打印机蜂鸣'),
  _tsplSetup(
    'SET FILTER ON/OFF',
    '配置输入起止字符过滤',
    wire: 'SET FILTER',
    arguments: [_tsplOnOff],
  ),
  for (final (verb, label) in const [
    ('PREINPUT', '设置键盘输入起始标记'),
    ('POSTINPUT', '设置键盘输入结束标记'),
  ]) ...[
    _tsplSetup(
      verb,
      label,
      arguments: [_tsplBasicExpression('字符串表达式', '"<"')],
      encode: (values) =>
          _tsplBasicLine('$verb ${_tsplBasicOperand(values.single)}'),
    ),
    _tsplSetup(
      '$verb <character>',
      label,
      arguments: [_tsplInteger('标记字节', 1, 255, 2)],
      encode: (values) => _tsplBasicLine('$verb CHR\$(${values.single})'),
    ),
  ],
  _tsplSetup(
    'INPUT',
    '从便携键盘读取数据',
    arguments: [
      _tsplQuoted('屏幕提示（可省略，最多 20 字符）', 'Code: ', 20),
      _tsplInteger('最多输入字符数（0 为省略）', 0, 255, 0),
      _tsplBasicPunctuation,
      _tsplBasicVariable('结果变量', r'CODE$'),
    ],
    encode: (values) {
      final prompt = values[0];
      final limit = values[1];
      final separator = values[2];
      final variable = values[3];
      _checkTsplBasicVariable(variable);
      final fields = [
        if (prompt.isNotEmpty || limit != '0') _quoteTsplBasic(prompt),
        if (limit != '0') limit,
        variable,
      ];
      return _tsplBasicLine('INPUT ${fields.join(separator)}');
    },
  ),
  for (final port in const [false, true]) _tsplBasicOut(port: port),
  _tsplSetup(
    '~#',
    '向 KP-200 键盘发送 LCD 提示',
    arguments: [
      _tsplQuoted('提示', 'KP-200', 20),
      _tsplSelect('显示行（可省略）', const ['', '@0', '@1']),
    ],
    encode: (values) {
      final prompt = values[0];
      final row = values[1];
      if (prompt.contains('~&') || prompt.contains('~#')) {
        throw const FormatException('提示不能包含键盘报文的起止标记');
      }
      return _tsplBasicLine('OUT ${_quoteTsplBasic('~#$prompt~&$row')}');
    },
  ),
  _tsplBasicMenu(),
  _tsplBasicMenu(literal: true),
  ..._tsplBasicReadAttributes,
];

Uint8List _encodeTsplBasicIf(List<String> values) {
  final condition = values[0];
  final then = values[1];
  final otherwise = values[2];
  final source = 'IF ${_tsplBasicOperand(condition)} THEN';
  if (then.trim().isEmpty) {
    if (otherwise.trim().isNotEmpty) {
      throw const FormatException('同行 ELSE 需要同行 THEN 指令');
    }
    return _tsplBasicLine(source);
  }
  final first = _splitTsplBasicExpressions(then, inlineStatement: true).single;
  final second = otherwise.trim().isEmpty
      ? ''
      : _splitTsplBasicExpressions(otherwise, inlineStatement: true).single;
  final tail = second.isEmpty ? '' : ' ELSE $second';
  final line = '$source $first$tail';
  if (line.length >= 255) throw const FormatException('单行条件语句须少于 255 字符');
  return _tsplBasicLine(line);
}

KoiNativeCommand _tsplBasicOut({required bool port}) {
  final name = port ? 'OUT' : 'OUTR';
  return _tsplSetup(
    name,
    port ? '向指定接口输出数据' : '向 RS-232 接口输出数据',
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
    arguments: [
      if (port) _tsplSelect('返回端口（可省略）', const ['', 'COM', 'USB', 'NET']),
      _tsplBasicExpression('输出表达式或提示', '"Message"'),
      _tsplBasicPunctuation,
      _tsplBasicOptional('第二个输出表达式'),
    ],
    encode: (values) {
      final start = port ? 1 : 0;
      final first = values[start];
      final separator = values[start + 1];
      final second = values[start + 2];
      final target = port && values.first.isNotEmpty ? '${values.first} ' : '';
      final suffix = second.trim().isEmpty
          ? ''
          : '$separator${_tsplBasicOperand(second)}';
      return _tsplBasicLine('$name $target${_tsplBasicOperand(first)}$suffix');
    },
  );
}

KoiNativeCommand _tsplBasicMenu({bool literal = false}) => _tsplSetup(
  literal ? 'MENU <items>' : 'MENU',
  '在液晶屏显示 BASIC 菜单并保存选择',
  arguments: [
    _tsplBasicExpression('标题表达式', '"Settings"'),
    if (literal)
      const KoiNativeArgument._lines(
        '菜单选项（每行一项）',
        'Speed\nDensity',
      )
    else
      _tsplBasicExpression('选项列表表达式', r'ITEMS$'),
    _tsplBasicVariable('选择结果变量', r'OPTION$'),
  ],
  encode: (values) {
    final title = values[0];
    final items = values[1];
    final result = values[2];
    _checkTsplBasicVariable(result);
    final options = literal
        ? items.split('\n').map(_quoteTsplBasic).join(r'+CHR$(13)+CHR$(10)+')
        : _tsplBasicOperand(items);
    if (literal && items.trim().isEmpty) throw const FormatException('请输入菜单选项');
    return _tsplBasicLine('MENU ${_tsplBasicOperand(title)},$options,$result');
  },
);

KoiNativeCommand _tsplBasicRead(String attribute, {String? id}) => _tsplSetup(
  id ?? attribute,
  '将 $attribute 的设备值赋给 BASIC 变量',
  arguments: [
    _tsplBasicVariable(
      '结果变量',
      attribute.startsWith('@') || attribute.endsWith(r'$')
          ? r'RESULT$'
          : 'RESULT',
    ),
  ],
  encode: (values) {
    _checkTsplBasicVariable(
      values.single,
      string: attribute.startsWith('@') || attribute.endsWith(r'$'),
    );
    return _tsplBasicLine('${values.single}=$attribute');
  },
);

final _tsplBasicReadAttributes = <KoiNativeCommand>[
  for (final attribute in const [
    'NOW',
    'WEEK',
    '@DAY',
    r'_MODEL$',
    r'_SERIAL$',
    r'_VERSION$',
    'PEEL',
  ])
    _tsplBasicRead(attribute),
  for (final attribute in const [
    'YEAR',
    'MONTH',
    'DATE',
    'HOUR',
    'MINUTE',
    'SECOND',
    'LABEL',
  ])
    _tsplBasicRead(attribute, id: '$attribute <read>'),
  _tsplSetup(
    'LABEL <read string>',
    '将已打印标签计数读入字符串变量',
    arguments: [_tsplBasicVariable('结果变量', r'RESULT$')],
    encode: (values) {
      _checkTsplBasicVariable(values.single, string: true);
      return _tsplBasicLine('${values.single}=STR\$(LABEL)');
    },
  ),
  for (final attribute in const [
    '@YEAR',
    '@MONTH',
    '@DATE',
    '@HOUR',
    '@MINUTE',
    '@SECOND',
  ])
    _tsplBasicRead(attribute, id: '$attribute <read>'),
  for (var pin = 1; pin <= 4; pin++) _tsplBasicRead('GPI$pin'),
  for (var key = 1; key <= 6; key++) _tsplBasicRead('KEY$key'),
];
