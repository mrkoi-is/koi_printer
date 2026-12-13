/*
 * Copyright (C) 2020, David PHAM-VAN <dev.nfet.net@gmail.com>
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import 'package:koi_printer_command/src/model/koi_types.dart';

const _code93Direct = r'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. $/+%';
const _code93ZplSymbols = "$_code93Direct&'()";
const _code93StartStop = 47;
// The least significant bit is the leftmost module in these nine-bit symbols.
const _code93Bits = [
  0x51,
  0x25,
  0x45,
  0x85,
  0x29,
  0x49,
  0x89,
  0x15,
  0x91,
  0xa1,
  0x2b,
  0x4b,
  0x8b,
  0x53,
  0x93,
  0xa3,
  0x2d,
  0x4d,
  0x8d,
  0x59,
  0xb1,
  0x35,
  0x65,
  0xc5,
  0x69,
  0xd1,
  0x5b,
  0x9b,
  0x6b,
  0xcb,
  0xd3,
  0xb3,
  0x6d,
  0xcd,
  0xd9,
  0xb9,
  0xe9,
  0x57,
  0x97,
  0xa7,
  0xed,
  0xdd,
  0xeb,
  0xc9,
  0xb7,
  0xd7,
  0x99,
  0xf5,
];

// Each bit selects a wide run, starting with the first dark bar. These masks
// represent the standard symbol patterns in barcode 2.2.9.
const _code39Symbols = r'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. $/+%*';
const _code39WideRuns = [
  0x58,
  0x109,
  0x10c,
  0xd,
  0x118,
  0x19,
  0x1c,
  0x148,
  0x49,
  0x4c,
  0x121,
  0x124,
  0x25,
  0x130,
  0x31,
  0x34,
  0x160,
  0x61,
  0x64,
  0x70,
  0x181,
  0x184,
  0x85,
  0x190,
  0x91,
  0x94,
  0x1c0,
  0xc1,
  0xc4,
  0xd0,
  0x103,
  0x106,
  0x7,
  0x112,
  0x13,
  0x16,
  0x142,
  0x43,
  0x46,
  0x2a,
  0x8a,
  0xa2,
  0xa8,
  0x52,
];
const _codabarSymbols = r'0123456789-$:/.+ABCD';
const _codabarWideRuns = [
  0x60,
  0x30,
  0x48,
  0x3,
  0x24,
  0x21,
  0x42,
  0x12,
  0x6,
  0x9,
  0x18,
  0xc,
  0x51,
  0x45,
  0x15,
  0x54,
  0x2c,
  0x4a,
  0x68,
  0x38,
];
const _itfWideRuns = [
  0xc,
  0x11,
  0x12,
  0x3,
  0x14,
  0x5,
  0x6,
  0x18,
  0x9,
  0xa,
];

final _code39Data = RegExp(r'^[0-9A-Z .$/+%\-]+$');
final _codabarData = RegExp(r'^[A-Da-d][0-9$+\-./:]*[A-Da-d]$');
final _itfData = RegExp(r'^\d+$');

/// Alternating ink and gap widths, starting with ink and excluding quiet zones.
///
/// Uses physical dot widths for Code39, Code93, ITF, and Codabar. Code39 and
/// Code93 include start and stop patterns. Codabar data includes its endpoints.
/// Unsupported symbologies, payloads, or dimensions return an empty list.
List<int> koiBinaryBarcodeRuns(
  KoiBarcodeType type,
  String data, {
  required int narrow,
  required int wide,
}) {
  if (narrow <= 0 || wide <= 0) return const [];

  final runs = switch (type) {
    KoiBarcodeType.code39 when _code39Data.hasMatch(data) => _spacedBarcodeRuns(
      '*$data*',
      _code39Symbols,
      _code39WideRuns,
      9,
      narrow,
      wide,
    ),
    KoiBarcodeType.codabar when _codabarData.hasMatch(data) =>
      _spacedBarcodeRuns(
        data.toUpperCase(),
        _codabarSymbols,
        _codabarWideRuns,
        7,
        narrow,
        wide,
      ),
    KoiBarcodeType.itf when data.length.isEven && _itfData.hasMatch(data) =>
      _itfRuns(data, narrow, wide),
    KoiBarcodeType.code93 when _code93CanEncode(data) => _code93Runs(
      data,
      narrow,
    ),
    _ => null,
  };
  return runs?.toList(growable: false) ?? const [];
}

bool _code93CanEncode(String data) =>
    data.isNotEmpty && data.codeUnits.every((byte) => byte <= 127);

/// Converts Code93 Full ASCII into the printable shift pairs used by ZPL.
String koiZplCode93Data(String data) {
  if (!_code93CanEncode(data)) {
    throw const FormatException('Code 93 requires non-empty 7-bit ASCII data');
  }
  return String.fromCharCodes(
    _code93Values(data).map(_code93ZplSymbols.codeUnitAt),
  );
}

Iterable<int> _code93Values(String data) sync* {
  for (final byte in data.codeUnits) {
    final direct = _code93Direct.indexOf(String.fromCharCode(byte));
    if (direct >= 0) {
      yield direct;
      continue;
    }
    // The second codeword is A–Z (indices 10–35). The first codeword is
    // one of the four shifts ($), (%), (/), and (+).
    final (shift, letter) = switch (byte) {
      0 => (44, 20), // NUL is (%)U.
      <= 26 => (43, byte - 1),
      <= 31 => (44, byte - 27),
      <= 44 => (45, byte - 33),
      58 => (45, 25),
      <= 63 => (44, byte - 54),
      64 => (44, 21),
      <= 95 => (44, byte - 81),
      96 => (44, 22),
      <= 122 => (46, byte - 97),
      _ => (44, byte - 108),
    };
    yield shift;
    yield 10 + letter;
  }
}

int _code93Checksum(List<int> values, int weights) {
  var sum = 0;
  for (final (index, value) in values.reversed.indexed) {
    sum += value * (index % weights + 1);
  }
  return sum % 47;
}

Iterable<int> _code93Runs(String data, int narrow) sync* {
  final values = _code93Values(data).toList();
  values.add(_code93Checksum(values, 20));
  values.add(_code93Checksum(values, 15));
  for (final value in [_code93StartStop, ...values, _code93StartStop]) {
    final bits = _code93Bits[value];
    var ink = 1;
    var modules = 0;
    for (var bit = 0; bit < 9; bit++) {
      final next = (bits >> bit) & 1;
      if (next != ink) {
        yield modules * narrow;
        modules = 0;
        ink = next;
      }
      modules++;
    }
    yield modules * narrow;
  }
  yield narrow; // Termination bar.
}

Iterable<int> _spacedBarcodeRuns(
  String data,
  String alphabet,
  List<int> masks,
  int runsPerSymbol,
  int narrow,
  int wide,
) sync* {
  for (var i = 0; i < data.length; i++) {
    if (i != 0) yield narrow;
    final mask = masks[alphabet.indexOf(data[i])];
    for (var run = 0; run < runsPerSymbol; run++) {
      yield _runWidth(mask, run, narrow, wide);
    }
  }
}

Iterable<int> _itfRuns(String data, int narrow, int wide) sync* {
  for (var i = 0; i < 4; i++) {
    yield narrow;
  }
  for (var i = 0; i < data.length; i += 2) {
    final bars = _itfWideRuns[data.codeUnitAt(i) - 48];
    final spaces = _itfWideRuns[data.codeUnitAt(i + 1) - 48];
    for (var run = 0; run < 5; run++) {
      yield _runWidth(bars, run, narrow, wide);
      yield _runWidth(spaces, run, narrow, wide);
    }
  }
  yield wide;
  yield narrow;
  yield narrow;
}

int _runWidth(int mask, int run, int narrow, int wide) =>
    (mask & (1 << run)) == 0 ? narrow : wide;
