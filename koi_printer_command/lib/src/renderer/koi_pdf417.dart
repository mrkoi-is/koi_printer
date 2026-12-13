part of 'koi_zpl_renderer.dart';

const _pdf417Prime = 929;

List<Uint8List> _pdf417Rows(
  List<int> bytes, {
  required int columns,
  required int rows,
  required int errorLevel,
}) {
  final correctionCount = 1 << (errorLevel + 1);
  final dataCapacity = columns * rows - correctionCount;
  final words = <int>[dataCapacity, ..._pdf417ByteWords(bytes)];
  words.addAll(List.filled(dataCapacity - words.length, 900));
  words.addAll(_pdf417Correction(words, correctionCount));

  final rowGroup = (rows - 1) ~/ 3;
  final rowError = errorLevel * 3 + (rows - 1) % 3;
  final columnIndicator = columns - 1;
  final width = (columns + 4) * 17 + 1;
  return List.generate(rows, (index) {
    final cluster = index % 3;
    final base = (index ~/ 3) * 30;
    final (left, right) = switch (cluster) {
      0 => (rowGroup, columnIndicator),
      1 => (rowError, rowGroup),
      _ => (columnIndicator, rowError),
    };
    final patterns = _pdf417Patterns[cluster];
    final dots = Uint8List(width);
    var x = 0;
    void append(int pattern, int bits) {
      for (var bit = bits - 1; bit >= 0; bit--) {
        dots[x++] = (pattern >> bit) & 1;
      }
    }

    append(0x1fea8, 17);
    append(patterns[base + left], 17);
    for (var column = 0; column < columns; column++) {
      append(patterns[words[index * columns + column]], 17);
    }
    append(patterns[base + right], 17);
    append(0x3fa29, 18);
    return dots;
  }, growable: false);
}

// A byte-compacted representation fits the conservative one-word-per-byte
// sizing used by the ZPL emitter without relying on firmware compaction.
Iterable<int> _pdf417ByteWords(List<int> bytes) sync* {
  final groups = bytes.length ~/ 6;
  yield bytes.length % 6 == 0 ? 924 : 901;
  final words = List<int>.filled(5, 0);
  for (var group = 0; group < groups; group++) {
    // Six bytes fit in a JavaScript integer. Arithmetic keeps all 48 bits
    // when this Dart code is compiled to JavaScript for the editor.
    var value = 0;
    for (var i = group * 6; i < group * 6 + 6; i++) {
      value = value * 256 + bytes[i];
    }
    for (var i = words.length - 1; i >= 0; i--) {
      words[i] = value % 900;
      value ~/= 900;
    }
    yield* words;
  }
  yield* bytes.skip(groups * 6);
}

List<int> _pdf417Correction(List<int> words, int count) {
  // Generate the Reed–Solomon polynomial with roots 3^1 through 3^count in
  // GF(929). Coefficients are stored in ascending order of degree.
  var polynomial = [1];
  var root = 1;
  for (var i = 0; i < count; i++) {
    root = (root * 3) % _pdf417Prime;
    final next = List<int>.filled(polynomial.length + 1, 0);
    for (var j = 0; j < polynomial.length; j++) {
      next[j] = (next[j] - root * polynomial[j]) % _pdf417Prime;
      next[j + 1] = polynomial[j];
    }
    polynomial = next;
  }

  final remainder = List<int>.filled(count, 0);
  for (final word in words) {
    final leading = (word + remainder.first) % _pdf417Prime;
    for (var i = 0; i < count; i++) {
      final next = i + 1 < count ? remainder[i + 1] : 0;
      remainder[i] =
          (next - leading * polynomial[count - i - 1]) % _pdf417Prime;
    }
  }
  return [for (final word in remainder) (-word) % _pdf417Prime];
}
