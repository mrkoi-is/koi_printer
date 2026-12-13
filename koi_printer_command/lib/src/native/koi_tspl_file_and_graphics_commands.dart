part of 'koi_native_commands.dart';

const _tsplFile = KoiNativeArgument._text(
  '设备上的文件名',
  'SAMPLE.BMP',
  _ArgumentWire.quoted,
);
const _tsplProgram = KoiNativeArgument._text(
  '设备上的 BAS 文件名',
  'LABEL.BAS',
  _ArgumentWire.quoted,
);
const _tsplPayload = KoiNativeArgument._hex(
  '文件内容（十六进制）',
  '41 42 00 FF',
  (min: 0, max: 0x7fffffff),
  _ArgumentWire.tsplData,
);
const _tsplImagePosition = [
  KoiNativeArgument._integer('X（点）', 0, 65535, '10'),
  KoiNativeArgument._integer('Y（点）', 0, 65535, '10'),
];
const _tsplBmpDepth = KoiNativeArgument._choice('位深', ['1', '8'], '1');
const _tsplWidth = KoiNativeArgument._integer('宽度（点）', 1, 65535, '100');
const _tsplHeight = KoiNativeArgument._integer('高度（点）', 1, 65535, '60');
const _tsplThickness = KoiNativeArgument._integer('线宽（点）', 1, 65535, '1');
const List<KoiNativeArgument> _tsplEndpoints = [
  ..._tsplImagePosition,
  KoiNativeArgument._integer('终点 X（点）', 0, 65535, '110'),
  KoiNativeArgument._integer('终点 Y（点）', 0, 65535, '70'),
  _tsplThickness,
];

final _tsplBasicFile = RegExp(r'^[^."\\/:<>|*? ,]{1,8}\.BAS$');
final _tsplBasicName = RegExp(r'^[^."\\/:<>|*? ,]{1,8}(?:\.BAS)?$');
final _tsplFilename = RegExp(r'^[^"\\/:<>|*?]+$');
final _tsplFilePattern = RegExp(r'^[^"\\/:<>|]+$');

void _tsplCheckBasicFile(List<String> values) {
  if (!_tsplBasicFile.hasMatch(values.single)) {
    throw const FormatException('BAS 程序文件名须符合 8.3 格式，扩展名为 .BAS');
  }
}

void _tsplCheckBasicName(List<String> values) {
  if (!_tsplBasicName.hasMatch(values.single)) {
    throw const FormatException('程序名应为 1–8 个字符，可带 .BAS 扩展名');
  }
}

void _tsplCheckDownloadFile(List<String> values) =>
    _tsplCheckFilename(values.first, _tsplFilename);

void _tsplCheckDeletePattern(List<String> values) =>
    _tsplCheckFilename(values.single, _tsplFilePattern);

void _tsplCheckImageFile(List<String> values) =>
    _tsplCheckFilename(values[2], _tsplFilename);

void _tsplCheckBox(List<String> values) {
  if (int.parse(values[2]) < int.parse(values[0]) ||
      int.parse(values[3]) < int.parse(values[1])) {
    throw const FormatException('矩形终点须位于起点的右下方');
  }
}

void _tsplCheckBitmap(List<String> values) {
  final count = int.parse(values[2]) * int.parse(values[3]);
  if (values[5].length != count * 2) {
    throw FormatException('该位图需要 $count 字节');
  }
}

void _tsplCheckFilename(String filename, RegExp syntax) {
  if (filename.trim().isEmpty || !syntax.hasMatch(filename)) {
    throw const FormatException('文件名必须符合打印机文件名语法');
  }
}

KoiNativeCommand _tsplFileForm(
  String id,
  String label,
  String prefix,
  List<KoiNativeArgument> arguments, {
  bool device = false,
  _ReplyBuilder? reply,
  bool endLine = true,
  void Function(List<String>)? validate,
}) => KoiNativeCommand._(
  KoiCommandProtocol.tspl,
  id,
  label,
  arguments,
  ascii.encode(prefix),
  deviceOperation: device,
  reply: reply,
  separator: ',',
  suffix: endLine ? '\r\n' : '',
  validateValues: validate,
);

final _tsplFileAndGraphicsCommands = <KoiNativeCommand>[
  for (final (region, label) in const [
    ('', 'DRAM'),
    ('F', '主板闪存'),
    ('E', '扩展存储'),
  ]) ...[
    _tsplFileForm(
      region.isEmpty ? 'DOWNLOAD' : 'DOWNLOAD $region',
      '开始在 $label 保存 BAS 程序',
      region.isEmpty ? 'DOWNLOAD ' : 'DOWNLOAD $region,',
      const [_tsplProgram],
      device: true,
      validate: _tsplCheckBasicFile,
    ),
    _tsplFileForm(
      'DOWNLOAD DATA${region.isEmpty ? '' : ' $region'}',
      '下载数据文件到 $label',
      region.isEmpty ? 'DOWNLOAD ' : 'DOWNLOAD $region,',
      const [_tsplFile, _tsplPayload],
      device: true,
      endLine: false,
      validate: _tsplCheckDownloadFile,
    ),
    _tsplFileForm(
      region.isEmpty ? 'KILL' : 'KILL $region',
      '删除 $label 中的匹配文件',
      region.isEmpty ? 'KILL ' : 'KILL $region,',
      const [
        KoiNativeArgument._text('文件名或通配符', 'SAMPLE.BMP', _ArgumentWire.quoted),
      ],
      device: true,
      validate: _tsplCheckDeletePattern,
    ),
  ],
  _tsplFileForm('EOP', '结束保存 BAS 程序', 'EOP', const [], device: true),
  _tsplFileForm(
    'FILES',
    '输出存储容量和文件清单',
    'FILES',
    const [],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
  ),
  _tsplFileForm('MOVE', '将下载文件从 DRAM 移到闪存', 'MOVE', const [], device: true),
  _tsplFileForm(
    'RUN',
    '执行已保存的 BAS 程序',
    'RUN ',
    const [_tsplProgram],
    device: true,
    validate: _tsplCheckBasicName,
  ),
  _tsplFileForm('PUTBMP', '绘制已下载的 BMP 图形', 'PUTBMP ', const [
    ..._tsplImagePosition,
    _tsplFile,
  ], validate: _tsplCheckImageFile),
  _tsplFileForm('PUTBMP BPP', '按指定深度绘制 BMP 图形', 'PUTBMP ', const [
    ..._tsplImagePosition,
    _tsplFile,
    _tsplBmpDepth,
  ], validate: _tsplCheckImageFile),
  _tsplFileForm('PUTBMP BPP CONTRAST', '按指定深度和对比度绘制 BMP 图形', 'PUTBMP ', const [
    ..._tsplImagePosition,
    _tsplFile,
    _tsplBmpDepth,
    KoiNativeArgument._integer('灰阶对比度', 0, 255, '80'),
  ], validate: _tsplCheckImageFile),
  _tsplFileForm('PUTPCX', '绘制已下载的 PCX 图形', 'PUTPCX ', const [
    ..._tsplImagePosition,
    KoiNativeArgument._text('设备上的 PCX 文件名', 'SAMPLE.PCX', _ArgumentWire.quoted),
  ], validate: _tsplCheckImageFile),
  _tsplFileForm('PUTPNG', '绘制已下载的 PNG 图形', 'PUTPNG ', const [
    ..._tsplImagePosition,
    KoiNativeArgument._text('设备上的 PNG 文件名', 'sample.png', _ArgumentWire.quoted),
  ], validate: _tsplCheckImageFile),
  const KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    '!B',
    '保存驱动位图',
    [
      KoiNativeArgument._hex('位图数据（十六进制）', '80 FF 00', (
        min: 1,
        max: 999,
      ), _ArgumentWire.tsplDriverBitmap),
    ],
    [0x21, 0x42],
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    '!J',
    '打印指定纵向位置上的位图',
    [
      KoiNativeArgument._integer(
        '纵向位置',
        0,
        9999,
        '100',
        _ArgumentWire.decimal4,
      ),
    ],
    [0x21, 0x4a],
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    '!N',
    '打印指定份数',
    [
      KoiNativeArgument._integer('份数', 1, 999, '1', _ArgumentWire.decimal3),
    ],
    [0x21, 0x4e],
  ),
  for (final (id, label) in const [
    ('BAR', '绘制实心矩形'),
    ('ERASE', '清除指定矩形区域'),
    ('REVERSE', '反转指定矩形区域'),
  ])
    _tsplFileForm(id, label, '$id ', const [
      ..._tsplImagePosition,
      _tsplWidth,
      _tsplHeight,
    ]),
  _tsplFileForm(
    'BOX',
    '绘制矩形边框',
    'BOX ',
    _tsplEndpoints,
    validate: _tsplCheckBox,
  ),
  _tsplFileForm('BOX RADIUS', '绘制圆角矩形边框', 'BOX ', const [
    ..._tsplEndpoints,
    KoiNativeArgument._integer('圆角半径（点）', 0, 65535, '0'),
  ], validate: _tsplCheckBox),
  _tsplFileForm('DIAGONAL', '绘制两端点之间的线', 'DIAGONAL ', _tsplEndpoints),
  _tsplFileForm('CIRCLE', '绘制圆形边框', 'CIRCLE ', const [
    ..._tsplImagePosition,
    KoiNativeArgument._integer('圆直径（点）', 1, 65535, '100'),
    _tsplThickness,
  ]),
  _tsplFileForm('ELLIPSE', '绘制椭圆边框', 'ELLIPSE ', const [
    ..._tsplImagePosition,
    _tsplWidth,
    _tsplHeight,
    _tsplThickness,
  ]),
  _tsplFileForm('BITMAP', '写入单色位图', 'BITMAP ', const [
    ..._tsplImagePosition,
    KoiNativeArgument._integer('宽度（字节）', 1, 65535, '2'),
    KoiNativeArgument._integer('高度（点）', 1, 65535, '2'),
    KoiNativeArgument._choice('叠加方式', ['0', '1', '2'], '0'),
    KoiNativeArgument._hex('位图数据（十六进制）', '80 FF 00 42', (
      min: 1,
      max: 0x7fffffff,
    )),
  ], validate: _tsplCheckBitmap),
];
