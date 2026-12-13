import 'dart:math' as math;

/// Smallest square Model 1 symbol for automatic numeric/alphanumeric/byte
/// segments. TSPL uses Model 1 when the QRCODE model argument is omitted.
int? koiTsplQrModules(
  List<int> payload,
  String ecc, {
  bool structuredAppend = false,
}) {
  final byteCapacity = _byteCapacity[ecc];
  if (byteCapacity == null ||
      payload.isEmpty ||
      payload.length > _numericCapacity[ecc]!) {
    return null;
  }

  // Treat the encoded non-ASCII payload as bytes. A code-page byte sequence
  // does not by itself establish that the firmware will use QR Kanji mode.
  final ascii = payload.every((byte) => byte < 128);
  for (final wideCount in [false, true]) {
    final byteCountBits = wideCount ? 16 : 8;
    final required = ascii
        ? _autoBits(payload, wideCount)
        : 4 + byteCountBits + payload.length * 8;
    final first = wideCount ? 9 : 0;
    final end = wideCount ? 14 : 9;
    for (var index = first; index < end; index++) {
      // One more byte cannot fit. The remaining high bits after a maximum
      // byte segment are used as padding in the Model 1 capacity table.
      final bits = 4 + byteCountBits + byteCapacity[index] * 8;
      if (required + (structuredAppend ? 20 : 0) <= bits) {
        return 21 + 4 * index;
      }
    }
  }
  return null;
}

/// Maximum payload and segment header bits for QR Model 1 version 14.
int koiQrModel1DataBits(String ecc) => 20 + _byteCapacity[ecc]!.last * 8;

// Per-version maximum byte payloads from SATO S84ex/S86ex Programming
// Reference, QR code data size table (Model 1). TSC's QRCODE table confirms
// the Version 14-L ceiling.
const _byteCapacity = {
  'L': [17, 34, 55, 78, 106, 134, 168, 206, 244, 287, 333, 381, 429, 486],
  'M': [14, 28, 42, 58, 80, 104, 130, 158, 184, 219, 253, 289, 329, 365],
  'Q': [11, 22, 34, 48, 66, 84, 106, 126, 154, 180, 205, 241, 273, 307],
  'H': [7, 14, 22, 32, 44, 56, 70, 85, 100, 121, 142, 162, 189, 207],
};

const _numericCapacity = {'L': 1167, 'M': 877, 'Q': 738, 'H': 498};
const _alphanumeric = r'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:';

// Find the cheapest segmentation of the emitted ASCII. Use one table for
// Versions 1–9 and one for Versions 10–14, which have longer count fields.
int _autoBits(List<int> bytes, bool wideCount) {
  const infinity = 1 << 30;
  final costs = List<int>.filled(bytes.length + 1, infinity)..first = 0;
  final byteLimit = wideCount ? bytes.length : 255;
  for (var start = 0; start < bytes.length; start++) {
    final byteEnd = math.min(bytes.length, start + byteLimit);
    for (var end = start + 1; end <= byteEnd; end++) {
      final bits = 4 + (wideCount ? 16 : 8) + (end - start) * 8;
      costs[end] = math.min(costs[end], costs[start] + bits);
    }
    var numeric = true;
    for (var end = start + 1; end <= bytes.length; end++) {
      final value = bytes[end - 1];
      if (!_alphanumeric.contains(String.fromCharCode(value))) break;
      final length = end - start;
      if (length < (wideCount ? 2048 : 512)) {
        final bits = 4 + (wideCount ? 11 : 9) + (length * 11 + 1) ~/ 2;
        costs[end] = math.min(costs[end], costs[start] + bits);
      }
      numeric = numeric && value >= 48 && value <= 57;
      if (numeric && length < (wideCount ? 4096 : 1024)) {
        final bits = 4 + (wideCount ? 12 : 10) + (length * 10 + 2) ~/ 3;
        costs[end] = math.min(costs[end], costs[start] + bits);
      }
    }
  }
  return costs.last;
}
