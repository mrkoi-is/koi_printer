part of 'koi_native_commands.dart';

/// An Epson ESC/POS response that requires a host acknowledgement per block.
enum KoiEscPosHandshake implements KoiNativeReply {
  /// GS ( C function 2, including its ASCII function-number alias.
  nvRecord(0x37, 0x70, 84),

  /// GS ( C function 5, including its ASCII function-number alias.
  nvKeys(0x37, 0x71, 84),

  /// GS ( L function 64.
  nvGraphicsKeys(0x37, 0x72, 84),

  /// GS ( L function 80.
  downloadGraphicsKeys(0x37, 0x73, 84),

  /// GS ( E function 14, selector 65.
  bluetoothName(0x37, 0x7a, 69),

  /// GS ( E function 52.
  mediaSettings(0x3f, 0x75, 85);

  const KoiEscPosHandshake(this._header, this._identifier, this.maxBlockBytes);

  final int _header;
  final int _identifier;

  /// Maximum bytes in one response block, including the terminating NUL.
  final int maxBlockBytes;

  /// Identifies a single complete handshake request.
  static KoiEscPosHandshake? forRequest(List<int> request) {
    switch (request) {
      case [
        0x1d,
        0x28,
        0x43,
        5,
        0,
        0,
        2 || 50,
        0,
        >= 32 && <= 126,
        >= 32 && <= 126,
      ]:
        return nvRecord;
      case [0x1d, 0x28, 0x43, 3, 0, 0, 5 || 53, 0]:
        return nvKeys;
      case [0x1d, 0x28, 0x4c, 4, 0, 48, 64, 75, 67]:
        return nvGraphicsKeys;
      case [0x1d, 0x28, 0x4c, 4, 0, 48, 80, 75, 67]:
        return downloadGraphicsKeys;
      case [0x1d, 0x28, 0x45, 2, 0, 14, 65]:
        return bluetoothName;
      case [0x1d, 0x28, 0x45, 17, 0, 52, >= 0 && <= 255, ...final media]:
        const name = 'LinerFreeLabel\x00';
        if (media.length == name.length &&
            Iterable<int>.generate(name.length).every(
              (i) => media[i] == name.codeUnitAt(i),
            )) {
          return mediaSettings;
        }
    }
    return null;
  }

  /// Validates one block and interprets its continuation flag.
  ///
  /// A valid final block returns false and still requires acknowledgement.
  bool? moreBlocks(List<int> block) {
    if (block.length < 4 ||
        block.length > maxBlockBytes ||
        block.first != _header ||
        block[1] != _identifier ||
        block.last != 0 ||
        (block[2] != 0x40 && block[2] != 0x41)) {
      return null;
    }
    return switch (this) {
      nvKeys ||
      nvRecord => KoiEscPosNvUserMemoryReply.tryDecode(block)?.hasMore,
      nvGraphicsKeys || downloadGraphicsKeys =>
        KoiEscPosGraphicsKeyBlock.tryDecode(block)?.hasMore,
      bluetoothName =>
        block.length >= 6 &&
                block[2] == 0x40 &&
                block[3] == 65 &&
                _payloadIsInRange(block, 32, 255)
            ? false
            : null,
      mediaSettings =>
        block.length >= 5 &&
                block[3] == 0x1f &&
                _payloadIsInRange(block, 48, 57)
            ? block[2] == 0x41
            : null,
    };
  }

  /// Decodes the concatenated raw response from a complete exchange.
  ///
  /// Each returned block retains its header, continuation flag and NUL.
  List<List<int>>? trySplitBlocks(List<int> bytes) {
    final blocks = <List<int>>[];
    for (var offset = 0; offset < bytes.length;) {
      final end = bytes.indexOf(0, offset);
      if (end < 0 || end - offset >= maxBlockBytes) return null;
      final block = List<int>.unmodifiable(bytes.getRange(offset, end + 1));
      if (moreBlocks(block) != (end < bytes.length - 1)) return null;
      blocks.add(block);
      offset = end + 1;
    }
    return blocks.isEmpty ? null : List.unmodifiable(blocks);
  }
}

bool _payloadIsInRange(List<int> block, int minimum, int maximum) => block
    .getRange(4, block.length - 1)
    .every(
      (byte) => byte >= minimum && byte <= maximum,
    );
