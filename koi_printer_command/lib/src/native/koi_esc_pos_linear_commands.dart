part of 'koi_native_commands.dart';

enum _EscLinearFamily {
  upcA(65, 'UPC-A', '12345678901'),
  upcE(66, 'UPC-E', '123456'),
  ean13(67, 'EAN-13', '123456789012'),
  ean8(68, 'EAN-8', '1234567'),
  code39(69, 'Code 39', 'ABC123'),
  itf(70, 'ITF', '123456'),
  codabar(71, 'Codabar', 'A123B'),
  code93(72, 'Code 93', 'ABC123'),
  code128(73, 'Code 128', '{BABC123'),
  gs1Code128(74, 'GS1-128', '(01)9501234567890*'),
  dataBarOmnidirectional(75, 'GS1 DataBar 全向', '2001234567890'),
  dataBarTruncated(76, 'GS1 DataBar 截短', '2001234567890'),
  dataBarLimited(77, 'GS1 DataBar 限定', '1501234567890'),
  dataBarExpanded(78, 'GS1 DataBar 扩展', '(01)90012345678908'),
  code128Auto(79, 'Code 128 自动选集', 'ABC123');

  const _EscLinearFamily(this.mode, this.label, this.sample);

  final int mode;

  final String label;
  final String sample;
}

// Modes 0–6 reuse the first seven families with a NUL terminator
// instead of an explicit byte count.
final Map<int, _EscLinearFamily> _escLinearModes = {
  for (final family in _EscLinearFamily.values.take(7))
    family.mode - 65: family,
  for (final family in _EscLinearFamily.values) family.mode: family,
};
final _escCodabarData = RegExp(
  r'^(?:[A-D][0-9$+./:-]*[A-D]|[a-d][0-9$+./:-]*[a-d])$',
);
final _escDataBarPrefix = RegExp(r'^(?:\{?\()?[0-9]{2}');

bool _isEscBarcodeDigit(int byte) => byte >= 0x30 && byte <= 0x39;

bool _fitsEscCode128Set(int codeSet, int byte) => switch (codeSet) {
  0x41 => byte <= 0x5f,
  0x42 => byte >= 0x20 && byte <= 0x7f,
  _ => _isEscBarcodeDigit(byte),
};

bool _escCode128Data(List<int> bytes) {
  const escape = 0x7b;
  const setA = 0x41;
  const setB = 0x42;
  const setC = 0x43;
  if (bytes.length < 2 ||
      bytes[0] != escape ||
      bytes[1] < setA ||
      bytes[1] > setC) {
    return false;
  }
  var codeSet = bytes[1];
  var halfPair = false;
  var symbols = 0;
  for (var index = 2; index < bytes.length; index++) {
    final byte = bytes[index];
    if (byte == escape) {
      if (halfPair || ++index == bytes.length) return false;
      final token = bytes[index];
      if (token >= setA && token <= setC) {
        codeSet = token;
      } else if (token == 0x31 ||
          (token >= 0x32 && token <= 0x34 && codeSet != setC)) {
        symbols++;
      } else if (token == 0x53 && codeSet != setC) {
        final other = codeSet == setA ? setB : setA;
        if (++index == bytes.length ||
            !_fitsEscCode128Set(other, bytes[index])) {
          return false;
        }
        if (bytes[index] == escape &&
            (++index == bytes.length || bytes[index] != escape)) {
          return false;
        }
        symbols++;
      } else if (token == escape && codeSet == setB) {
        symbols++;
      } else {
        return false;
      }
    } else {
      if (!_fitsEscCode128Set(codeSet, byte)) return false;
      if (codeSet == setC) halfPair = !halfPair;
      if (!halfPair) symbols++;
    }
  }
  return !halfPair && symbols != 0;
}

bool _escGs1Data(List<int> data, {required bool expanded}) {
  if (data.length < 2) return false;
  if (expanded &&
      !_escDataBarPrefix.hasMatch(ascii.decode(data, allowInvalid: true))) {
    return false;
  }
  for (var index = 0; index < data.length; index++) {
    final byte = data[index];
    if (byte == 0x7b) {
      if (++index == data.length) return false;
      final token = data[index];
      if (expanded) {
        if (!const {0x31, 0x28, 0x29}.contains(token)) return false;
      } else if (!const {0x31, 0x33, 0x28, 0x29, 0x2a, 0x7b}.contains(token)) {
        return false;
      }
    } else if (expanded) {
      if (!(byte >= 32 && byte <= 34 ||
          byte >= 37 && byte <= 63 ||
          byte >= 65 && byte <= 90 ||
          byte == 95 ||
          byte >= 97 && byte <= 122)) {
        return false;
      }
    } else if (byte > 0x7f) {
      return false;
    }
  }
  return true;
}

bool _escLinearData(
  _EscLinearFamily family,
  List<int> data, {
  required bool counted,
}) {
  final length = data.length;
  if (length == 0 || (counted && length > 255)) return false;
  final digits = data.every(_isEscBarcodeDigit);
  return switch (family) {
    _EscLinearFamily.upcA => digits && (length == 11 || length == 12),
    _EscLinearFamily.upcE =>
      digits &&
          (length == 6 ||
              (const {7, 8, 11, 12}.contains(length) && data.first == 0x30)),
    _EscLinearFamily.ean13 => digits && (length == 12 || length == 13),
    _EscLinearFamily.ean8 => digits && (length == 7 || length == 8),
    _EscLinearFamily.code39 =>
      KoiLayoutPlanner.escPosCode39Data(latin1.decode(data)) != null,
    _EscLinearFamily.itf => digits && length.isEven,
    _EscLinearFamily.codabar => _escCodabarData.hasMatch(latin1.decode(data)),
    _EscLinearFamily.code93 => data.every((byte) => byte <= 0x7f),
    _EscLinearFamily.code128 => _escCode128Data(data),
    _EscLinearFamily.gs1Code128 => _escGs1Data(data, expanded: false),
    _EscLinearFamily.dataBarOmnidirectional ||
    _EscLinearFamily.dataBarTruncated => digits && length == 13,
    _EscLinearFamily.dataBarLimited =>
      digits && length == 13 && data.first <= 0x31,
    _EscLinearFamily.dataBarExpanded => _escGs1Data(data, expanded: true),
    _EscLinearFamily.code128Auto => true,
  };
}

KoiNativeCommand _escLinearBarcode([int? mode]) {
  final selected = mode ?? 73;
  final example = _escLinearModes[selected]!;
  return _escControl(
    mode == null ? 'GS k' : 'GS k <m=$mode>',
    mode == null ? '打印原生一维条码' : '打印 ${example.label} 条码',
    const [0x1d, 0x6b],
    arguments: [
      if (mode == null)
        KoiNativeArgument._choice(
          '码制编号',
          _escLinearModes.keys.map((m) => '$m').toList(),
          '$selected',
        ),
      if (mode == null || selected >= 72 && selected <= 74 || selected == 79)
        KoiNativeArgument._hex(
          '条码字节（十六进制）',
          ascii
              .encode(example.sample)
              .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
              .join(' '),
          (min: 1, max: mode == null ? 0x7fffffff : 255),
        )
      else
        KoiNativeArgument._text(
          '条码内容',
          example.sample,
          _ArgumentWire.text,
          selected < 65 ? null : 255,
        ),
    ],
    encode: (values) {
      final type = mode ?? int.parse(values.first);
      final payload = mode == null || type >= 72 && type <= 74 || type == 79
          ? _decodeHex(values.last)
          : ascii.encode(values.last);
      final family = _escLinearModes[type]!;
      if (!_escLinearData(family, payload, counted: type >= 65)) {
        throw FormatException(
          'GS k 的数据格式或长度不符合 ${family.label}',
        );
      }
      return (BytesBuilder(copy: false)
            ..add([0x1d, 0x6b, type, if (type >= 65) payload.length])
            ..add(payload)
            ..add(type < 65 ? const [0] : const []))
          .takeBytes();
    },
  );
}

final _escPosLinearCommands = <KoiNativeCommand>[
  _escLinearBarcode(),
  for (final mode in _escLinearModes.keys) _escLinearBarcode(mode),
];
