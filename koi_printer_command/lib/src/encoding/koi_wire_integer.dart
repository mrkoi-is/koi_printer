/// Encodes an unsigned protocol field, rejecting values that would truncate.
List<int> koiUnsignedLittleEndian(int value, int byteCount) {
  var remaining = value;
  final bytes = <int>[];
  for (var index = 0; index < byteCount; index++) {
    bytes.add(remaining % 256);
    remaining ~/= 256;
  }
  if (value < 0 || remaining != 0) {
    throw const FormatException('Integer exceeds protocol field capacity');
  }
  return bytes;
}
