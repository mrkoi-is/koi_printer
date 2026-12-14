part of 'koi_layout.dart';

/// Epson GS k, function B, m=73. Pairs and control sequences have different
/// wire lengths and symbol counts. Use one parse for validation and layout.
final class KoiEscPosCode128 {
  KoiEscPosCode128._(this.wire, this.caption, this._words);

  /// Payload including the initial set. The printer adds check and stop.
  final String wire;

  /// Human-readable text with control characters replaced by spaces.
  final String caption;
  final List<int> _words;

  /// Number of narrow modules, excluding quiet zones.
  int get modules => (_words.length + 1) * 11 + 13;

  /// Parses the printer's two-byte escapes and rejects incomplete sequences.
  /// Native forms require an explicit selector. Templates default to Code B.
  static KoiEscPosCode128? tryParse(String text, {bool requirePrefix = false}) {
    const a = 65;
    const b = 66;
    const c = 67;
    const escape = 123;
    final prefix = KoiLayoutPlanner.escPosCode128(text).prefix;
    if (prefix.isEmpty && (requirePrefix || text.startsWith('{'))) {
      return null;
    }
    final wire = prefix.isEmpty ? '{B$text' : text;
    if (wire.length < 3 || wire.length > 255) return null;
    final bytes = wire.codeUnits;
    var table = bytes[1];
    final words = [103 + table - a];
    final caption = StringBuffer();

    bool datum(int value, int active) {
      if (active == a ? value > 95 : value < 32 || value > 127) return false;
      words.add(value < 32 ? value + 64 : value - 32);
      caption.writeCharCode(value < 32 || value == 127 ? 32 : value);
      return true;
    }

    for (var i = 2; i < bytes.length; i++) {
      final byte = bytes[i];
      if (byte != escape) {
        if (table == c) {
          if (++i == bytes.length) return null;
          final second = bytes[i];
          if (byte < 48 || byte > 57 || second < 48 || second > 57) {
            return null;
          }
          words.add((byte - 48) * 10 + second - 48);
          caption
            ..writeCharCode(byte)
            ..writeCharCode(second);
        } else if (!datum(byte, table)) {
          return null;
        }
        continue;
      }
      if (++i == bytes.length) return null;
      final token = bytes[i];
      if (token >= a && token <= c) {
        // Keep redundant selectors on the wire for legacy native callers.
        // There is no same-set switch codeword, so preview it as a no-op.
        if (token == table) continue;
        table = token;
        words.add(101 - (token - a));
      } else if (token == escape && table == b) {
        datum(escape, b);
      } else if (token == 83 && table != c) {
        // SHIFT changes the alphabet for exactly one data character.
        if (++i == bytes.length) return null;
        final value = bytes[i];
        if (value == escape && (++i == bytes.length || bytes[i] != escape)) {
          return null;
        }
        words.add(98);
        if (!datum(value, table == a ? b : a)) return null;
      } else {
        final fnc = switch (token) {
          49 => 102,
          50 when table != c => 97,
          51 when table != c => 96,
          52 when table != c => table == a ? 101 : 100,
          _ => null,
        };
        if (fnc == null) return null;
        words.add(fnc);
        caption.write(' ');
      }
    }
    if (caption.isEmpty) return null;
    return KoiEscPosCode128._(wire, caption.toString(), words);
  }

  /// Alternating ink and gap widths, including check digit and stop pattern.
  List<int> runs(int narrow) {
    var sum = _words.first;
    for (var i = 1; i < _words.length; i++) {
      sum += i * _words[i];
    }
    return [
      for (final word in [..._words, sum % 103, 106])
        for (final digit in _patterns[word].codeUnits) (digit - 48) * narrow,
    ];
  }

  // ISO/IEC 15417 Code 128 module widths, indexed by symbol value 0..106.
  static const _widths =
      '212222 222122 222221 121223 121322 131222 122213 122312 132212 '
      '221213 221312 231212 112232 122132 122231 113222 123122 123221 '
      '223211 221132 221231 213212 223112 312131 311222 321122 321221 '
      '312212 322112 322211 212123 212321 232121 111323 131123 131321 '
      '112313 132113 132311 211313 231113 231311 112133 112331 132131 '
      '113123 113321 133121 313121 211331 231131 213113 213311 213131 '
      '311123 311321 331121 312113 312311 332111 314111 221411 431111 '
      '111224 111422 121124 121421 141122 141221 112214 112412 122114 '
      '122411 142112 142211 241211 221114 413111 241112 134111 111242 '
      '121142 121241 114212 124112 124211 411212 421112 421211 212141 '
      '214121 412121 111143 111341 131141 114113 114311 411113 411311 '
      '113141 114131 311141 411131 211412 211214 211232 2331112';
  static final List<String> _patterns = _widths.split(' ');
}
