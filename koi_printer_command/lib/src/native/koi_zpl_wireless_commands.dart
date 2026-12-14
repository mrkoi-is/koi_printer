part of 'koi_native_commands.dart';

const _zplWirelessUser = KoiNativeArgument._text(
  '无线认证用户名',
  'user',
  _ArgumentWire.text,
);
const _zplWirelessPassword = KoiNativeArgument._text(
  '无线认证密码',
  'password',
  _ArgumentWire.text,
);
const _zplWirelessKeyPassword = KoiNativeArgument._text(
  '私钥密码（可留空）',
  '',
  _ArgumentWire.text,
);
const List<KoiNativeArgument> _zplWirelessCredentials = [
  _zplWirelessUser,
  _zplWirelessPassword,
];
final _zplChannelMask = RegExp(r'^0x[\da-fA-F]{1,4}$');

void _validateZplCredentials(List<String> values) {
  if (values.any((value) => value.isEmpty)) {
    throw const FormatException('认证参数不能为空');
  }
}

List<KoiNativeArgument> _zplWepArguments(int keyBytes, {bool legacy = false}) =>
    [
      _zplSelect(
        '启用哪个密钥',
        legacy ? ['', '1', '2', '3', '4'] : ['1', '2', '3', '4'],
      ),
      _zplSelect('认证方式', legacy ? ['', 'O', 'S'] : ['O', 'S']),
      _zplSelect('密钥类型', legacy ? ['', 'H', 'S'] : ['H', 'S'], 'H'),
      for (var i = 1; i <= 4; i++)
        KoiNativeArgument._text(
          '密钥 $i（空值保留原密钥）',
          i == 1 ? 'A1' * keyBytes : '',
          // ^WE permits selecting a stored key by index only (p. 395).
          // ^WX02/03 retain all four transmitted slots (p. 408).
          legacy ? _ArgumentWire.zplOptionalText : _ArgumentWire.text,
          keyBytes * 2,
        ),
    ];

void _validateZplWep(
  List<String> values,
  int keyBytes, {
  required bool legacy,
}) {
  final keys = values.skip(3).where((value) => value.isNotEmpty);
  if (keys.isEmpty && !legacy) {
    throw const FormatException('至少指定一个 WEP 密钥');
  }
  final format = values[2];
  for (final key in keys) {
    // The examples use 5/13-byte strings. The parameter tables on pp. 395
    // and 406 also allow 10/26 alphanumeric characters in string mode.
    final textKey =
        format != 'H' &&
        (key.length == keyBytes ||
            (key.length == keyBytes * 2 && _zplAlphanumeric.hasMatch(key)));
    final hexKey =
        key.length == keyBytes * 2 &&
        format != 'S' &&
        KoiNativeArgument._hexDigits.hasMatch(key);
    if (!textKey && !hexKey) {
      throw FormatException('WEP 密钥须为 $keyBytes 个字节，十六进制格式每字节两位');
    }
  }
}

final _zplWirelessCommands = <KoiNativeCommand>[
  _zplForm(
    '^WA',
    '设置无线收发天线',
    device: true,
    arguments: [
      _zplOptionalSelect('接收天线', ['D', 'L', 'R']),
      _zplOptionalSelect('发射天线', ['D', 'L', 'R']),
    ],
  ),
  _zplForm('^WE', '关闭旧版 WEP', wire: '^WEOFF', device: true),
  for (final (size, keyBytes) in const [('40', 5), ('128', 13)])
    _zplForm(
      '^WE $size',
      '设置旧版 $size 位 WEP 密钥',
      wire: '^WE$size,',
      device: true,
      arguments: _zplWepArguments(keyBytes, legacy: true),
      validate: (values) => _validateZplWep(values, keyBytes, legacy: true),
      encode: (values, syntax) {
        final fields = syntax._parameters([
          size,
          ...values,
        ], trimTrailingEmpty: true);
        return Uint8List.fromList(ascii.encode('${syntax._format}WE$fields'));
      },
    ),
  _zplForm('^WL', '关闭旧版 LEAP', wire: '^WLOFF', device: true),
  _zplForm(
    '^WL ON',
    '启用旧版 LEAP 并填写认证信息',
    wire: '^WLON,',
    device: true,
    arguments: const [
      KoiNativeArgument._text('LEAP 用户名', 'user', _ArgumentWire.text, 32),
      KoiNativeArgument._text('LEAP 密码', 'password', _ArgumentWire.text, 32),
    ],
    validate: _validateZplCredentials,
  ),
  _zplForm(
    '^WP',
    '更改无线设置密码',
    device: true,
    arguments: const [
      KoiNativeArgument._integer(
        '旧密码',
        0,
        9999,
        '0000',
        _ArgumentWire.decimal4,
      ),
      KoiNativeArgument._integer(
        '新密码',
        0,
        9999,
        '0123',
        _ArgumentWire.decimal4,
      ),
    ],
  ),
  _zplForm(
    '^WR',
    '设置 802.11b 速率和发射功率',
    device: true,
    arguments: [
      for (final rate in const ['1', '2', '5.5', '11'])
        _zplSelect('启用 $rate Mb/s', _zplYesNo, 'Y'),
      _zplSelect('发射功率（mW）', ['1', '5', '20', '30', '50', '100'], '30'),
    ],
  ),
  _zplForm(
    '^WS',
    '配置无线网络名称、模式和信道',
    device: true,
    arguments: [
      const KoiNativeArgument._text(
        'ESSID',
        'Label Printer',
        _ArgumentWire.zplLatin1,
        32,
      ),
      _zplSelect('运行模式', ['I', 'A']),
      _zplSelect('前导码', ['L', 'S']),
      _zplSelect('发送保持在线信号', _zplBit, '1'),
      _zplInteger('发送间隔（秒）', 5, 300, 15),
      const KoiNativeArgument._text('信道掩码', '0x7FF', _ArgumentWire.text, 6),
      _zplSelect('国际模式', _zplBit),
    ],
    validate: (values) {
      if (!_zplChannelMask.hasMatch(values[5])) {
        throw const FormatException('信道掩码须为 0x0000–0xFFFF 的十六进制数');
      }
    },
  ),
  _zplForm('^WX', '关闭无线认证', wire: '^WX01', device: true),
  for (final (code, size, keyBytes) in const [('02', 40, 5), ('03', 128, 13)])
    _zplForm(
      '^WX $code',
      '配置 $size 位 WEP',
      wire: '^WX$code,',
      device: true,
      arguments: _zplWepArguments(keyBytes),
      validate: (values) => _validateZplWep(values, keyBytes, legacy: false),
    ),
  for (final (code, method) in const [('04', 'EAP-TLS'), ('10', 'WPA EAP-TLS')])
    _zplForm(
      '^WX $code',
      '配置 $method',
      wire: '^WX$code,',
      device: true,
      arguments: const [_zplWirelessKeyPassword],
    ),
  for (final (code, method) in const [
    ('05', 'EAP-TTLS'),
    ('07', 'PEAP'),
    ('08', 'LEAP'),
    ('11', 'WPA EAP-TTLS'),
    ('13', 'WPA PEAP'),
    ('14', 'WPA LEAP'),
  ])
    _zplForm(
      '^WX $code',
      '配置 $method',
      wire: '^WX$code,',
      device: true,
      arguments: _zplWirelessCredentials,
      validate: _validateZplCredentials,
    ),
  for (final (code, method) in const [
    ('06', 'EAP-FAST'),
    ('12', 'WPA EAP-FAST'),
  ])
    _zplForm(
      '^WX $code',
      '配置 $method',
      wire: '^WX$code,',
      device: true,
      arguments: const [..._zplWirelessCredentials, _zplWirelessKeyPassword],
      validate: (values) => _validateZplCredentials(values.take(2).toList()),
    ),
  _zplForm(
    '^WX 09',
    '配置 WPA PSK',
    wire: '^WX09,',
    device: true,
    arguments: [
      KoiNativeArgument._text('十六进制预共享密钥', '00' * 32, _ArgumentWire.text),
    ],
    validate: (values) {
      final key = values.single;
      if (key.length < 64 ||
          key.length.isOdd ||
          !KoiNativeArgument._hexDigits.hasMatch(key)) {
        throw const FormatException('预共享密钥至少需要 32 个十六进制字节');
      }
    },
  ),
  _zplForm(
    '^WX 15',
    '配置 Kerberos 认证',
    wire: '^WX15,',
    device: true,
    arguments: const [
      ..._zplWirelessCredentials,
      KoiNativeArgument._text('认证域', 'zebra', _ArgumentWire.text),
      KoiNativeArgument._text('密钥分发中心', 'krbtgt', _ArgumentWire.text),
    ],
    validate: _validateZplCredentials,
  ),
];
