part of 'koi_native_commands.dart';

bool _isCpclSessionPrefix(List<int> prefix) =>
    prefix.firstOrNull == 0x21 && (prefix.length == 1 || prefix[1] == 0x20);

/// The printer's current CPCL line termination setting.
enum KoiCpclLineMode {
  /// The printer accepts LF with an optional preceding CR.
  lf('LF'),

  /// The printer accepts LF with an optional preceding CR.
  crLf('CR-LF'),

  /// The printer ends a command on the first CR or LF.
  cr('CR'),

  /// The printer consumes bytes between CR and LF.
  crXLf('CR-X-LF');

  const KoiCpclLineMode(this.commandValue);

  /// The argument recognized by the LT instruction.
  final String commandValue;
}

/// The current CPCL session start and line termination used by a printer.
class KoiCpclSyntax {
  /// Uses a raw CCL key byte. Zero disables CPCL sessions.
  factory KoiCpclSyntax({
    required int startKey,
    KoiCpclLineMode lineMode = KoiCpclLineMode.crLf,
  }) {
    if (startKey < 0 || startKey > 255) {
      throw const FormatException('CPCL 起始字节须为 00–FF');
    }
    return KoiCpclSyntax._(startKey, lineMode);
  }

  const KoiCpclSyntax._(this.startKey, this.lineMode);

  /// Uses the standard key restored by the printer at power on.
  const KoiCpclSyntax.standard() : this._(0x21, KoiCpclLineMode.crLf);

  /// The byte used in place of an exclamation point at a session start.
  final int startKey;

  /// The printer's current LT mode.
  final KoiCpclLineMode lineMode;

  // LF terminates a line in CR mode without forwarding a trailing LF
  // to another parser after the CR.
  String get _lineEnding =>
      lineMode == KoiCpclLineMode.cr || lineMode == KoiCpclLineMode.lf
      ? '\n'
      : '\r\n';

  /// Decodes one complete ESC } R1 reply with the supplied current LT mode.
  static KoiCpclSyntax? tryDecode(
    List<int> reply, {
    KoiCpclLineMode lineMode = KoiCpclLineMode.crLf,
  }) {
    if (reply.length != 1 || reply.single < 0 || reply.single > 255) {
      return null;
    }
    return KoiCpclSyntax._(reply.single, lineMode);
  }
}
