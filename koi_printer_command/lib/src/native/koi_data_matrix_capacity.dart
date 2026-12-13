part of 'koi_native_commands.dart';

// FNC1 is distinct from a literal group separator inside the data.
const _dataMatrixFnc1 = 256;

enum _DataMatrixTripletMode { c40, text, x12 }

// Track the smallest number of occupied codewords at each boundary where
// encoding can continue in ASCII. A compacted segment starts with a latch.
// The fixed symbol capacity determines whether an end-of-symbol unlatch is
// implicit, so the same payload can take different paths at different sizes.
bool _dataMatrixFits(
  List<int> data,
  int capacity, {
  int prefixWords = 0,
}) {
  if (data.isEmpty) return prefixWords > 0 && prefixWords <= capacity;
  if (data.length > (capacity - prefixWords) * 2) return false;
  if (prefixWords + _dataMatrixAsciiWords(data, 0) <= capacity) return true;

  final costs = List.filled(data.length + 1, capacity + 1)..first = prefixWords;
  for (var start = 0; start < data.length; start++) {
    final cost = costs[start];
    if (cost >= capacity) continue;

    final next = start + 1;
    _setMatrixCost(costs, next, cost + _dataMatrixAsciiByte(data[start]));
    if (next < data.length &&
        _cpclAsciiDigit(data[start]) &&
        _cpclAsciiDigit(data[next])) {
      _setMatrixCost(costs, next + 1, cost + 1);
    }
    for (final mode in _DataMatrixTripletMode.values) {
      if (_dataMatrixTripletEnd(data, start, costs, capacity, mode)) {
        return true;
      }
    }
    if (_dataMatrixEdifactEnd(data, start, costs, capacity)) return true;
    _dataMatrixBase256(data, start, costs, capacity);
  }
  return costs.last <= capacity;
}

int _dataMatrixAsciiByte(int byte) =>
    byte < 128 || byte == _dataMatrixFnc1 ? 1 : 2;

int _dataMatrixAsciiWords(List<int> data, int start) {
  var words = 0;
  for (var index = start; index < data.length; index++) {
    if (index + 1 < data.length &&
        _cpclAsciiDigit(data[index]) &&
        _cpclAsciiDigit(data[index + 1])) {
      words++;
      index++;
    } else {
      words += _dataMatrixAsciiByte(data[index]);
    }
  }
  return words;
}

void _setMatrixCost(List<int> costs, int end, int cost) {
  if (cost < costs[end]) costs[end] = cost;
}

int _dataMatrixTripletValues(int byte, _DataMatrixTripletMode mode) {
  if (mode == _DataMatrixTripletMode.x12) {
    return byte == 0x0d ||
            byte == 0x2a ||
            byte == 0x3e ||
            byte == 0x20 ||
            _cpclAsciiDigit(byte) ||
            (byte >= 0x41 && byte <= 0x5a)
        ? 1
        : 0;
  }
  if (byte == _dataMatrixFnc1) return 2;
  final base = byte & 0x7f;
  final firstLetter = mode == _DataMatrixTripletMode.c40 ? 0x41 : 0x61;
  final native =
      base == 0x20 ||
      _cpclAsciiDigit(base) ||
      (base >= firstLetter && base < firstLetter + 26);
  return (native ? 1 : 2) + (byte > 127 ? 2 : 0);
}

bool _dataMatrixTripletEnd(
  List<int> data,
  int start,
  List<int> costs,
  int capacity,
  _DataMatrixTripletMode mode,
) {
  var values = 0;
  for (var index = start; index < data.length; index++) {
    final count = _dataMatrixTripletValues(data[index], mode);
    if (count == 0) break;
    values += count;
    final words = costs[start] + 1 + (values ~/ 3) * 2;
    if (words > capacity) break;

    final end = index + 1;
    if (values % 3 == 0) {
      if (end == data.length) return true;
      // A lone final ASCII codeword can follow a complete triplet without
      // an explicit unlatch when it fills the symbol.
      if (words + 1 == capacity &&
          data.length - end <= 2 &&
          _dataMatrixAsciiWords(data, end) == 1) {
        return true;
      }
      _setMatrixCost(costs, end, words + 1);
    } else if (values % 3 == 2 &&
        end == data.length &&
        words + 2 == capacity &&
        mode != _DataMatrixTripletMode.x12) {
      // In C40 and Text the final pair can be padded with one shift value.
      return true;
    }
  }
  return false;
}

bool _dataMatrixEdifactEnd(
  List<int> data,
  int start,
  List<int> costs,
  int capacity,
) {
  for (var index = start; index < data.length; index++) {
    if (data[index] < 0x20 || data[index] > 0x5e) break;
    final end = index + 1;
    final count = end - start;
    final words = costs[start] + 1 + (count ~/ 4) * 3;
    // Within the last two codewords the decoder implicitly returns to ASCII.
    // The first latch fits because the caller only visits costs below
    // capacity. Reaching the next group requires room for all three words.
    if (capacity - words <= 2) {
      if (count % 4 == 0 &&
          data.length - end <= 4 &&
          _dataMatrixAsciiWords(data, end) <= capacity - words) {
        return true;
      }
      break;
    }
    final unlatch = ((count % 4 + 1) * 6 + 7) ~/ 8;
    _setMatrixCost(costs, end, words + unlatch);
  }
  return false;
}

void _dataMatrixBase256(
  List<int> data,
  int start,
  List<int> costs,
  int capacity,
) {
  for (var index = start; index < data.length; index++) {
    if (data[index] == _dataMatrixFnc1) break;
    final end = index + 1;
    final length = end - start;
    final shortHeader = costs[start] + 2 + length;
    if (shortHeader > capacity) break;
    if (end == data.length && shortHeader == capacity) {
      // A zero length field extends to the end of the symbol.
      _setMatrixCost(costs, end, shortHeader);
    } else {
      _setMatrixCost(costs, end, shortHeader + (length > 249 ? 1 : 0));
    }
  }
}
