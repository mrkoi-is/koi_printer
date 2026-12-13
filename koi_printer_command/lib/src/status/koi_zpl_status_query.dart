import 'dart:convert';

/// Parses Zebra host status replies.
abstract final class KoiZplStatusQuery {
  /// Requests printer errors and warnings independently of a label format.
  static List<int> queryPrinterStatus() => ascii.encode('~HQES');

  static final _hexGroup = RegExp(r'^[0-9a-fA-F]{8}$');
  static final _printableLine = RegExp(r'^[\t -~]*$');
  static final _statusLine = RegExp(
    r'^(ERRORS|WARNINGS):[ \t]+([^ \t]+)[ \t]+([^ \t]+)[ \t]+([^ \t]+)$',
  );
  static final _batteryStatus = RegExp(
    r'^([0-9]+\.[0-9]{2}),([0-9]+\.[0-9]{2}),(-?[0-9]+)$',
  );

  /// Decodes the head voltage, battery voltage and Celsius temperature from
  /// a complete `~HB` frame.
  static ({double headVolts, double batteryVolts, int temperatureCelsius})?
  parseBatteryStatus(List<int> bytes) {
    final length = bytes.length;
    if (length < 15 ||
        length > 64 ||
        bytes.first != 2 ||
        bytes[length - 3] != 3 ||
        bytes[length - 2] != 13 ||
        bytes.last != 10 ||
        bytes.any((byte) => byte < 0 || byte > 127)) {
      return null;
    }
    final fields = _batteryStatus.firstMatch(
      String.fromCharCodes(bytes, 1, length - 3),
    );
    if (fields == null) return null;
    final temperature = int.tryParse(fields[3]!);
    if (temperature == null) return null;
    return (
      headVolts: double.parse(fields[1]!),
      batteryVolts: double.parse(fields[2]!),
      temperatureCelsius: temperature,
    );
  }

  static (int, int)? _parseGroup(String flag, String high, String low) {
    if ((flag != '0' && flag != '1') ||
        !_hexGroup.hasMatch(high) ||
        !_hexGroup.hasMatch(low)) {
      return null;
    }
    final upper = int.parse(high, radix: 16);
    final lower = int.parse(low, radix: 16);
    return (flag == '1') == (upper != 0 || lower != 0) ? (upper, lower) : null;
  }

  /// Returns both flag groups. A malformed or ambiguous reply returns null.
  static ({(int, int) errors, (int, int) warnings})? parse(List<int> bytes) {
    if (bytes.length < 2 ||
        bytes.length > 2048 ||
        bytes.first != 0x02 ||
        bytes.last != 0x03) {
      return null;
    }
    final String body;
    try {
      body = ascii.decode(bytes.sublist(1, bytes.length - 1));
    } on FormatException {
      return null;
    }
    final records = body.split('\r\n');
    if (!records.every(_printableLine.hasMatch)) return null;
    final lines = records
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.length != 3 || lines.first != 'PRINTER STATUS') return null;
    final groups = <String, (int, int)>{};
    for (final line in lines.skip(1)) {
      final match = _statusLine.firstMatch(line);
      if (match == null || groups.containsKey(match[1])) return null;
      final group = _parseGroup(match[2]!, match[3]!, match[4]!);
      if (group == null) return null;
      groups[match[1]!] = group;
    }
    return (errors: groups['ERRORS']!, warnings: groups['WARNINGS']!);
  }

  /// Reads the pause flag and both groups in a `zpl.system_status` reply.
  ///
  /// Zebra documents both a single quoted list and individually quoted fields.
  static ({bool paused, (int, int) errors, (int, int) warnings})? parseSgd(
    List<int> bytes,
  ) {
    if (bytes.length < 2 ||
        bytes.length > 128 ||
        bytes.first != 0x22 ||
        bytes.last != 0x22) {
      return null;
    }
    final String body;
    try {
      body = ascii.decode(bytes.sublist(1, bytes.length - 1));
    } on FormatException {
      return null;
    }
    final fields = body.contains('","') ? body.split('","') : body.split(',');
    if (fields case [
      final pause,
      final errorFlag,
      final errorHigh,
      final errorLow,
      final warningFlag,
      final warningHigh,
      final warningLow,
    ]) {
      if (pause != '0' && pause != '1') return null;
      final errors = _parseGroup(errorFlag, errorHigh, errorLow);
      final warnings = _parseGroup(warningFlag, warningHigh, warningLow);
      if (errors == null || warnings == null) return null;
      return (paused: pause == '1', errors: errors, warnings: warnings);
    }
    return null;
  }
}
