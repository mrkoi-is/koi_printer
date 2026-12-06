import 'dart:convert';
import 'dart:typed_data';

import 'package:koi_printer_command/src/encoding/koi_gbk_table.dart';

/// Strict GBK codec. ASCII has no table initialization; CJK uses packed
/// records.
const koiGbk = KoiGbkEncoding();

/// Portable GBK encoding without large executable map-literal initializers.
class KoiGbkEncoding extends Encoding {
  /// Creates the stateless codec.
  const KoiGbkEncoding();
  @override
  String get name => 'gbk';
  @override
  Converter<String, List<int>> get encoder => const _GbkEncoder();
  @override
  Converter<List<int>, String> get decoder => const _GbkDecoder();
}

final _encodeMap = <int, int>{};
final _decodeMap = <int, int>{};
void _load() {
  if (_encodeMap.isNotEmpty) return;
  final data = ByteData.sublistView(base64.decode(koiPackedGbk));
  for (var i = 0; i < data.lengthInBytes; i += 4) {
    final rune = data.getUint16(i);
    final encoded = data.getUint16(i + 2);
    _encodeMap[rune] = encoded;
    _decodeMap[encoded] = rune;
  }
}

class _GbkEncoder extends Converter<String, List<int>> {
  const _GbkEncoder();
  @override
  List<int> convert(String input) {
    final output = <int>[];
    for (final rune in input.runes) {
      if (rune < 128) {
        output.add(rune);
        continue;
      }
      _load();
      final encoded = _encodeMap[rune];
      if (encoded == null) {
        throw FormatException(
          'Character U+${rune.toRadixString(16)} is not representable in GBK',
        );
      }
      output.addAll([encoded >> 8, encoded & 255]);
    }
    return output;
  }
}

class _GbkDecoder extends Converter<List<int>, String> {
  const _GbkDecoder();
  @override
  String convert(List<int> input) {
    final output = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final byte = input[i];
      if (byte < 0 || byte > 255) {
        throw const FormatException('Invalid byte in GBK');
      }
      if (byte < 128) {
        output.writeCharCode(byte);
        continue;
      }
      if (i + 1 >= input.length) {
        throw const FormatException('Truncated GBK character');
      }
      final tail = input[++i];
      if (tail < 0 || tail > 255) {
        throw const FormatException('Invalid GBK trailing byte');
      }
      _load();
      final rune = _decodeMap[(byte << 8) | tail];
      if (rune == null) throw const FormatException('Invalid GBK character');
      output.writeCharCode(rune);
    }
    return output.toString();
  }
}
