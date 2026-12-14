part of 'koi_native_commands.dart';

/// Zebra SGD request framing, P1134473-11EN Rev A, pp. 607–608.
enum KoiSgdFraming {
  /// One independently terminated `! U1` command per line.
  crLf,

  /// A space after each `! U1` command including the last one.
  space,

  /// One `! U` prefix, space-separated operations and a final `END ` + CR/LF.
  batch;

  /// Encodes an ordered program using only typed SGD operations.
  ///
  /// [KoiNativeCommand.encodeRequest] validates all values before framing.
  /// Each operation retains its own reply contract (null for no direct reply).
  /// This does not imply that a transport can split arbitrary binary replies.
  ({Uint8List bytes, List<KoiNativeReply?> replies}) encode(
    Iterable<(KoiNativeCommand, List<String>)> operations,
  ) {
    final bytes = BytesBuilder(copy: false);
    final replies = <KoiNativeReply?>[];
    KoiCommandProtocol? protocol;
    if (this == batch) bytes.add(ascii.encode('! U '));
    for (final (command, values) in operations) {
      protocol ??= command.protocol;
      if (!command._isZebraSgd || command.protocol != protocol) {
        throw const FormatException('SGD 序列只能包含同一协议入口的 SGD 指令');
      }
      final request = command.encodeRequest(values);
      replies.add(request.reply);
      if (this == crLf) {
        bytes.add(request.bytes);
        continue;
      }
      // Remove only the known frame boundaries. A quoted value may itself
      // contain spaces, "! U1" or "END".
      bytes
        ..add(
          Uint8List.sublistView(
            request.bytes,
            this == batch ? '! U1 '.length : 0,
            request.bytes.length - 2,
          ),
        )
        ..addByte(0x20);
    }
    if (replies.isEmpty) throw const FormatException('SGD 序列不能为空');
    if (this == batch) bytes.add(ascii.encode('END \r\n'));
    return (
      bytes: bytes.takeBytes().asUnmodifiableView(),
      replies: List<KoiNativeReply?>.unmodifiable(replies),
    );
  }
}

final Map<KoiCommandProtocol, List<KoiNativeCommand>> _zebraSgdCommands = {
  for (final protocol in const [
    KoiCommandProtocol.zpl,
    KoiCommandProtocol.cpcl,
  ])
    protocol: List<KoiNativeCommand>.unmodifiable([
      for (final name in _zebraSgdReadableSettings)
        KoiNativeCommand._(
          protocol,
          'getvar $name',
          '读取设备设置',
          const [],
          ascii.encode('! U1 getvar "$name"\r\n'),
          deviceOperation: true,
          reply: (_) => KoiSgdReply(name),
          isZebraSgd: true,
        ),
      for (final mutation in _zebraSgdWritableSettings) mutation.form(protocol),
      for (final mutation in _zebraSgdAdditionalSettings)
        mutation.form(protocol),
      _sgdUserVariableSetting(protocol, create: true),
      _sgdUserVariableSetting(protocol, create: false),
      _sgdUserVariableForm(protocol, _SgdOperation.setvar),
      _sgdUserVariableForm(protocol, null),
    ]),
};

KoiNativeCommand _sgdUserVariableSetting(
  KoiCommandProtocol protocol, {
  required bool create,
}) {
  final name = create
      ? 'device.user_vars.create'
      : 'device.user_vars.set_range';
  return KoiNativeCommand._(
    protocol,
    'setvar $name',
    create ? '创建自定义变量' : '修改自定义变量范围',
    [
      const KoiNativeArgument._text('变量名称', 'userVar1', _sgdQuoted, 64),
      KoiNativeArgument._choice(
        '变量类型',
        List.unmodifiable(_sgdUserVariableTypes.keys),
        'INTEGER',
      ),
      const KoiNativeArgument._text('范围（区间或逗号分隔的选项）', '1-10', _sgdQuoted, null),
      if (create) const KoiNativeArgument._text('默认值', '5', _sgdQuoted, null),
    ],
    const [],
    deviceOperation: true,
    isZebraSgd: true,
    packedArgumentSeparator: ':',
    validateValues: (values) {
      if (values.any((value) => value.contains(':')) ||
          !_sgdIsUserVariable(values, create: create)) {
        throw const FormatException('变量名称、类型、范围或默认值不符合手册格式');
      }
    },
    encodeValues: (values) => Uint8List.fromList(
      ascii.encode('! U1 setvar "$name" "${values.join(':')}"\r\n'),
    ),
  );
}

String _sgdUserVariableName(String value) =>
    'device.user_vars.${value.toLowerCase().replaceAll('.', '_')}';

KoiNativeCommand _sgdUserVariableForm(
  KoiCommandProtocol protocol,
  _SgdOperation? operation,
) {
  final isRead = operation == null;
  final verb = operation?.mnemonic ?? 'getvar';
  return KoiNativeCommand._(
    protocol,
    '$verb device.user_vars.*',
    isRead ? '读取自定义变量' : '写入自定义变量',
    [
      const KoiNativeArgument._text('自定义变量名', 'user_var', _sgdQuoted, 64),
      if (!isRead) const KoiNativeArgument._text('变量值', '', _sgdQuoted, null),
    ],
    const [],
    deviceOperation: true,
    reply: isRead
        ? (fields) => KoiSgdReply(_sgdUserVariableName(fields.first))
        : null,
    isZebraSgd: true,
    validateValues: (values) {
      if (values.first.trim().isEmpty || values.first.contains(':')) {
        throw const FormatException('自定义变量名不能为空或包含冒号');
      }
    },
    encodeValues: (values) {
      final name = _sgdUserVariableName(values.first);
      final userValue = values.last;
      final value = isRead ? '' : ' "$userValue"';
      return Uint8List.fromList(
        ascii.encode('! U1 $verb "$name"$value\r\n'),
      );
    },
  );
}

enum _SgdOperation {
  setvar('setvar', '设置设备参数'),
  invoke('do', '执行设备操作');

  const _SgdOperation(this.mnemonic, this.label);

  final String mnemonic;
  final String label;
}

class _SgdMutation {
  const _SgdMutation(
    this.operation,
    this.name,
    this.argument, {
    this.rule,
    this.allowTrailingExample = false,
  }) : literal = null;

  const _SgdMutation.fixed(this.operation, this.name, this.literal)
    : argument = null,
      allowTrailingExample = false,
      rule = null;

  final _SgdOperation operation;
  final String name;
  final KoiNativeArgument? argument;
  final String? literal;
  final _SgdRule? rule;
  final bool allowTrailingExample;

  KoiNativeCommand form(KoiCommandProtocol protocol) {
    final id = '${operation.mnemonic} $name';
    final parameter = argument ?? rule?.argument;
    final valuePrefix = switch ((parameter, literal)) {
      (final KoiNativeArgument _, _) => ' ',
      (_, final String value) => ' "$value"',
      _ => '',
    };
    final valueRule = rule;
    return KoiNativeCommand._(
      protocol,
      id,
      operation.label,
      [?parameter],
      ascii.encode('! U1 ${operation.mnemonic} "$name"$valuePrefix'),
      suffix: '\r\n',
      deviceOperation: true,
      isZebraSgd: true,
      allowTrailingExample: allowTrailingExample,
      reply: (name == 'file.type' || name == 'file.dir')
          ? _fixedReply(KoiNativeReplyFormat.responseWindow)
          : null,
      validateValues: valueRule == null
          ? null
          : (values) {
              if (!valueRule.accepts(values.single)) {
                throw FormatException('${parameter!.label} 不符合 $id 的参数格式');
              }
            },
    );
  }
}

const _ArgumentWire _sgdQuoted = _ArgumentWire.sgdQuoted;

enum _SgdRule {
  aplFlags(
    KoiNativeArgument._text(
      'PDF 选项',
      'scale-to-fit orient=N',
      _sgdQuoted,
      null,
    ),
  ),
  captureDelimiter(
    KoiNativeArgument._text(
      '分隔符（可含三位八进制转义）',
      r'\012',
      _ArgumentWire.sgdOctal,
      256,
    ),
  ),
  cutAmount(KoiNativeArgument._integer('余留未切毫米数', 0, 60, '0', _sgdQuoted)),
  loopLength(
    KoiNativeArgument._integer('纸环长度（毫米）', 0, 1023, '400', _sgdQuoted),
  ),
  printSpeed(KoiNativeArgument._text('打印速度或 up、down', '2', _sgdQuoted)),
  tone(
    KoiNativeArgument._decimal('浓度（带正负号为增量）', -30, 30, '4.0', 1, _sgdQuoted),
  ),
  templateAmount(KoiNativeArgument._text('打印份数或 up、down', '1', _sgdQuoted)),
  authentication(
    KoiNativeArgument._text(
      '服务器、用户名和密码（用空格分隔）',
      'printer.example user password',
      _sgdQuoted,
      2048,
    ),
  ),
  optionalAuthentication(
    KoiNativeArgument._text(
      '服务器及可选的用户名和密码',
      'printer.example',
      _sgdQuoted,
      2048,
    ),
  ),
  serverName(
    KoiNativeArgument._text('服务器名称或地址', 'printer.example', _sgdQuoted, 2048),
  ),
  proxyHttp(KoiNativeArgument._text('HTTP 代理 URL', '', _sgdQuoted, 2048)),
  proxyHttpOrHttps(KoiNativeArgument._text('代理 URL', '', _sgdQuoted, 2048)),
  webLinkTestUrl(
    KoiNativeArgument._text(
      '测试 URL',
      'https://printer.example/',
      _sgdQuoted,
      2048,
    ),
  ),
  webLinkUrl(KoiNativeArgument._text('HTTPS 地址', '', _sgdQuoted, 2048)),
  filename(
    KoiNativeArgument._text('带设备盘符的文件名', 'R:LABEL.ZPL', _sgdQuoted, null),
  ),
  drive(KoiNativeArgument._text('设备盘符', 'R:', _sgdQuoted)),
  ipv4(KoiNativeArgument._text('IPv4 地址', '0.0.0.0', _sgdQuoted)),
  netmask(KoiNativeArgument._text('IPv4 子网掩码', '255.255.255.0', _sgdQuoted)),
  displayPassword(KoiNativeArgument._text('四位数字密码', '0000', _sgdQuoted, 4)),
  date(KoiNativeArgument._text('日期（月-日-年）', '01-01-2026', _sgdQuoted, 10)),
  time(KoiNativeArgument._text('时间（时:分:秒）', '12:00:00', _sgdQuoted, 8)),
  prefixOctet(KoiNativeArgument._text('十六进制字节或 up、down', '5E', _sgdQuoted)),
  labelPrefix(KoiNativeArgument._text('一个打印字符', '^', _sgdQuoted, 1)),
  alphanumeric20(
    KoiNativeArgument._text('1–20 位字母和数字', 'LABEL1', _sgdQuoted, 20),
  ),
  alphanumeric64(KoiNativeArgument._text('最多 64 位字母和数字', '', _sgdQuoted, 64)),
  alert(
    KoiNativeArgument._text(
      '条件、目标、置位、清除、地址、端口、抑制、变量',
      'PAPER OUT,SERIAL,Y,N,,0,,',
      _sgdQuoted,
      null,
    ),
  ),
  alertList(
    KoiNativeArgument._text(
      '以 | 分隔的告警配置',
      'PAPER OUT,SERIAL,Y,N,,0,,',
      _sgdQuoted,
      null,
    ),
  ),
  alertStatus(KoiNativeArgument._text('目标、地址、端口', 'SERIAL', _sgdQuoted, null)),
  variableList(
    KoiNativeArgument._text(
      '逗号分隔的设备变量',
      'device.languages,media.speed',
      _sgdQuoted,
      null,
    ),
  ),
  overrideCommand(
    KoiNativeArgument._text('ZPL 指令名或 SGD 变量名', '^MN', _sgdQuoted, null),
  ),
  panelLine(KoiNativeArgument._text('面板文字', '', _sgdQuoted, null)),
  syslog(
    KoiNativeArgument._text('严重级别,地址（多项用分号分隔）', 'crit,local', _sgdQuoted, 1000),
  ),
  wmlCard(
    KoiNativeArgument._text(
      'WML 文件#卡片',
      'BLUETOOTH.WML#bluetooth2',
      _sgdQuoted,
      null,
    ),
  ),
  mediaTopOffset(KoiNativeArgument._text('纸张分隔点偏移（点）', '0', _sgdQuoted)),
  unsignedInteger(KoiNativeArgument._text('非负整数', '0', _sgdQuoted)),
  positiveInteger(KoiNativeArgument._text('正整数', '1', _sgdQuoted)),
  mqttAddress(
    KoiNativeArgument._text(
      'MQTT 服务器 URI',
      'mqtts://broker.example:8883',
      _sgdQuoted,
      2048,
    ),
  ),
  mqttTenant(KoiNativeArgument._text('MQTT 租户 ID', 'zebra', _sgdQuoted, 64)),
  avalancheProperty(
    KoiNativeArgument._text('属性名=值', 'Zebra.Location=VH', _sgdQuoted, null),
  ),
  posixTimezone(
    KoiNativeArgument._text(
      'POSIX 时区',
      'EST5EDT4,M3.2.0/02,M11.1.0/02',
      _sgdQuoted,
    ),
  ),
  zbiVariable(KoiNativeArgument._text('ZBI 变量名', r'MYVAR$', _sgdQuoted, null)),
  zbiProgram(
    KoiNativeArgument._text(
      'ZBI 程序文件或路径',
      'E:PROGRAM1.BAS',
      _ArgumentWire.sgdPath,
      null,
    ),
  ),
  bluetoothAfhMap(
    KoiNativeArgument._text(
      '跳频通道表（20 位十六进制）',
      '7FFFFFFFFFFFFFFFFFFF',
      _sgdQuoted,
      20,
    ),
  ),
  dhcpClientId(
    KoiNativeArgument._text('客户端 ID（ASCII 或十六进制）', '', _sgdQuoted, 120),
  ),
  dhcpClientPrefix(
    KoiNativeArgument._text('客户端 ID 前缀（ASCII 或十六进制）', '', _sgdQuoted, 20),
  ),
  dhcpHostFormat(
    KoiNativeArgument._text(
      '主机名或 <SGD 变量名>',
      '<device.friendly_name>',
      _sgdQuoted,
      109,
    ),
  ),
  dhcpFqdnFormat(
    KoiNativeArgument._text(
      '域名或 <SGD 变量名>',
      '<device.friendly_name>',
      _sgdQuoted,
      127,
    ),
  ),
  dnsDomains(
    KoiNativeArgument._text(
      'DNS 域名（最多五个，用空格分隔）',
      'example.test lab.example.test',
      _sgdQuoted,
      null,
    ),
  ),
  dnsServers(
    KoiNativeArgument._text(
      'DNS 地址（最多三个，用空格分隔）',
      '192.0.2.53 2001:db8::53',
      _sgdQuoted,
      null,
    ),
  ),
  ipv6Addresses(
    KoiNativeArgument._text(
      'IPv6 地址/前缀（最多三个，用逗号分隔）',
      'fd04:1796::e0b/64',
      _sgdQuoted,
      152,
    ),
  ),
  ipv6Gateway(KoiNativeArgument._text('IPv6 网关地址', 'fe80::1', _sgdQuoted, 50)),
  firewallProxy(
    KoiNativeArgument._text(
      'HTTP 或 HTTPS 代理 URL',
      'https://proxy.example:8443',
      _sgdQuoted,
      2048,
    ),
  ),
  firewallWhitelist(
    KoiNativeArgument._text(
      '允许的 IP 地址及范围（用逗号分隔）',
      '192.0.2.20-192.0.2.40,192.0.2.50',
      _sgdQuoted,
      256,
    ),
  ),
  hostname(
    KoiNativeArgument._text('主机名（2–63 个字符）', 'zebra-printer', _sgdQuoted, 63),
  ),
  alphanumericOrBlank19(
    KoiNativeArgument._text('团体名（最多 19 个字符）', 'public', _sgdQuoted, 19),
  ),
  alphanumericOrBlank20(
    KoiNativeArgument._text('最多 20 位字母和数字', '', _sgdQuoted, 20),
  ),
  alphanumericOrBlank32(
    KoiNativeArgument._text('最多 32 位字母和数字', '', _sgdQuoted, 32),
  ),
  alphanumericOrBlank64(
    KoiNativeArgument._text('最多 64 位字母和数字', '', _sgdQuoted, 64),
  ),
  smtpDomain(
    KoiNativeArgument._text(
      'SMTP 域名（最多 24 个字符）',
      'ZBRPrintServer',
      _sgdQuoted,
      24,
    ),
  ),
  ntpServers(
    KoiNativeArgument._text(
      'NTP 主机或地址（用逗号分隔）',
      'time.example.test,192.0.2.123',
      _sgdQuoted,
    ),
  ),
  networkHost(
    KoiNativeArgument._text('DNS 名称或 IP 地址', '0.0.0.0', _sgdQuoted, 253),
  ),
  wirelessChannelMask(
    KoiNativeArgument._text('通道掩码（0x0000–0xFFFF）', '0x7FF', _sgdQuoted, 6),
  ),
  wirelessChannels(
    KoiNativeArgument._text('通道列表（用逗号分隔）或 all', 'all', _sgdQuoted),
  ),
  wepKey(
    KoiNativeArgument._text(
      'WEP 密钥（ASCII 或十六进制）',
      '0000000000',
      _sgdQuoted,
      26,
    ),
  ),
  wepHexKey(
    KoiNativeArgument._text(
      'WEP 密钥（10 或 26 位十六进制）',
      '0000000000',
      _sgdQuoted,
      26,
    ),
  ),
  rfidProfile(
    KoiNativeArgument._text(
      'RFID 配置文件（主名最多 8 字节）',
      'RFIDCAL1.RPF',
      _sgdQuoted,
      12,
    ),
  ),
  wpaPsk(
    KoiNativeArgument._text(
      'WPA PSK（64 位十六进制）',
      '0000000000000000000000000000000000000000000000000000000000000000',
      _sgdQuoted,
      64,
    ),
  ),
  countryCode(
    KoiNativeArgument._text('设备支持的国家代码', 'usa/canada', _sgdQuoted, null),
  ),
  rfidPosition(
    KoiNativeArgument._text('点行数、F毫米、B毫米、up 或 down', 'F0', _sgdQuoted),
  ),
  rfidPower(
    KoiNativeArgument._text('0–30、high、medium、low、up 或 down', '16', _sgdQuoted),
  );

  const _SgdRule(this.argument);

  final KoiNativeArgument argument;

  bool accepts(String value) => switch (this) {
    aplFlags => value.isEmpty || value.split(' ').every(_sgdPdfOption.hasMatch),
    captureDelimiter =>
      _sgdCaptureDelimiter.firstMatch(value)?.end == value.length &&
          value.replaceAll(_sgdOctalEscape, '0').length <= 64,
    cutAmount => value == '0' || int.parse(value) >= 10,
    loopLength => value == '0' || int.parse(value) >= 3,
    printSpeed => _sgdNumberOrStep(value, 2, 12),
    tone => !_sgdSignedZero.hasMatch(value),
    templateAmount => _sgdNumberOrStep(value, 1, 99999),
    authentication => _sgdAuthentication(value, requiredFields: true),
    optionalAuthentication => _sgdAuthentication(value, requiredFields: false),
    serverName => _sgdHost.hasMatch(value),
    proxyHttp => value.isEmpty || _sgdIsUrl(value, const {'http'}),
    proxyHttpOrHttps =>
      value.isEmpty ||
          _sgdIsUrl(value, const {'http', 'https'}, defaultHttp: true),
    webLinkTestUrl => _sgdIsUrl(value, const {'http', 'https'}),
    webLinkUrl => value.isEmpty || _sgdIsUrl(value, const {'https'}),
    filename => _sgdStorageFile.hasMatch(value),
    drive => _sgdStorageDrive.hasMatch(value),
    ipv4 => _sgdIsIpv4(value),
    netmask => _sgdIsIpv4(value) && _sgdIsContiguousMask(value),
    displayPassword => _sgdFourDigits.hasMatch(value),
    date => _sgdIsDate(value),
    time => _sgdClock.hasMatch(value),
    prefixOctet =>
      _sgdHexOctet.hasMatch(value) || value == 'up' || value == 'down',
    labelPrefix => value.length == 1,
    alphanumeric20 => _sgdAlphanumeric.hasMatch(value),
    alphanumeric64 => value.isEmpty || _sgdAlphanumeric.hasMatch(value),
    alert => _sgdIsAlert(value),
    alertList =>
      value.trim().isEmpty ||
          value.trim().split('|').every((alert) => _sgdIsAlert(alert.trim())),
    alertStatus => _sgdIsAlertDestination(value.split(',')),
    variableList =>
      value.isEmpty ||
          value.split(',').every(KoiNativeArgument._variable.hasMatch),
    overrideCommand => _sgdIsOverrideCommand(value),
    panelLine => value.isEmpty || _sgdPanelLine.hasMatch(value),
    syslog => _sgdIsSyslog(value),
    wmlCard => _sgdWmlCard.hasMatch(value),
    mediaTopOffset => (int.tryParse(value, radix: 10) ?? -401) >= -400,
    unsignedInteger => _sgdUnsigned.hasMatch(value),
    positiveInteger => _sgdPositiveInteger.hasMatch(value),
    mqttAddress => _sgdIsMqttAddress(value),
    mqttTenant => _sgdMqttTenant.hasMatch(value),
    avalancheProperty => _sgdAvalancheProperty.hasMatch(value),
    posixTimezone => _sgdPosixTimezone.hasMatch(value),
    zbiVariable => value.isEmpty || _sgdZbiVariable.hasMatch(value),
    zbiProgram => _sgdZbiProgram.hasMatch(value),
    bluetoothAfhMap => _sgdAfhMap.hasMatch(value),
    dhcpClientId => value.length <= 60 || _sgdEvenHex.hasMatch(value),
    dhcpClientPrefix => value.length <= 10 || _sgdEvenHex.hasMatch(value),
    dhcpHostFormat ||
    dhcpFqdnFormat => _sgdIsDhcpFormat(value, hostOnly: this == dhcpHostFormat),
    dnsDomains => _sgdIsList(value, ' ', 5, _sgdIsDnsName),
    dnsServers => _sgdIsList(value, ' ', 3, _sgdIsIp),
    ipv6Addresses => _sgdIsList(value, ',', 3, _sgdIsIpv6Network),
    ipv6Gateway => value.isEmpty || _sgdIsIpv6(value),
    firewallProxy => value.isEmpty || _sgdIsUrl(value, const {'http', 'https'}),
    firewallWhitelist => _sgdIsAddressFilter(value),
    hostname => value.length >= 2 && _sgdHostLabel.hasMatch(value),
    alphanumericOrBlank19 ||
    alphanumericOrBlank20 ||
    alphanumericOrBlank32 ||
    alphanumericOrBlank64 => value.isEmpty || _sgdAlphanumeric.hasMatch(value),
    smtpDomain => value.isEmpty || _sgdIsDnsName(value),
    ntpServers => _sgdIsList(value, ',', 1024, _sgdIsNetworkHost),
    networkHost => _sgdIsNetworkHost(value),
    wirelessChannelMask => _sgdChannelMask.hasMatch(value),
    wirelessChannels =>
      value == 'all' ||
          value.split(',').every(_sgdWirelessChannelChoices.contains),
    wepKey =>
      value.length == 5 ||
          value.length == 13 ||
          (value.length == 10 || value.length == 26) &&
              _sgdEvenHex.hasMatch(value),
    wepHexKey =>
      (value.length == 10 || value.length == 26) && _sgdEvenHex.hasMatch(value),
    rfidProfile => _sgdRfidProfile.hasMatch(value),
    wpaPsk => value.length == 64 && _sgdEvenHex.hasMatch(value),
    countryCode => _sgdCountry.hasMatch(value),
    rfidPosition => _sgdIsRfidPosition(value),
    rfidPower =>
      const {'high', 'medium', 'low'}.contains(value) ||
          _sgdNumberOrStep(value, 0, 30),
  };
}

final _sgdPdfOption = RegExp(
  '^(?:dither|scale-to-fit|no-varlen|orient=[NI]|zpl-attach|'
  r'scale=(?:[1-9][0-9]?|100)x(?:[1-9][0-9]?|100))$',
);
final _sgdOctalEscape = RegExp(r'\\[0-3][0-7]{2}');
final _sgdCaptureDelimiter = RegExp(r'^(?:[^\\]|\\[0-3][0-7]{2})*$');
final _sgdHost = RegExp(r'^[^\s/?#@]+$');
final _sgdStorageFile = RegExp(r'^[A-Za-z]:[^:]+$');
final _sgdStorageDrive = RegExp(r'^[A-Za-z]:$');
final _sgdIpv4 = RegExp(r'^[0-9]{1,3}(?:\.[0-9]{1,3}){3}$');
final _sgdUnsigned = RegExp(r'^[0-9]+$');
final _sgdSignedZero = RegExp(r'^[+-]0(?:\.0)?$');
final _sgdUriSpace = RegExp(r'\s');
final _sgdFourDigits = RegExp(r'^[0-9]{4}$');
final _sgdDate = RegExp(r'^([0-9]{2})-([0-9]{2})-([0-9]{4})$');
final _sgdClock = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$');
final _sgdHexOctet = RegExp(r'^[0-9A-Fa-f]{2}$');
final _sgdAlphanumeric = RegExp(r'^[A-Za-z0-9]+$');

const _sgdAlertConditions = {
  'PAPER OUT',
  'RIBBON OUT',
  'HEAD TOO HOT',
  'HEAD COLD',
  'HEAD OPEN',
  'SUPPLY TOO HOT',
  'RIBBON IN',
  'REWIND',
  'CUTTER JAM',
  'MED',
  'PRINTER PAUSED',
  'PQ JOB COMPLETED',
  'LABEL READY',
  'HEAD ELEMENT BAD',
  'BASIC RUNTIME',
  'BASIC FORCED',
  'POWER ON',
  'CLEAN PRINTHEAD',
  'MEDIA LOW',
  'RIBBON LOW',
  'REPLACE HEAD',
  'BATTERY LOW',
  'RFID ERROR',
  'ALL MESSAGES',
  'COLD START',
  'SGD SET',
  'SGD_SET',
};
const _sgdAlertDestinations = {
  'SERIAL',
  'PARALLEL',
  'E-MAIL',
  'EMAIL',
  'TCP',
  'UDP',
  'SNMP',
  'USB',
  'HTTP-POST',
  'HTTP POST',
  'BLUETOOTH',
  'SDK',
  'MQTT',
};
const _sgdAlertFlags = {'Y', 'N'};

bool _sgdIsAlert(String value) {
  final fields = value.split(',');
  if (fields.length < 4 || fields.length > 8) return false;
  final condition = fields[0];
  final destination = fields[1];
  final onSet = fields[2];
  final onClear = fields[3];
  final options = fields.sublist(4);
  if (!_sgdAlertConditions.contains(condition) ||
      !_sgdAlertFlags.contains(onSet) ||
      !_sgdAlertFlags.contains(onClear) ||
      !_sgdIsAlertDestination([destination, ...options.take(2)])) {
    return false;
  }
  if (options.length >= 3 &&
      options[2].isNotEmpty &&
      !_sgdAlertFlags.contains(options[2])) {
    return false;
  }
  final variable = options.length == 4 ? options[3] : '';
  final settingChange = condition == 'SGD SET' || condition == 'SGD_SET';
  return settingChange
      ? KoiNativeArgument._variable.hasMatch(variable)
      : variable.isEmpty;
}

bool _sgdIsAlertDestination(List<String> fields) {
  if (fields.length > 3 || !_sgdAlertDestinations.contains(fields.first)) {
    return false;
  }
  if (fields.length >= 2 && fields[1].length > 255) return false;
  if (fields.length < 3 || fields[2].isEmpty) return true;
  final port = int.tryParse(fields[2], radix: 10);
  return _sgdUnsigned.hasMatch(fields[2]) && port != null && port <= 65535;
}

bool _sgdIsIpv4(String value) =>
    _sgdIpv4.hasMatch(value) &&
    value.split('.').every((octet) => int.parse(octet) <= 255);

bool _sgdIsContiguousMask(String value) {
  var reachedZero = false;
  for (final part in value.split('.')) {
    final octet = int.parse(part);
    for (var bit = 0x80; bit != 0; bit >>= 1) {
      if (octet & bit == 0) {
        reachedZero = true;
      } else if (reachedZero) {
        return false;
      }
    }
  }
  return true;
}

bool _sgdIsDate(String value) {
  final match = _sgdDate.firstMatch(value);
  if (match == null) return false;
  final month = int.parse(match[1]!);
  final day = int.parse(match[2]!);
  final year = int.parse(match[3]!);
  final date = DateTime.utc(year, month, day);
  return year > 0 &&
      date.year == year &&
      date.month == month &&
      date.day == day;
}

bool _sgdNumberOrStep(String value, int minimum, int maximum) {
  if (value == 'up' || value == 'down') return true;
  if (!_sgdUnsigned.hasMatch(value)) return false;
  final number = int.tryParse(value, radix: 10);
  return number != null && number >= minimum && number <= maximum;
}

bool _sgdAuthentication(String value, {required bool requiredFields}) {
  final fields = value.split(' ');
  if (fields.length > 3 || !_sgdHost.hasMatch(fields.first)) return false;
  return !requiredFields ||
      fields.length == 3 && fields[1].isNotEmpty && fields[2].isNotEmpty;
}

bool _sgdIsUrl(String value, Set<String> schemes, {bool defaultHttp = false}) {
  if (_sgdUriSpace.hasMatch(value)) return false;
  final source = defaultHttp && !value.contains('://')
      ? 'http://$value'
      : value;
  final uri = Uri.tryParse(source);
  return uri != null &&
      schemes.contains(uri.scheme) &&
      uri.host.isNotEmpty &&
      uri.port > 0 &&
      uri.port <= 65535;
}
