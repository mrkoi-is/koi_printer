import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:koi_printer_command/src/encoding/koi_wire_integer.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_barcode_check_digit.dart';
import 'package:koi_printer_command/src/renderer/koi_cpcl_barcode_validation.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_tspl_pdf417.dart';
import 'package:koi_printer_command/src/renderer/koi_tspl_qr.dart';
import 'package:koi_printer_command/src/renderer/koi_tspl_wire.dart';
import 'package:koi_printer_command/src/renderer/koi_zpl_barcode_runs.dart';

part 'koi_native_reply.dart';
part 'koi_esc_pos_symbol_commands.dart';
part 'koi_esc_pos_graphics_commands.dart';
part 'koi_esc_pos_handshake.dart';
part 'koi_esc_pos_control_commands.dart';
part 'koi_esc_pos_legacy_commands.dart';
part 'koi_esc_pos_user_commands.dart';
part 'koi_esc_pos_linear_commands.dart';
part 'koi_esc_pos_optional_commands.dart';
part 'koi_tspl_immediate_commands.dart';
part 'koi_tspl_file_and_graphics_commands.dart';
part 'koi_tspl_setup_commands.dart';
part 'koi_tspl_label_commands.dart';
part 'koi_tspl_matrix_commands.dart';
part 'koi_tspl_composite_commands.dart';
part 'koi_tspl_peripheral_commands.dart';
part 'koi_tspl_basic_expressions.dart';
part 'koi_tspl_basic_statements.dart';
part 'koi_zpl_control_commands.dart';
part 'koi_zpl_layout_commands.dart';
part 'koi_zpl_barcode_commands.dart';
part 'koi_zpl_download_commands.dart';
part 'koi_zpl_device_commands.dart';
part 'koi_zpl_wireless_commands.dart';
part 'koi_zpl_rfid_commands.dart';
part 'koi_zpl_syntax.dart';
part 'koi_cpcl_control_commands.dart';
part 'koi_cpcl_symbol_commands.dart';
part 'koi_cpcl_linear_commands.dart';
part 'koi_cpcl_aztec_commands.dart';
part 'koi_cpcl_datamatrix_commands.dart';
part 'koi_data_matrix_capacity.dart';
part 'koi_cpcl_composite_commands.dart';
part 'koi_cpcl_graphic_commands.dart';
part 'koi_cpcl_text_commands.dart';
part 'koi_cpcl_device_commands.dart';
part 'koi_cpcl_transfer_commands.dart';
part 'koi_cpcl_utility_commands.dart';
part 'koi_cpcl_syntax.dart';
part 'koi_zebra_sgd_commands.dart';
part 'koi_zebra_sgd_readable_settings.dart';
part 'koi_zebra_sgd_writable_settings.dart';
part 'koi_zebra_sgd_additional_settings.dart';
part 'koi_zebra_sgd_setting_validation.dart';

enum _ArgumentWire {
  text,
  optionalNumber,
  byte,
  word,
  hex,
  quoted,
  variable,
  zplOptionalText,
  zplField,
  zplLatin1,
  zplLength,
  zplUnit,
  sgdQuoted,
  sgdOctal,
  sgdPath,
  cpclSgdValue,
  tsplData,
  tsplDriverBitmap,
  decimal3,
  decimal4,
}

/// One editable parameter of a native printer instruction.
class KoiNativeArgument {
  const KoiNativeArgument._integer(
    this.label,
    this.minimum,
    this.maximum,
    this.example, [
    this._wire = _ArgumentWire.text,
  ]) : choices = const [],
       _hexLength = null,
       _textLimit = 1024,
       _multilineInput = false,
       fractionDigits = 0;

  const KoiNativeArgument._optionalInteger(
    String label,
    int minimum,
    int maximum,
    String example,
  ) : this._integer(
        label,
        minimum,
        maximum,
        example,
        _ArgumentWire.optionalNumber,
      );

  const KoiNativeArgument._zplLength(
    String label,
    int minimum,
    int maximum,
    String example,
  ) : this._integer(label, minimum, maximum, example, _ArgumentWire.zplLength);

  const KoiNativeArgument._decimal(
    this.label,
    this.minimum,
    this.maximum,
    this.example,
    this.fractionDigits, [
    this._wire = _ArgumentWire.text,
  ]) : choices = const [],
       _hexLength = null,
       _multilineInput = false,
       _textLimit = 1024;

  const KoiNativeArgument._choice(
    this.label,
    this.choices,
    this.example, [
    this._wire = _ArgumentWire.text,
  ]) : minimum = null,
       maximum = null,
       _hexLength = null,
       _multilineInput = false,
       _textLimit = 1024,
       fractionDigits = 0;

  const KoiNativeArgument._text(
    this.label,
    this.example,
    this._wire, [
    this._textLimit = 1024,
  ]) : minimum = null,
       maximum = null,
       _hexLength = null,
       _multilineInput = false,
       choices = const [],
       fractionDigits = 0;

  // The command-specific encoder is responsible for framing line breaks.
  const KoiNativeArgument._lines(
    this.label,
    this.example, [
    this._textLimit = 1024,
  ]) : _wire = _ArgumentWire.text,
       minimum = null,
       maximum = null,
       _hexLength = null,
       _multilineInput = true,
       choices = const [],
       fractionDigits = 0;

  const KoiNativeArgument._hex(
    this.label,
    this.example,
    this._hexLength, [
    this._wire = _ArgumentWire.hex,
  ]) : minimum = null,
       maximum = null,
       choices = const [],
       _multilineInput = false,
       _textLimit = null,
       fractionDigits = 0;

  /// Name displayed beside the field.
  final String label;

  /// Lower bound for a numeric field.
  final int? minimum;

  /// Upper bound for a numeric field.
  final int? maximum;

  /// Maximum digits after the decimal point, or zero for an integer field.
  final int fractionDigits;

  /// Whether an empty value omits this numeric parameter from the command.
  bool get canOmitNumber =>
      _wire == _ArgumentWire.optionalNumber || usesZplMeasurementUnit;

  bool get _canOmitZplField =>
      canOmitNumber ||
      _wire == _ArgumentWire.zplOptionalText ||
      choices.contains('');

  /// Whether this length can use the active ZPL units instead of whole dots.
  bool get usesZplMeasurementUnit => _wire == _ArgumentWire.zplLength;

  /// Accepted alternatives for a selection field.
  final List<String> choices;

  /// A valid starting value for a new configuration.
  final String example;

  /// Whether this parameter accepts hexadecimal bytes.
  bool get isHexadecimal => _hexLength != null;

  /// Whether the editor can accept this parameter across multiple lines.
  bool get isMultiline =>
      isHexadecimal || _multilineInput || _wire == _ArgumentWire.cpclSgdValue;

  final _ArgumentWire _wire;
  final bool _multilineInput;
  final ({int min, int max})? _hexLength;
  final int? _textLimit;

  /// Validates an entered value and normalizes its wire representation.
  String validate(String value) => _validate(value, KoiZplMeasurementUnit.dots);

  String _validate(String value, KoiZplMeasurementUnit measurementUnit) {
    if (_wire == _ArgumentWire.cpclSgdValue) {
      if (value.length > _textLimit! ||
          !_cpclQuotedAscii.hasMatch(value) ||
          value.endsWith(r'\') ||
          value.contains(r'\"')) {
        throw FormatException('$label 包含无法编码到 CPCL 引号参数的字符');
      }
      return value;
    }
    if (_multilineInput) {
      final normalized = value.replaceAll('\r\n', '\n');
      final limit = _textLimit;
      if ((limit != null && normalized.length > limit) ||
          _printableLines.firstMatch(normalized)?.end != normalized.length) {
        throw FormatException('$label 包含无法编码的字符');
      }
      return normalized;
    }
    if (_hexLength case final length?) {
      final hex = value.replaceAll(_hexWhitespace, '');
      final bytes = hex.length ~/ 2;
      if (hex.length.isOdd ||
          bytes < length.min ||
          bytes > length.max ||
          !_hexDigits.hasMatch(hex)) {
        throw FormatException('$label 需要 ${length.min}–${length.max} 个字节');
      }
      return hex;
    }
    if (minimum != null) {
      if (canOmitNumber && value.isEmpty) return value;
      if (usesZplMeasurementUnit &&
          measurementUnit != KoiZplMeasurementUnit.dots) {
        final number = _decimalDigits.hasMatch(value)
            ? double.tryParse(value)
            : null;
        // The actual printable area depends on the model's printhead density.
        final largestLength = maximum! / measurementUnit._lowestDotsPerUnit;
        if (number == null ||
            number < 0 ||
            (number == 0 && minimum! > 0) ||
            number > largestLength) {
          throw FormatException(
            '$label 的长度无效（当前单位 ${measurementUnit.commandValue}）',
          );
        }
        return value;
      }
      final num? number;
      if (fractionDigits == 0) {
        number = int.tryParse(value, radix: 10);
      } else {
        final decimal = _decimalDigits.firstMatch(value);
        final fraction = decimal?[1];
        number =
            decimal?.end != value.length ||
                (fraction?.length ?? 0) > fractionDigits
            ? null
            : double.tryParse(value);
      }
      if (number == null || number < minimum! || number > maximum!) {
        throw FormatException('$label ($minimum–$maximum)');
      }
      return fractionDigits == 0 ? number.toString() : value;
    }
    if (choices.isNotEmpty && !choices.contains(value)) {
      throw FormatException('$label (${choices.join(', ')})');
    }
    if (_wire == _ArgumentWire.variable && !_variable.hasMatch(value)) {
      throw FormatException('$label 必须是有效的设备变量名');
    }
    if (_wire == _ArgumentWire.sgdQuoted ||
        _wire == _ArgumentWire.sgdOctal ||
        _wire == _ArgumentWire.sgdPath) {
      final limit = _textLimit;
      if ((limit != null && value.length > limit) ||
          _printableAscii.firstMatch(value)?.end != value.length ||
          value.contains('"') ||
          (_wire == _ArgumentWire.sgdQuoted && value.contains(r'\'))) {
        throw FormatException('$label 包含无法编码到 SGD 引号参数的字符');
      }
    }
    if (_wire == _ArgumentWire.zplLatin1 &&
        (value.length > _textLimit! ||
            !_printableExtendedAscii.hasMatch(value))) {
      throw FormatException('$label 包含无法编码的字符');
    }
    if ((_wire == _ArgumentWire.text ||
            _wire == _ArgumentWire.zplOptionalText ||
            _wire == _ArgumentWire.quoted ||
            _wire == _ArgumentWire.zplField) &&
        (_textLimit != null && value.length > _textLimit ||
            !_printableAscii.hasMatch(value) ||
            _wire == _ArgumentWire.quoted && value.contains(r'\'))) {
      throw FormatException('$label 包含无法编码的字符');
    }
    return value;
  }

  static final _variable = RegExp(r'^[A-Za-z0-9_.-]{1,128}$');
  static final _printableAscii = RegExp(r'^[ -~]*$');
  static final _printableExtendedAscii = RegExp(r'^[ -~\x80-\xFF]*$');
  static final _printableLines = RegExp(r'^[ -~\n\t]*$');
  static final _cpclQuotedAscii = RegExp(r'^[\x01-\x7F]*$');
  static final _hexDigits = RegExp(r'^[0-9a-fA-F]*$');
  static final _hexWhitespace = RegExp(r'[ \t\r\n]');
  static final _decimalDigits = RegExp(r'^[+-]?[0-9]*(?:\.([0-9]+))?$');
}

/// An instruction with its own validation and native wire encoding.
///
/// Device operations and queries can be composed independently of a template.
class KoiNativeCommand {
  const KoiNativeCommand._(
    this.protocol,
    this.id,
    this.label,
    this.arguments,
    this._prefix, {
    this.deviceOperation = false,
    this.requiresSeparateTransmission = false,
    this._reply,
    this._separator = '',
    this._suffix = '',
    this._lengthFieldBytes = 0,
    this._bodyPrefix = const [],
    this._validateValues,
    this._encodeValues,
    this._encodeZplValues,
    this._zplSyntaxChange,
    this._zplChangesMeasurement = false,
    this._encodeCpclValues,
    this._cpclOpensSession = false,
    this._cpclChangesKey = false,
    this._cpclChangesLineMode = false,
    this._cpclFixedLineEnd = false,
    this._isZebraSgd = false,
    this._allowTrailingExample = false,
    this._packedArgumentSeparator,
    this._expectsReplyWhen,
  });

  /// Protocol of the encoded instruction.
  final KoiCommandProtocol protocol;

  /// Stable native mnemonic of this form.
  final String id;

  /// Display name describing the instruction.
  final String label;

  /// Parameters in wire order.
  final List<KoiNativeArgument> arguments;

  /// Whether the command operates on the device or its configuration.
  final bool deviceOperation;

  /// Whether a sequence builder must keep this form in its own transmission.
  final bool requiresSeparateTransmission;

  /// Whether the command can produce a response on supported hardware.
  bool get expectsReply => _reply != null;

  final _ReplyBuilder? _reply;

  /// Whether the selected form values enable a direct response.
  bool expectsReplyFor(List<String> values) =>
      _expectsReplyWhen?.call(values) ?? expectsReply;

  final List<int> _prefix;
  final String _separator;
  final String _suffix;
  final int _lengthFieldBytes;
  final List<int> _bodyPrefix;
  final void Function(List<String>)? _validateValues;
  final Uint8List Function(List<String>)? _encodeValues;
  final Uint8List Function(List<String>, KoiZplSyntax)? _encodeZplValues;
  final _ZplSyntaxChange? _zplSyntaxChange;
  final bool _zplChangesMeasurement;
  final Uint8List Function(List<String>, KoiCpclSyntax)? _encodeCpclValues;
  final bool _cpclOpensSession;
  final bool _cpclChangesKey;
  final bool _cpclChangesLineMode;
  final bool _cpclFixedLineEnd;
  final bool _isZebraSgd;
  final bool _allowTrailingExample;
  final String? _packedArgumentSeparator;
  final bool Function(List<String>)? _expectsReplyWhen;

  /// Encodes the request and its response contract from the same values.
  ///
  /// For a sequence, pass in the syntax returned by the preceding request.
  /// A printer may start with non-standard syntax.
  KoiNativeRequest encodeRequest(
    List<String> values, {
    KoiZplSyntax zplSyntax = const KoiZplSyntax.standard(),
    KoiCpclSyntax cpclSyntax = const KoiCpclSyntax.standard(),
  }) {
    final cpcl = protocol == KoiCommandProtocol.cpcl && !_isZebraSgd;
    final normalized = _normalizeArguments(values, zplSyntax.measurementUnit);
    final reply = expectsReplyFor(normalized) ? _reply!(normalized) : null;
    if (cpcl) {
      final encoded = _encodeCpcl(normalized, cpclSyntax);
      return KoiNativeRequest._(
        encoded.bytes,
        reply,
        zplSyntax,
        encoded.syntax,
      );
    }
    final encoded = _encodeZpl(normalized, zplSyntax);
    return KoiNativeRequest._(encoded.bytes, reply, encoded.syntax, cpclSyntax);
  }

  /// Emits one instruction. Use the required native session around it.
  ///
  /// In ZPL, use an empty string for an omitted optional field before another
  /// parameter. Optional fields at the end can be left off the list.
  Uint8List encode(List<String> values) =>
      encodeWithZplSyntax(values, const KoiZplSyntax.standard()).bytes;

  /// Emits one command using the current CPCL syntax.
  ///
  /// Use the returned syntax for the next command after an ESC } W1 or LT.
  ({Uint8List bytes, KoiCpclSyntax syntax}) encodeWithCpclSyntax(
    List<String> values,
    KoiCpclSyntax syntax,
  ) {
    if (protocol != KoiCommandProtocol.cpcl || _isZebraSgd) {
      return (bytes: encode(values), syntax: syntax);
    }
    return _encodeCpcl(_normalizeArguments(values), syntax);
  }

  ({Uint8List bytes, KoiCpclSyntax syntax}) _encodeCpcl(
    List<String> normalized,
    KoiCpclSyntax syntax,
  ) {
    final bytes = _encodeNormalized(
      normalized,
      const KoiZplSyntax.standard(),
      cpclSyntax: syntax,
    );
    if (_cpclChangesKey) {
      return (
        bytes: bytes,
        syntax: KoiCpclSyntax._(bytes.last, syntax.lineMode),
      );
    }
    if (_cpclOpensSession || _isCpclSessionPrefix(_prefix)) {
      if (syntax.startKey == 0) {
        throw const FormatException('当前 CPCL 起始字节为 00，会话已禁用');
      }
      bytes[0] = syntax.startKey;
    }
    if (_cpclChangesLineMode) {
      final mode = KoiCpclLineMode.values.singleWhere(
        (mode) => mode.commandValue == normalized.single,
      );
      return (bytes: bytes, syntax: KoiCpclSyntax._(syntax.startKey, mode));
    }
    return (bytes: bytes, syntax: syntax);
  }

  /// Emits an instruction and the syntax for subsequent ZPL instructions.
  ///
  /// Use the returned syntax after each command when assembling a ZPL
  /// sequence. Other protocols and Zebra SGD leave the syntax unchanged.
  ({Uint8List bytes, KoiZplSyntax syntax}) encodeWithZplSyntax(
    List<String> values,
    KoiZplSyntax syntax,
  ) => _encodeZpl(_normalizeArguments(values, syntax.measurementUnit), syntax);

  ({Uint8List bytes, KoiZplSyntax syntax}) _encodeZpl(
    List<String> normalized,
    KoiZplSyntax syntax,
  ) {
    if (_zplSyntaxChange case final change?) {
      final byte = _hexByteAt(normalized.single, 0);
      final nextSyntax = syntax._change(change, byte);
      return (
        bytes: Uint8List.fromList([...syntax._tokens(_prefix), byte]),
        syntax: nextSyntax,
      );
    }
    final bytes = _encodeNormalized(normalized, syntax);
    return (
      bytes: bytes,
      syntax: _zplChangesMeasurement
          ? syntax._withMeasurementUnit(normalized.first)
          : syntax,
    );
  }

  /// Expands packed and omitted fields for editing, preserving the original
  /// spelling of supplied values. Use [encodeRequest] to validate and send.
  List<String> editableValues(List<String> values) =>
      List<String>.unmodifiable(_expandArguments(values));

  List<String> _expandArguments(List<String> values) {
    final packedSeparator = _packedArgumentSeparator;
    var supplied = values.length == 1 && packedSeparator != null
        ? values.single.split(packedSeparator)
        : values;
    if (_allowTrailingExample && supplied.length + 1 == arguments.length) {
      supplied = [...supplied, arguments.last.example];
    } else if (protocol == KoiCommandProtocol.zpl &&
        !_isZebraSgd &&
        supplied.length < arguments.length &&
        arguments
            .skip(supplied.length)
            .every((field) => field._canOmitZplField)) {
      // Preserve the positions consumed by cross-field checks and encoders.
      // Using the form's example here would override printer/session defaults.
      supplied = [
        ...supplied,
        ...List.filled(arguments.length - supplied.length, ''),
      ];
    } else if (supplied.length != arguments.length) {
      throw FormatException('$id 需要 ${arguments.length} 个参数');
    }
    return supplied;
  }

  List<String> _normalizeArguments(
    List<String> values, [
    KoiZplMeasurementUnit measurementUnit = KoiZplMeasurementUnit.dots,
  ]) {
    final supplied = _expandArguments(values);
    // Encoders read fixed positions from this validated form.
    final normalized = List<String>.generate(
      arguments.length,
      (index) => arguments[index]._validate(supplied[index], measurementUnit),
      growable: false,
    );
    _validateValues?.call(normalized);
    return normalized;
  }

  Uint8List _encodeNormalized(
    List<String> normalized,
    KoiZplSyntax syntax, {
    KoiCpclSyntax cpclSyntax = const KoiCpclSyntax.standard(),
  }) {
    if (_encodeZplValues case final encode?) return encode(normalized, syntax);
    if (_encodeCpclValues case final encode?) {
      return encode(normalized, cpclSyntax);
    }
    if (_encodeValues case final encode?) return encode(normalized);
    final usesZplSyntax =
        protocol == KoiCommandProtocol.zpl &&
        (_prefix.firstOrNull == 0x5e || _prefix.firstOrNull == 0x7e);
    final prefix = usesZplSyntax ? syntax._tokens(_prefix) : _prefix;
    final separator = ascii.encode(_separator);
    final result = BytesBuilder()
      ..add(prefix)
      ..add(Uint8List(_lengthFieldBytes))
      ..add(_bodyPrefix);
    var fieldCount = arguments.length;
    while (fieldCount > 0 && normalized[fieldCount - 1].isEmpty) {
      final argument = arguments[fieldCount - 1];
      final omitsChoice =
          argument.choices.contains('') &&
          (argument._wire == _ArgumentWire.text ||
              argument._wire == _ArgumentWire.zplUnit);
      if (!omitsChoice && !(usesZplSyntax && argument._canOmitZplField)) break;
      fieldCount--;
    }
    for (var index = 0; index < fieldCount; index++) {
      final argument = arguments[index];
      if (index != 0) {
        result.add(usesZplSyntax ? syntax._tokens(separator) : separator);
      }
      final value = normalized[index];
      if (usesZplSyntax &&
          (argument._wire == _ArgumentWire.text ||
              argument._wire == _ArgumentWire.zplOptionalText ||
              argument.canOmitNumber ||
              argument._wire == _ArgumentWire.zplUnit ||
              argument._wire == _ArgumentWire.quoted ||
              argument._wire == _ArgumentWire.zplLatin1)) {
        syntax._validateParameter(
          value,
          checkDelimiter: _separator.contains(',') || _prefix.contains(0x2c),
        );
      }
      switch (argument._wire) {
        case _ArgumentWire.byte:
          result.addByte(int.parse(value));
        case _ArgumentWire.word:
          final word = int.parse(value);
          result
            ..addByte(word & 0xff)
            ..addByte((word >> 8) & 0xff);
        case _ArgumentWire.hex:
          result.add(_decodeHex(value));
        case _ArgumentWire.tsplData:
          final data = _decodeHex(value);
          result
            ..add(ascii.encode('${data.length},'))
            ..add(data);
        case _ArgumentWire.tsplDriverBitmap:
          final data = _decodeHex(value);
          result
            ..add(ascii.encode(data.length.toString().padLeft(3, '0')))
            ..add(data);
        case _ArgumentWire.decimal3:
          final digits = value.padLeft(3, '0');
          if (usesZplSyntax) syntax._validateParameter(digits);
          result.add(ascii.encode(digits));
        case _ArgumentWire.decimal4:
          final digits = value.padLeft(4, '0');
          if (usesZplSyntax) syntax._validateParameter(digits);
          result.add(ascii.encode(digits));
        case _ArgumentWire.variable:
        case _ArgumentWire.sgdQuoted:
        case _ArgumentWire.sgdOctal:
        case _ArgumentWire.sgdPath:
          result.add(ascii.encode('"$value"'));
        case _ArgumentWire.quoted:
        case _ArgumentWire.cpclSgdValue:
          result.add(ascii.encode('"${value.replaceAll('"', r'\"')}"'));
        case _ArgumentWire.zplField:
          final escaped = syntax._escapeField(
            value,
            escapeDelimiter: arguments.length > 1,
          );
          result.add(ascii.encode(escaped));
        case _ArgumentWire.zplLatin1:
          result.add(latin1.encode(value));
        case _ArgumentWire.text:
        case _ArgumentWire.zplOptionalText:
        case _ArgumentWire.optionalNumber:
        case _ArgumentWire.zplLength:
        case _ArgumentWire.zplUnit:
          result.add(ascii.encode(value));
      }
    }
    final suffix = ascii.encode(
      protocol == KoiCommandProtocol.cpcl && !_cpclFixedLineEnd
          ? _suffix.replaceAll('\r\n', cpclSyntax._lineEnding)
          : _suffix,
    );
    result.add(usesZplSyntax ? syntax._tokens(suffix) : suffix);
    final bytes = result.takeBytes();
    if (_lengthFieldBytes != 0) {
      final bodyOffset = prefix.length + _lengthFieldBytes;
      bytes.setRange(
        prefix.length,
        bodyOffset,
        koiUnsignedLittleEndian(bytes.length - bodyOffset, _lengthFieldBytes),
      );
    }
    return bytes;
  }
}

int _hexNibble(int code) => code <= 0x39 ? code - 0x30 : (code & 0xdf) - 0x37;

int _shiftCcittByte(int crc) {
  var value = crc;
  for (var bit = 0; bit < 8; bit++) {
    value = ((value << 1) ^ ((value & 0x8000) == 0 ? 0 : 0x1021)) & 0xffff;
  }
  return value;
}

int _hexByteAt(String value, int index) =>
    (_hexNibble(value.codeUnitAt(index)) << 4) |
    _hexNibble(value.codeUnitAt(index + 1));

Uint8List _decodeHex(String value) {
  final bytes = Uint8List(value.length ~/ 2);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = _hexByteAt(value, i * 2);
  }
  return bytes;
}

/// List of native instruction forms offered by the command configuration UI.
abstract interface class KoiNativeCommandCatalog {
  static const KoiCommandProtocol _escPos = KoiCommandProtocol.escPos;
  static const KoiCommandProtocol _cpcl = KoiCommandProtocol.cpcl;
  static const KoiCommandProtocol _tspl = KoiCommandProtocol.tspl;
  static const KoiCommandProtocol _zpl = KoiCommandProtocol.zpl;
  static const _ArgumentWire _byte = _ArgumentWire.byte;
  static const _ArgumentWire _word = _ArgumentWire.word;
  static const _x = KoiNativeArgument._integer('X', 0, 65535, '0');
  static const _y = KoiNativeArgument._integer('Y', 0, 65535, '0');
  static const _dots = KoiNativeArgument._integer('点数', 1, 9999, '24');
  static const _zplX = KoiNativeArgument._optionalInteger('X', 0, 32000, '0');
  static const _zplY = KoiNativeArgument._optionalInteger('Y', 0, 32000, '0');
  static const _variable = KoiNativeArgument._text(
    '变量名',
    'device.languages',
    _ArgumentWire.variable,
  );

  /// Returns all configurable forms for the selected protocol.
  static List<KoiNativeCommand> forProtocol(KoiCommandProtocol protocol) =>
      _commands
          .where((command) => command.protocol == protocol)
          .toList(
            growable: false,
          );

  /// Returns Zebra SGD forms for a Link-OS device using [protocol].
  /// SGD programs use their own transmission and are composed separately
  /// from ZPL formats and CPCL label sessions.
  static List<KoiNativeCommand> forZebraSgd(KoiCommandProtocol protocol) =>
      _zebraSgdCommands[protocol] ?? const [];

  static KoiNativeCommand _line(
    KoiCommandProtocol protocol,
    String id,
    String label, [
    List<KoiNativeArgument> arguments = const [],
    bool device = false,
    _ReplyBuilder? reply,
  ]) => KoiNativeCommand._(
    protocol,
    id,
    label,
    arguments,
    ascii.encode(arguments.isEmpty || protocol == _zpl ? id : '$id '),
    separator: protocol == _cpcl ? ' ' : ',',
    suffix: protocol == _zpl ? '' : '\r\n',
    deviceOperation: device,
    reply: reply,
  );

  static const _origin = [
    KoiNativeArgument._integer('X', 0, 65535, '0', _word),
    KoiNativeArgument._integer('Y', 0, 65535, '0', _word),
  ];
  static const _absolute = [
    KoiNativeArgument._integer('位置', 0, 65535, '40', _word),
  ];
  static const _relative = [
    KoiNativeArgument._integer('偏移', -32768, 32767, '-16', _word),
  ];
  static const _enable = [
    KoiNativeArgument._choice('开关', ['OFF', 'ON'], 'OFF'),
  ];

  static final _commands = List<KoiNativeCommand>.unmodifiable([
    const KoiNativeCommand._(_escPos, 'ESC @', '初始化打印机', [], [
      0x1b,
      0x40,
    ], deviceOperation: true),
    const KoiNativeCommand._(_escPos, 'HT', '水平制表', [], [0x09]),
    const KoiNativeCommand._(_escPos, 'LF', '打印并换行', [], [0x0a]),
    const KoiNativeCommand._(_escPos, 'CR', '打印并回车', [], [0x0d]),
    const KoiNativeCommand._(_escPos, 'ESC L', '进入页模式', [], [0x1b, 0x4c]),
    const KoiNativeCommand._(_escPos, 'ESC S', '返回标准模式', [], [0x1b, 0x53]),
    const KoiNativeCommand._(_escPos, 'CAN', '清除页模式缓冲', [], [0x18]),
    const KoiNativeCommand._(_escPos, 'ESC FF', '打印本页并保留页模式', [], [0x1b, 0x0c]),
    const KoiNativeCommand._(_escPos, 'FF', '打印本页并返回标准模式', [], [0x0c]),
    const KoiNativeCommand._(
      _escPos,
      'ESC W',
      '设置页模式打印区',
      [
        ..._origin,
        KoiNativeArgument._integer('宽度', 1, 65535, '320', _word),
        KoiNativeArgument._integer('高度', 1, 65535, '240', _word),
      ],
      [0x1b, 0x57],
    ),
    const KoiNativeCommand._(
      _escPos,
      'ESC T',
      '设置页模式打印方向',
      [
        KoiNativeArgument._choice(
          '方向编号',
          ['0', '1', '2', '3', '48', '49', '50', '51'],
          '0',
          _byte,
        ),
      ],
      [0x1b, 0x54],
    ),
    const KoiNativeCommand._(_escPos, r'ESC $', '设置绝对横向位置', _absolute, [
      0x1b,
      0x24,
    ]),
    const KoiNativeCommand._(_escPos, r'ESC \', '设置相对横向位置', _relative, [
      0x1b,
      0x5c,
    ]),
    const KoiNativeCommand._(_escPos, r'GS $', '设置页模式绝对纵向位置', _absolute, [
      0x1d,
      0x24,
    ]),
    const KoiNativeCommand._(_escPos, r'GS \', '设置页模式相对纵向位置', _relative, [
      0x1d,
      0x5c,
    ]),
    const KoiNativeCommand._(_escPos, 'TEXT', '添加 ASCII 文本', [
      KoiNativeArgument._text('文字', 'SAMPLE', _ArgumentWire.text),
    ], []),
    KoiNativeCommand._(
      _escPos,
      'DLE EOT',
      '查询实时状态',
      const [
        KoiNativeArgument._integer('状态编号', 1, 4, '2', _byte),
      ],
      const [0x10, 0x04],
      deviceOperation: true,
      reply: (_) => KoiNativeReplyFormat.escPosPolledStatus,
    ),
    const KoiNativeCommand._(
      _escPos,
      'GS I',
      '查询标识或固件版本',
      [
        KoiNativeArgument._choice(
          '标识编号',
          [
            '1',
            '2',
            '3',
            '33',
            '35',
            '36',
            '49',
            '50',
            '51',
            '65',
            '66',
            '67',
            '68',
            '69',
            '96',
            '110',
            '111',
            '112',
          ],
          '65',
          _byte,
        ),
      ],
      [0x1d, 0x49],
      deviceOperation: true,
      reply: _escPosIdentity,
    ),
    const KoiNativeCommand._(
      _escPos,
      'GS P',
      '设置运动单位',
      [
        KoiNativeArgument._integer('水平', 0, 255, '203', _byte),
        KoiNativeArgument._integer('垂直', 0, 255, '203', _byte),
      ],
      [0x1d, 0x50],
      deviceOperation: true,
    ),
    ..._escPosSymbolCommands,
    ..._escPosGraphicsCommands,
    ..._escPosControlCommands,
    ..._escPosLegacyCommands,
    ..._escPosUserCommands,
    ..._escPosLinearCommands,
    ..._escPosOptionalCommands,
    _line(_tspl, 'CLS', '清除图像缓冲'),
    _line(_tspl, 'REFERENCE', '设置参考原点', [_x, _y]),
    _line(_tspl, 'PRINT', '打印标签', [
      const KoiNativeArgument._integer('组数', 1, 999999999, '1'),
      const KoiNativeArgument._integer('每组份数', 1, 999999999, '1'),
    ]),
    _line(_tspl, 'FEED', '向前走纸', [_dots], true),
    _line(_tspl, 'BACKFEED', '向后走纸', [_dots], true),
    _line(_tspl, 'BACKUP', '向后走纸（TSPL）', [_dots], true),
    _line(_tspl, 'HOME', '移动到标签起点', [], true),
    _line(_tspl, 'FORMFEED', '送出一张标签', [], true),
    _line(_tspl, 'SELFTEST', '打印自检页', [], true),
    _line(_tspl, 'AUTODETECT', '自动校准纸张传感器', [], true),
    _line(_tspl, 'GAPDETECT', '自动校准间隙传感器', [], true),
    _line(_tspl, 'BLINEDETECT', '自动校准黑标传感器', [], true),
    _line(_tspl, 'SET TEAR', '设置撕纸模式', _enable, true),
    _line(_tspl, 'SET PEEL', '设置剥离模式', _enable, true),
    ..._tsplImmediateCommands,
    ..._tsplFileAndGraphicsCommands,
    ..._tsplSetupCommands,
    ..._tsplLabelCommands,
    ..._tsplMatrixCommands,
    ..._tsplCompositeCommands,
    ..._tsplPeripheralCommands,
    ..._tsplBasicFunctions,
    ..._tsplBasicStatements,
    _line(_cpcl, '! U1 GETVAR', '读取设备变量', [_variable], true, _sgdVariableReply),
    _line(_cpcl, '! U1 SETVAR', '设置设备变量', [
      _variable,
      const KoiNativeArgument._text('值', 'line_print', _ArgumentWire.quoted),
    ], true),
    _line(_cpcl, '! U1 DO', '调用设备动作', [
      const KoiNativeArgument._text(
        '动作名',
        'device.reset',
        _ArgumentWire.variable,
      ),
      const KoiNativeArgument._text('参数', '', _ArgumentWire.quoted),
    ], true),
    _cpclLabelSession,
    for (final id in const ['! U', '! UTILITIES'])
      _line(_cpcl, id, '开始工具会话，以 END 或 PRINT 结束', [], true),
    _line(_cpcl, 'END', '结束会话'),
    _line(_cpcl, 'IN-DOTS', '选择点单位'),
    _line(_cpcl, 'IN-MILLIMETERS', '选择毫米单位'),
    _line(_cpcl, 'FORM', '设置标签对齐'),
    _line(_cpcl, 'PRINT', '打印并结束标签会话'),
    ..._cpclControlCommands,
    ..._cpclSymbolCommands,
    ..._cpclLinearCommands,
    ..._cpclAztecCommands,
    ..._cpclDataMatrixCommands,
    ..._cpclCompositeCommands,
    ..._cpclGraphicCommands,
    ..._cpclTextCommands,
    ..._cpclDeviceCommands,
    ..._cpclTransferCommands,
    ..._cpclUtilityCommands,
    ..._cpclSingleUtilityForms([
      ..._cpclControlCommands,
      ..._cpclUtilityCommands,
    ]),
    _line(_zpl, '^XA', '开始标签格式'),
    _line(_zpl, '^XZ', '结束标签格式'),
    _line(_zpl, '^LH', '设置标签原点', [_zplX, _zplY]),
    _line(_zpl, '^FO', '开始定位字段', [_zplFieldX, _zplFieldY]),
    KoiNativeCommand._(_zpl, '^FD', '写入 ASCII 字段数据', const [
      KoiNativeArgument._text('字段数据', 'SAMPLE', _ArgumentWire.zplField, 3072),
    ], ascii.encode('^FH_^FD')),
    _line(_zpl, '^FS', '结束定位字段'),
    _line(_zpl, '^PW', '设置打印宽度', [
      const KoiNativeArgument._integer('宽度', 2, 32000, '640'),
    ]),
    _line(_zpl, '^LL', '设置标签长度', [
      const KoiNativeArgument._integer('长度', 1, 32000, '400'),
      const KoiNativeArgument._choice('应用于所有介质', ['Y', 'N', 'y', 'n', ''], 'N'),
    ]),
    _line(_zpl, '^MD', '相对调节打印浓度', [
      const KoiNativeArgument._decimal('调整量（部分机型支持一位小数）', -30, 30, '0', 1),
    ], true),
    _line(_zpl, '^PH', '当前格式打印后送一张标签'),
    _line(_zpl, '~PH', '送一张标签', [], true),
    _line(_zpl, '~PP', '暂停打印', [], true),
    _line(_zpl, '~PS', '恢复打印', [], true),
    _line(_zpl, '~JC', '校准介质传感器', [], true),
    _line(
      _zpl,
      '~HS',
      '查询主机状态',
      [],
      true,
      (_) => KoiNativeReplyFormat.zplHostStatus,
    ),
    _line(
      _zpl,
      '~HQ',
      '查询设备信息',
      [
        const KoiNativeArgument._choice('查询类型', [
          'ES',
          'HA',
          'JT',
          'MA',
          'MI',
          'OD',
          'PH',
          'PP',
          'SN',
          'UI',
        ], 'ES'),
      ],
      true,
      (values) => values.single == 'ES'
          ? KoiNativeReplyFormat.zplStatus
          : KoiNativeReplyFormat.zplQuery,
    ),
    ..._zplControlCommands,
    ..._zplLayoutCommands,
    ..._zplBarcodeCommands,
    ..._zplDownloadCommands,
    ..._zplDeviceCommands,
    ..._zplWirelessCommands,
    ..._zplRfidCommands,
    ..._zplSyntaxCommands,
    _cisdfTransferForm(_zpl, 'CISDFCRC16'),
  ]);
}
