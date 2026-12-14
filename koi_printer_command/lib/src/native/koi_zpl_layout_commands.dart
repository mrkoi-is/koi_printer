part of 'koi_native_commands.dart';

const _zplHeight = KoiNativeArgument._optionalInteger('高度（点）', 0, 32000, '30');
const _zplWidth = KoiNativeArgument._optionalInteger('宽度（点）', 0, 32000, '30');
const _zplInk = KoiNativeArgument._choice('颜色', ['B', 'W', ''], 'B');
const _zplAlign = KoiNativeArgument._choice('对齐', ['0', '1', '2', ''], '0');
const _zplFieldX = KoiNativeArgument._zplLength('X', 0, 32000, '0');
const _zplFieldY = KoiNativeArgument._zplLength('Y', 0, 32000, '0');
const _zplUnits = KoiNativeArgument._choice(
  '单位',
  ['D', 'I', 'M', 'd', 'i', 'm', ''],
  'D',
  _ArgumentWire.zplUnit,
);
const _zplBit = ['0', '1'];
const _zplLabelNumber = KoiNativeArgument._integer('字段编号', 0, 9999, '1');

final List<String> _zplFonts = [
  for (var n = 0; n <= 9; n++) '$n',
  ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''),
];
final _zplObjectName = RegExp(
  r'^(?:[REBA]:)?[A-Za-z0-9_]{1,16}\.[A-Za-z0-9]{1,3}$',
);
final _zplObjectPattern = RegExp(
  r'^(?:[REBA]:)?[A-Za-z0-9_*]{1,16}\.[A-Za-z0-9*]{1,3}$',
);
final _zplDirectoryPattern = RegExp(
  r'^(?:[REBAZ]:)?[A-Za-z0-9_*?]{0,8}(?:\.[A-Za-z0-9*?]{1,3})?$',
);
final _zplDeletePattern = RegExp(
  r'^(?:[REBA]:)?[A-Za-z0-9_*]{0,8}(?:\.[A-Za-z0-9*]{1,3})?$',
);
final _zplSelectorSyntax = RegExp(r'^[0-9]{1,5}$');
final _zplSerializationMask = RegExp(r'^[DdHhOoAaNn%]+$');

KoiNativeArgument _zplSelect(
  String label,
  List<String> values, [
  String? example,
]) => KoiNativeArgument._choice(label, values, example ?? values.first);

KoiNativeArgument _zplInteger(String label, int min, int max, int example) =>
    KoiNativeArgument._integer(label, min, max, example.toString());

// An empty choice preserves a printer default, which can differ by model
// or depend on the previous command in the active ZPL session.
KoiNativeArgument _zplOptionalSelect(
  String label,
  List<String> values, [
  String? example,
]) => _zplSelect(label, [...values, ''], example);

KoiNativeArgument _zplOptionalInteger(
  String label,
  int min,
  int max,
  int example,
) => KoiNativeArgument._optionalInteger(label, min, max, example.toString());

KoiNativeArgument _zplObject(String example) =>
    KoiNativeArgument._text('存储设备、文件名和扩展名', example, _ArgumentWire.text, 22);

KoiNativeCommand _zplForm(
  String id,
  String label, {
  String? wire,
  String separator = ',',
  List<KoiNativeArgument> arguments = const [],
  bool device = false,
  _ReplyBuilder? reply,
  bool Function(List<String>)? expectsReplyWhen,
  bool changesMeasurement = false,
  bool allowTrailingExample = false,
  void Function(List<String>)? validate,
  Uint8List Function(List<String>, KoiZplSyntax)? encode,
}) => KoiNativeCommand._(
  KoiCommandProtocol.zpl,
  id,
  label,
  arguments,
  ascii.encode(wire ?? id),
  separator: separator,
  deviceOperation: device,
  reply: reply,
  expectsReplyWhen: expectsReplyWhen,
  zplChangesMeasurement: changesMeasurement,
  validateValues: validate,
  encodeZplValues: encode,
  allowTrailingExample: allowTrailingExample,
);

void _validateZplObject(
  String value, {
  List<String> extensions = const [],
  bool wildcard = false,
  int maxName = 8,
}) {
  final syntax = wildcard ? _zplObjectPattern : _zplObjectName;
  final name = value.split(':').last.split('.').first;
  if (!syntax.hasMatch(value) || name.length > maxName) {
    throw FormatException('ZPL 对象名须在 1–$maxName 个字符内并包含扩展名');
  }
  final ext = value.split('.').last.toUpperCase();
  if (extensions.isNotEmpty && !extensions.contains(ext)) {
    final accepted = extensions.join('、');
    throw FormatException('扩展名须在 $accepted 中选择');
  }
}

List<String> _zplNumericPairs(String text, {required int max}) {
  final items = text.split(',').map((argument) => argument.trim()).toList();
  if (items.length.isOdd || items.length > max * 2) {
    throw FormatException('输入至少一组、最多 $max 组逗号分隔的参数对');
  }
  return items;
}

bool _zplBetween(String value, int max) =>
    _zplSelectorSyntax.hasMatch(value) && int.parse(value) <= max;

Uint8List _encodeZplPositions(List<String> values, KoiZplSyntax syntax) {
  final positions = _zplNumericPairs(values.single, max: 60);
  if (!positions.every((value) => value == 'e' || _zplBetween(value, 32000))) {
    throw const FormatException('原点坐标须在 0–32000 内，e 表示跳过该条码');
  }
  final fields = syntax._parameters(positions);
  return Uint8List.fromList(ascii.encode('${syntax._format}FM$fields'));
}

Uint8List _encodeZplCodepageRemap(List<String> values, KoiZplSyntax syntax) {
  final pairs = _zplNumericPairs(values[1], max: 256);
  if (!pairs.every((value) => _zplBetween(value, 255))) {
    throw const FormatException('每个字符映射编号须在 0–255 内');
  }
  final body = syntax._parameters([values[0], ...pairs]);
  return Uint8List.fromList(ascii.encode('${syntax._format}CI$body'));
}

void _validateZplClock(List<String> values) {
  final month = int.tryParse(values[0]);
  final day = int.tryParse(values[1]);
  if (month == null || day == null) return;
  // An omitted year belongs to the printer clock, so allow February 29.
  final year = int.tryParse(values[2]) ?? 2000;
  if (DateTime.utc(year, month, day).month != month) {
    throw const FormatException('日期无效');
  }
}

final _zplLayoutCommands = <KoiNativeCommand>[
  _zplForm(
    '^SF',
    '按掩码递增字段序列号',
    arguments: const [
      KoiNativeArgument._text('序列掩码', 'AAdd%d', _ArgumentWire.text, 3072),
      KoiNativeArgument._text(
        '增量（留空按默认值 1）',
        '1%1',
        _ArgumentWire.zplOptionalText,
        3072,
      ),
    ],
    validate: (values) {
      if (!_zplSerializationMask.hasMatch(values[0]) ||
          values[0].length + values[1].length > 3072) {
        throw const FormatException('掩码可用 D、H、O、A、N 和 %，两项合计最多 3072 字节');
      }
    },
  ),
  _zplForm(
    '^SL',
    '设置实时时钟的取时方式或允许误差',
    arguments: [
      const KoiNativeArgument._text(
        '取时方式（S、T 或 0–999 秒）',
        'S',
        _ArgumentWire.zplOptionalText,
        3,
      ),
      _zplOptionalSelect('打印语言编号', [
        for (var index = 1; index <= 18; index++) '$index',
      ]),
    ],
    validate: (values) {
      if (!const ['', 'S', 'T'].contains(values[0]) &&
          !_zplBetween(values[0], 999)) {
        throw const FormatException('取时方式须为 S、T 或 0–999 秒');
      }
    },
  ),
  _zplForm(
    '^SP',
    '从指定点行开始分段打印',
    arguments: [_zplInteger('起始点行', 0, 32000, 500)],
  ),
  _zplForm(
    '^A',
    '设置当前字段的字体',
    arguments: [
      _zplSelect('字体编号', _zplFonts),
      _zplOrientation,
      _zplHeight,
      _zplWidth,
    ],
    encode: (values, syntax) {
      final id = values[0];
      final rotation = values[1];
      final height = values[2];
      final width = values[3];
      final fields = syntax._parameters([
        '$id$rotation',
        height,
        width,
      ], trimTrailingEmpty: true);
      return Uint8List.fromList(ascii.encode('${syntax._format}A$fields'));
    },
  ),
  _zplForm(
    '^A@',
    '按文件名选择字体',
    arguments: [
      _zplOrientation,
      _zplHeight,
      _zplWidth,
      const KoiNativeArgument._text(
        '字体文件（留空沿用前一字体）',
        'E:FONT.TTF',
        _ArgumentWire.zplOptionalText,
        22,
      ),
    ],
    validate: (values) {
      if (values.last.isNotEmpty) _validateZplObject(values.last);
    },
  ),
  _zplForm(
    '^CF',
    '设置默认字体和字形尺寸',
    arguments: [
      _zplSelect('字体编号', _zplFonts),
      _zplHeight,
      _zplWidth,
    ],
  ),
  _zplForm(
    '^CW',
    '为存储字体分配一个字体编号',
    device: true,
    arguments: [
      _zplSelect('字体编号', _zplFonts),
      _zplObject('E:FONT.TTF'),
    ],
    validate: (values) => _validateZplObject(values.last),
  ),
  _zplForm(
    '^CI',
    '选择字符集或 Unicode 编码',
    arguments: [
      _zplSelect('字符集编号', [
        for (var n = 0; n <= 17; n++) '$n',
        '24',
        for (var n = 26; n <= 31; n++) '$n',
        '33',
        '34',
        '35',
        '36',
      ], '28'),
    ],
  ),
  _zplForm(
    '^CI <remap>',
    '选择字符集并重映射字符',
    arguments: [
      _zplInteger('字符集编号', 0, 13, 13),
      const KoiNativeArgument._text(
        '来源和目标编号对',
        '36,163',
        _ArgumentWire.text,
        2047,
      ),
    ],
    encode: _encodeZplCodepageRemap,
  ),
  _zplForm(
    '^CV',
    '启用或关闭条码数据校验',
    arguments: [
      _zplSelect('校验', _zplYesNo),
    ],
  ),
  _zplForm(
    '^FB',
    '设置自动换行的字段块',
    arguments: [
      _zplOptionalInteger('行宽（点）', 0, 32000, 320),
      _zplOptionalInteger('最大行数', 1, 9999, 2),
      _zplOptionalInteger('行距增量（点）', -9999, 9999, 0),
      _zplOptionalSelect('对齐', ['L', 'C', 'R', 'J']),
      _zplOptionalInteger('第二行起的缩进（点）', 0, 9999, 0),
    ],
  ),
  _zplForm(
    '^FC',
    '设置字段中的实时时钟指示符',
    arguments: const [
      KoiNativeArgument._text('主时钟指示符', '%', _ArgumentWire.zplOptionalText, 1),
      KoiNativeArgument._text('副时钟指示符', '#', _ArgumentWire.zplOptionalText, 1),
      KoiNativeArgument._text('第三时钟指示符', '&', _ArgumentWire.zplOptionalText, 1),
    ],
    validate: (values) {
      final primary = values[0];
      final secondary = values[1];
      final third = values[2];
      final effectivePrimary = primary.isEmpty ? '%' : primary;
      final active = [
        effectivePrimary,
        if (secondary.isNotEmpty) secondary,
        if (third.isNotEmpty) third,
      ];
      if (active.toSet().length != active.length) {
        throw const FormatException('三个时钟指示符须各不相同');
      }
    },
    encode: (values, syntax) {
      final markers = syntax._parameters(values, trimTrailingEmpty: true);
      return Uint8List.fromList(ascii.encode('${syntax._format}FC$markers'));
    },
  ),
  for (final (id, label, defaultValue) in const [
    ('^FE', '设置字段引用和拼接指示符', '#'),
    ('^FH', '设置字段十六进制指示符', '_'),
  ])
    _zplForm(
      id,
      label,
      separator: '',
      arguments: [
        KoiNativeArgument._text(
          '指示符',
          defaultValue,
          _ArgumentWire.zplOptionalText,
          1,
        ),
      ],
    ),
  _zplForm(
    '^FM',
    '设置关联条码的多个原点',
    arguments: const [
      KoiNativeArgument._text(
        'X,Y 坐标对',
        '10,10,100,30',
        _ArgumentWire.text,
        1000,
      ),
    ],
    encode: _encodeZplPositions,
  ),
  _zplForm(
    '^FL',
    '链接或取消链接两个字体文件',
    device: true,
    arguments: [
      _zplObject('E:EXT.TTF'),
      _zplObject('E:BASE.TTF'),
      _zplSelect('链接开关', _zplBit, '1'),
    ],
    validate: (values) {
      _validateZplObject(values[0]);
      _validateZplObject(values[1]);
    },
  ),
  _zplForm('^FN', '为字段编号', arguments: [_zplLabelNumber]),
  _zplForm(
    '^FN <prompt>',
    '为字段编号并设置面板提示',
    wire: '^FN',
    separator: '',
    arguments: [
      _zplLabelNumber,
      const KoiNativeArgument._text(
        '面板提示文字',
        'ITEM NAME',
        _ArgumentWire.quoted,
        255,
      ),
    ],
    validate: (values) {
      if (!RegExp(r'^[A-Za-z0-9 ]*$').hasMatch(values.last)) {
        throw const FormatException('字段提示须为字母、数字或空格');
      }
    },
  ),
  _zplForm(
    '^FP',
    '设置字段的书写方向和字距',
    arguments: [
      _zplOptionalSelect('书写方向', ['H', 'V', 'R']),
      _zplOptionalInteger('额外字距（点）', 0, 9999, 0),
    ],
  ),
  _zplForm(
    '^FO <align>',
    '设置字段原点及对齐方式',
    wire: '^FO',
    arguments: [
      _zplFieldX,
      _zplFieldY,
      _zplAlign,
    ],
  ),
  _zplForm(
    '^FT',
    '设置排版基线原点',
    arguments: [_zplFieldX, _zplFieldY],
  ),
  _zplForm(
    '^FT <align>',
    '设置排版基线原点及对齐方式',
    wire: '^FT',
    arguments: [
      _zplFieldX,
      _zplFieldY,
      _zplAlign,
    ],
  ),
  _zplForm('^FT <inline>', '使用前一字段后的排版位置', wire: '^FT'),
  _zplForm(
    '^FV',
    '写入每张标签后清除的变量字段数据',
    wire: '^FH_^FV',
    arguments: const [
      KoiNativeArgument._text('字段数据', 'SAMPLE', _ArgumentWire.zplField, 3072),
    ],
  ),
  _zplForm(
    '^FD <hex>',
    '按字节写入字段数据',
    arguments: const [
      KoiNativeArgument._hex('字段字节', 'e4 b8 ad', (min: 0, max: 3072)),
    ],
    encode: (values, syntax) {
      final data = _decodeHex(values.single);
      final encodedBytes = syntax._fieldHex(data);
      final field = '${syntax._enableFieldHex}${syntax._format}FD$encodedBytes';
      return Uint8List.fromList(ascii.encode(field));
    },
  ),
  _zplForm(
    '^GB',
    '绘制矩形或直线',
    arguments: const [
      KoiNativeArgument._zplLength('宽度（0 为竖线）', 0, 32000, '100'),
      KoiNativeArgument._zplLength('高度（0 为横线）', 0, 32000, '30'),
      KoiNativeArgument._zplLength('线条厚度', 1, 32000, '2'),
      KoiNativeArgument._choice('颜色', ['B', 'W', ''], 'B'),
      KoiNativeArgument._optionalInteger('圆角程度', 0, 8, '0'),
    ],
    validate: (values) {
      final thickness = num.tryParse(values[2]);
      if (thickness == null) return;
      final width = num.tryParse(values[0]);
      final height = num.tryParse(values[1]);
      if ((width != null && width > 0 && width < thickness) ||
          (height != null && height > 0 && height < thickness)) {
        throw const FormatException('边框厚度须小于或等于宽度与高度');
      }
    },
  ),
  _zplForm(
    '^GC',
    '绘制圆',
    arguments: [
      _zplOptionalInteger('直径（点）', 3, 4095, 24),
      _zplOptionalInteger('线条厚度（点）', 1, 4095, 2),
      _zplInk,
    ],
  ),
  _zplForm(
    '^GD',
    '绘制对角线',
    arguments: [
      _zplOptionalInteger('外接框宽度（点）', 3, 32000, 100),
      _zplOptionalInteger('外接框高度（点）', 3, 32000, 30),
      _zplOptionalInteger('线条厚度（点）', 1, 32000, 2),
      _zplInk,
      _zplOptionalSelect('倾斜方向', ['R', '/', 'L', r'\']),
    ],
  ),
  _zplForm(
    '^GE',
    '绘制椭圆',
    arguments: [
      _zplOptionalInteger('宽度（点）', 3, 4095, 48),
      _zplOptionalInteger('高度（点）', 3, 4095, 24),
      _zplOptionalInteger('线条厚度（点）', 1, 4095, 2),
      _zplInk,
    ],
  ),
  _zplForm(
    '^GS',
    '设定图形符号方向和尺寸',
    arguments: const [
      KoiNativeArgument._choice('方向（顺时针 N/R/I/B）', [
        'N',
        'R',
        'I',
        'B',
        '',
      ], 'N'),
      KoiNativeArgument._zplLength('高度', 0, 32000, '30'),
      KoiNativeArgument._zplLength('宽度', 0, 32000, '30'),
    ],
  ),
  _zplForm(
    '^TB',
    '设置宽度和高度固定的文字块',
    arguments: [
      _zplOrientation,
      _zplOptionalInteger('宽度（点）', 1, 32000, 320),
      _zplOptionalInteger('高度（点）', 1, 32000, 100),
    ],
  ),
  _zplForm(
    '^MU',
    '切换布局的测量单位',
    changesMeasurement: true,
    arguments: [_zplUnits],
  ),
  _zplForm(
    '^MU <dpi>',
    '在设备原生分辨率上缩放低分辨率格式',
    wire: '^MU',
    changesMeasurement: true,
    arguments: [
      _zplUnits,
      _zplSelect('格式 DPI', ['150', '200', '300', '600']),
      _zplSelect('目标 DPI', ['300', '150', '200', '600']),
    ],
    validate: (values) {
      final format = int.parse(values[1]);
      final target = int.parse(values[2]);
      if (target != format && (target < 300 || target % format != 0)) {
        throw const FormatException('目标 DPI 须是格式 DPI 的文档支持整数倍');
      }
    },
  ),
  _zplForm(
    '^PA',
    '设置双向文字、字形整形和 OpenType',
    arguments: [
      _zplOptionalSelect('字体默认字形', _zplBit),
      _zplOptionalSelect('双向布局', _zplBit),
      _zplOptionalSelect('字符整形', _zplBit),
      _zplOptionalSelect('OpenType 布局', _zplBit),
    ],
  ),
  _zplForm(
    '^SN',
    '设置可递增或递减的序列字段',
    arguments: [
      const KoiNativeArgument._text(
        '初始序列内容',
        'ITEM0001',
        _ArgumentWire.zplField,
        3072,
      ),
      _zplOptionalInteger('增量', -999999999999, 999999999999, 1),
      _zplOptionalSelect('保留前导零', _zplYesNo),
    ],
    wire: '^FH_^SN',
    validate: (values) {
      final parts = RegExp('[0-9]+').allMatches(values[0]);
      if (parts.isEmpty ||
          parts.last[0]!.length > 12 ||
          values[0].contains(',')) {
        throw const FormatException('序列须包含 1–12 位可递增数字，且不能包含参数分隔符');
      }
    },
  ),
  _zplForm(
    '^SO',
    '设置实时时钟的附加时间偏移',
    device: true,
    arguments: [
      _zplSelect('时钟编号', ['2', '3']),
      for (final field in const ['月', '日', '年', '小时', '分钟', '秒'])
        _zplOptionalInteger('$field 偏移', -32000, 32000, 0),
    ],
  ),
  _zplForm(
    '^ST',
    '设置设备实时时钟',
    device: true,
    arguments: [
      _zplOptionalInteger('月', 1, 12, 1),
      _zplOptionalInteger('日', 1, 31, 1),
      _zplOptionalInteger('年', 1998, 2097, 2026),
      _zplOptionalInteger('时', 0, 23, 12),
      _zplOptionalInteger('分', 0, 59, 0),
      _zplOptionalInteger('秒', 0, 59, 0),
      _zplOptionalSelect('时制', ['M', 'A', 'P']),
    ],
    validate: _validateZplClock,
    encode: (values, syntax) {
      final fields = syntax._parameters([
        for (final (index, value) in values.indexed)
          if (value.isNotEmpty && index != 2 && index < 6)
            value.padLeft(2, '0')
          else
            value,
      ], trimTrailingEmpty: true);
      return Uint8List.fromList(ascii.encode('${syntax._format}ST$fields'));
    },
  ),
  _zplForm(
    '^XS',
    '设置动态长度和阈值校准',
    device: true,
    arguments: [
      _zplOptionalSelect('动态长度', _zplYesNo, 'Y'),
      _zplOptionalSelect('动态阈值', _zplYesNo, 'Y'),
    ],
  ),
  for (final (id, label, suffix, device, reply, maxName) in const [
    ('^DF', '保存后续格式到存储器', 'ZPL', true, false, 16),
    ('^HF', '读取已存标签格式', 'ZPL', true, true, 8),
    ('^XF', '调用已存标签格式', 'ZPL', false, false, 8),
    ('^HG', '向主机返回存储的图像', 'GRF', true, true, 8),
    ('^IL', '在标签上加载已保存的图像', 'GRF', false, false, 8),
    ('^IM', '将图像移至当前标签位置', 'GRF', false, false, 8),
    ('^SE', '选择存储的字符编码表', 'DAT', false, false, 8),
  ])
    _zplForm(
      id,
      label,
      device: device,
      reply: reply ? _fixedReply(KoiNativeReplyFormat.responseWindow) : null,
      arguments: [_zplObject('R:ITEM.$suffix')],
      validate: (values) => _validateZplObject(
        values.single,
        maxName: maxName,
        extensions: [suffix, if (id == '^IL' || id == '^IM') 'PNG'],
      ),
    ),
  _zplForm(
    '^HY',
    '上传图像到主机',
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
    arguments: [_zplObject('R:IMAGE.GRF')],
    validate: (values) =>
        _validateZplObject(values.single, extensions: ['GRF', 'PNG']),
  ),
  _zplForm(
    '^IS',
    '将当前标签保存为图像',
    device: true,
    arguments: [
      _zplObject('R:IMAGE.GRF'),
      _zplOptionalSelect('保存后打印', _zplYesNo),
    ],
    validate: (values) =>
        _validateZplObject(values.first, extensions: ['GRF', 'PNG']),
  ),
  _zplForm(
    '^XG',
    '调用并缩放已存图像',
    arguments: [
      _zplObject('R:IMAGE.GRF'),
      _zplOptionalInteger('横向倍数', 1, 10, 1),
      _zplOptionalInteger('纵向倍数', 1, 10, 1),
    ],
    validate: (values) => _validateZplObject(values.first, extensions: ['GRF']),
  ),
  _zplForm(
    '^ID',
    '删除存储对象',
    device: true,
    arguments: const [
      KoiNativeArgument._text(
        '存储设备、文件名和扩展名（可省略）',
        'R:ITEM.GRF',
        _ArgumentWire.text,
        14,
      ),
    ],
    validate: (values) {
      if (!_zplDeletePattern.hasMatch(values.single)) {
        throw const FormatException('ZPL 删除对象的存储设备、文件名或扩展名无效');
      }
    },
  ),
  _zplForm(
    '^HW',
    '读取存储对象目录',
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.zplDirectory),
    allowTrailingExample: true,
    arguments: [
      const KoiNativeArgument._text(
        '目录匹配（可省略）',
        'R:*.*',
        _ArgumentWire.text,
        14,
      ),
      _zplSelect('目录输出格式（可省略）', const ['', 'c', 'd']),
    ],
    validate: (values) {
      if (!_zplDirectoryPattern.hasMatch(values.first)) {
        throw const FormatException('ZPL 目录查询的存储设备、文件名或扩展名无效');
      }
    },
  ),
  _zplForm(
    '^WD',
    '打印存储对象目录',
    device: true,
    arguments: [_zplObject('R:*.*')],
    validate: (values) => _validateZplObject(values.single, wildcard: true),
  ),
  _zplForm(
    '^TO',
    '在两个存储设备间复制对象',
    device: true,
    arguments: const [
      KoiNativeArgument._text('来源对象', 'R:ITEM.GRF', _ArgumentWire.text, 14),
      KoiNativeArgument._text('目标对象', 'E:ITEM.GRF', _ArgumentWire.text, 14),
    ],
    validate: (values) {
      final source = values[0];
      final target = values[1];
      _validateZplObject(source, wildcard: true);
      _validateZplObject(target, wildcard: true);
      if (source.indexOf(':') != 1 ||
          target.indexOf(':') != 1 ||
          source[0] == target[0]) {
        throw const FormatException('来源和目标须指定不同的存储设备');
      }
    },
  ),
  _zplForm(
    '~SD',
    '设置绝对打印浓度',
    device: true,
    arguments: [
      _zplInteger('浓度', 0, 30, 8),
    ],
    encode: (values, syntax) {
      final density = values.single.padLeft(2, '0');
      syntax._validateParameter(density);
      return Uint8List.fromList(ascii.encode('${syntax._control}SD$density'));
    },
  ),
  _zplForm(
    '~SD <decimal>',
    '以十分之一为单位设置绝对浓度',
    wire: '~SD',
    device: true,
    arguments: const [KoiNativeArgument._decimal('打印浓度', 0, 30, '8.3', 1)],
  ),
  _zplForm(
    '~TA',
    '调整打印后的撕纸位置',
    device: true,
    arguments: [
      _zplInteger('位置偏移（点）', -120, 120, 0),
    ],
    encode: (values, syntax) {
      final offset = int.parse(values.single);
      final digits = offset.abs().toString().padLeft(offset < 0 ? 2 : 3, '0');
      final text = offset < 0 ? '-$digits' : digits;
      syntax._validateParameter(text);
      return Uint8List.fromList(ascii.encode('${syntax._control}TA$text'));
    },
  ),
];
