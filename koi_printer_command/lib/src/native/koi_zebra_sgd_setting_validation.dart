part of 'koi_native_commands.dart';

final _sgdZplMnemonic = RegExp(r'^[\x21-\x7e][A-Za-z][A-Za-z0-9]$');
final _sgdPanelLine = RegExp(r'^[A-Za-z0-9 ]+$');
final _sgdWmlCard = RegExp(r'^[^#]+\.[Ww][Mm][Ll]#[^#\s]+$');
final _sgdPositiveInteger = RegExp(r'^0*[1-9][0-9]*$');
final _sgdMqttTenant = RegExp(r'^[^ +#/$]+$');
final _sgdAvalancheProperty = RegExp(r'^[A-Za-z0-9_.-]+=.*$');
final _sgdZbiVariable = RegExp(r'^[A-Za-z][A-Za-z0-9_.]*(?:[$%!#&])?$');
final _sgdZbiProgram = RegExp(
  r'^(?:[A-Za-z]:)?[^:*?<>|]+\.ba[sz]$',
  caseSensitive: false,
);
final _sgdAfhMap = RegExp(r'^[0-9a-fA-F]{20}$');
final _sgdEvenHex = RegExp(r'^(?:[0-9a-fA-F]{2})+$');
final _sgdRfidProfile = RegExp(r'^[A-Za-z0-9_-]{1,8}(?:\.[Rr][Pp][Ff])?$');
final _sgdDhcpVariable = RegExp(r'^<[A-Za-z0-9_.-]{1,128}>$');
final _sgdHostLabel = RegExp(r'^[A-Za-z0-9-]{1,63}$');
final _sgdNumericHost = RegExp(r'^[0-9.]+$');
final _sgdChannelMask = RegExp(r'^0[xX][0-9A-Fa-f]{1,4}$');
final _sgdCountry = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ./,_()-]*$');

const _sgdTzName = '(?:[A-Za-z]{3,}|<[A-Za-z0-9+-]{3,}>)';
const _sgdTzOffset =
    '[+-]?(?:[0-9]|[01][0-9]|2[0-4])(?::[0-5][0-9](?::[0-5][0-9])?)?';
const _sgdTzTransition =
    r'(?:M(?:[1-9]|1[0-2])\.[1-5]\.[0-6]'
    '|J(?:[1-9][0-9]?|[12][0-9]{2}|3[0-5][0-9]|36[0-5])'
    '|(?:[0-9][0-9]?|[12][0-9]{2}|3[0-5][0-9]|36[0-5]))';
const _sgdTzTransitionTime =
    '(?:/[+-]?(?:[0-9]{1,2}|1[0-5][0-9]|16[0-7])'
    '(?::[0-5][0-9](?::[0-5][0-9])?)?)?';
final _sgdPosixTimezone = RegExp(
  '^$_sgdTzName$_sgdTzOffset'
  '(?:$_sgdTzName(?:$_sgdTzOffset)?'
  '(?:,$_sgdTzTransition$_sgdTzTransitionTime'
  ',$_sgdTzTransition$_sgdTzTransitionTime)?)?'
  r'$',
);
const _sgdSignedInteger = '[+-]?[0-9]+';
const _sgdSignedDouble =
    r'[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?';
final _sgdIntegerRange = RegExp('^($_sgdSignedInteger)-($_sgdSignedInteger)\$');
final _sgdDoubleRange = RegExp('^($_sgdSignedDouble)-($_sgdSignedDouble)\$');
final _sgdFiniteDouble = RegExp('^$_sgdSignedDouble\$');

const _sgdSyslogSeverities = {
  'emerg',
  'alert',
  'crit',
  'err',
  'warning',
  'notice',
  'info',
  'debug',
};
const _sgdWirelessChannelChoices = {
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '10',
  '11',
  '36',
  '40',
  '44',
  '48',
  '52',
  '56',
  '60',
  '64',
  '100',
  '104',
  '108',
  '112',
  '116',
  '132',
  '136',
  '140',
};

bool _sgdIsOverrideCommand(String value) {
  if (value == 'device.command_override.clear') return false;
  return _sgdZplMnemonic.hasMatch(value) ||
      value.contains('.') && KoiNativeArgument._variable.hasMatch(value);
}

bool _sgdIsSyslog(String value) {
  final entries = value.endsWith(';')
      ? value.substring(0, value.length - 1)
      : value;
  return _sgdIsList(entries, ';', 500, (entry) {
    final fields = entry.split(',');
    return fields.length == 2 &&
        _sgdSyslogSeverities.contains(fields.first) &&
        (fields.last == 'local' || _sgdIsIp(fields.last));
  });
}

enum _SgdUserVariableType {
  string,
  integer,
  double,
  choices,
  upDownChoices,
  upDownInteger,
  upDownDouble,
}

final Map<String, _SgdUserVariableType> _sgdUserVariableTypes = {
  for (final type in _SgdUserVariableType.values) type.name.toUpperCase(): type,
};

bool _sgdIsUserVariable(List<String> fields, {required bool create}) {
  final name = fields[0];
  final type = _sgdUserVariableTypes[fields[1]]!;
  final range = fields[2];
  if (name.isEmpty || name.length > 64) return false;
  final defaultValue = create ? fields[3] : null;
  return switch (type) {
    _SgdUserVariableType.choices || _SgdUserVariableType.upDownChoices =>
      !create && range.isEmpty ||
          range.isNotEmpty &&
              range.split(',').every((choice) => choice.isNotEmpty) &&
              (!create || range.split(',').contains(defaultValue)),
    _SgdUserVariableType.string => _sgdUserVariableInRange(
      range,
      defaultValue?.length,
      _sgdIntegerRange,
      int.tryParse,
      0,
      1024,
      0,
    ),
    _SgdUserVariableType.integer || _SgdUserVariableType.upDownInteger =>
      (defaultValue == null ||
              defaultValue.isEmpty ||
              int.tryParse(defaultValue, radix: 10) != null) &&
          _sgdUserVariableInRange(
            range,
            !create ? null : int.tryParse(defaultValue!, radix: 10) ?? 0,
            _sgdIntegerRange,
            int.tryParse,
            -32768,
            32767,
            -2147483648,
            maximum: 4294967295,
          ),
    _SgdUserVariableType.double || _SgdUserVariableType.upDownDouble =>
      (defaultValue == null ||
              defaultValue.isEmpty ||
              _sgdFiniteDouble.hasMatch(defaultValue)) &&
          _sgdUserVariableInRange(
            range,
            !create ? null : double.tryParse(defaultValue!) ?? 0,
            _sgdDoubleRange,
            double.tryParse,
            -32768,
            32767,
            -1.7e308,
            maximum: 1.7e308,
          ),
  };
}

bool _sgdUserVariableInRange(
  String range,
  num? initial,
  RegExp pattern,
  num? Function(String) parse,
  num defaultMin,
  num defaultMax,
  num minimum, {
  num? maximum,
}) {
  final num? lower;
  final num? upper;
  if (range.isEmpty) {
    lower = defaultMin;
    upper = defaultMax;
  } else {
    final match = pattern.firstMatch(range);
    if (match == null) return false;
    lower = parse(match[1]!);
    upper = parse(match[2]!);
  }
  if (lower == null ||
      upper == null ||
      !lower.isFinite ||
      !upper.isFinite ||
      lower < minimum ||
      lower > upper ||
      (maximum != null && upper > maximum)) {
    return false;
  }
  return initial == null ||
      initial.isFinite && initial >= lower && initial <= upper;
}

bool _sgdIsDhcpFormat(String value, {required bool hostOnly}) =>
    value.isEmpty ||
    _sgdDhcpVariable.hasMatch(value) ||
    (hostOnly ? _sgdAlphanumeric.hasMatch(value) : _sgdIsDnsName(value));

bool _sgdIsDnsName(String value) {
  final fqdn = value.endsWith('.')
      ? value.substring(0, value.length - 1)
      : value;
  return fqdn.length <= 253 &&
      fqdn
          .split('.')
          .every(
            (part) =>
                _sgdHostLabel.hasMatch(part) &&
                !part.startsWith('-') &&
                !part.endsWith('-'),
          );
}

bool _sgdIsIpv6(String value) => _sgdIpv6Bytes(value) != null;

List<int>? _sgdIpv6Bytes(String value) {
  if (!value.contains(':')) return null;
  try {
    return Uri.parseIPv6Address(value);
  } on FormatException {
    return null;
  }
}

bool _sgdIsIp(String value) => _sgdIsIpv4(value) || _sgdIsIpv6(value);

bool _sgdIsNetworkHost(String value) =>
    _sgdIsIp(value) || !_sgdNumericHost.hasMatch(value) && _sgdIsDnsName(value);

// P1134473-11EN, p. 903: the omitted MQTT port defaults to 8883.
// Uri.port itself is zero for an unknown scheme without a port.
bool _sgdIsMqttAddress(String value) {
  if (_sgdUriSpace.hasMatch(value) || value.contains(r'\')) return false;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'mqtts' ||
      !uri.hasAuthority ||
      uri.hasFragment ||
      uri.hasQuery ||
      uri.userInfo.isNotEmpty ||
      !_sgdIsNetworkHost(uri.host)) {
    return false;
  }
  final authority = value.substring('mqtts://'.length).split('/').first;
  return !authority.contains('@') &&
      !RegExp(r':0*$').hasMatch(authority) &&
      (!uri.hasPort || uri.port >= 1 && uri.port <= 65535);
}

bool _sgdIsIpv6Network(String value) {
  final fields = value.split('/');
  if (fields.length > 2 || !_sgdIsIpv6(fields.first)) return false;
  if (fields.length == 1) return true;
  final length = fields.last;
  return _sgdUnsigned.hasMatch(length) &&
      (int.tryParse(length, radix: 10) ?? 129) <= 128;
}

bool _sgdIsList(
  String value,
  String separator,
  int maximum,
  bool Function(String) accepts,
) {
  if (value.isEmpty) return true;
  final entries = value.split(separator);
  return entries.length <= maximum &&
      entries.every(
        (entry) => entry.trim().isNotEmpty && accepts(entry.trim()),
      );
}

bool _sgdIsAddressFilter(String value) => _sgdIsList(value, ',', 128, (entry) {
  final ends = entry.split('-').map((address) => address.trim()).toList();
  if (ends.length == 1) return _sgdIsIp(ends.single);
  if (ends.length != 2) return false;
  final first = _sgdIpBytes(ends[0]);
  final last = _sgdIpBytes(ends[1]);
  if (first == null || last == null || first.length != last.length) {
    return false;
  }
  for (var i = 0; i < first.length; i++) {
    if (first[i] != last[i]) return first[i] < last[i];
  }
  return true;
});

List<int>? _sgdIpBytes(String value) => _sgdIsIpv4(value)
    ? value.split('.').map(int.parse).toList()
    : _sgdIpv6Bytes(value);

bool _sgdIsRfidPosition(String value) {
  if (_sgdUnsigned.hasMatch(value) || value == 'up' || value == 'down') {
    return true;
  }
  if (value.length < 2) return false;
  final distance = value.substring(1);
  if (!_sgdUnsigned.hasMatch(distance)) return false;
  final number = int.tryParse(distance, radix: 10);
  if (number == null) return false;
  return switch (value[0]) {
    'F' => number <= 999,
    'B' => number <= 30,
    _ => false,
  };
}
