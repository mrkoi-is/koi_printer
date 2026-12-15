import 'package:koi_printer/koi_native_program.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/service/koi_esc_pos_preflight.dart';
import 'package:koi_printer_command/koi_printer_command.dart';

/// Policy when a device-dependent feature cannot be verified.
enum KoiCompatibilityMode {
  /// Preserve existing jobs and report uncertainties.
  compatible,

  /// Reject unknown capabilities before the first write.
  strict,
}

/// Provenance for the currently connected device, never a remote assertion.
enum KoiFirmwareSource {
  /// A version confirmed on the identified device by its operator.
  manual,

  /// A direct device query.
  device,
}

/// Immutable evidence for one device and one connection session.
final class KoiFirmwareBinding {
  /// [deviceId] must be a stable identifier, not a model name.
  KoiFirmwareBinding({
    required this.deviceId,
    required this.profileId,
    required this.version,
    required this.source,
    required this.confirmedAt,
    this.model,
  }) {
    if ([deviceId, profileId, version].any((s) => s.trim().isEmpty)) {
      throw ArgumentError('Device, model and firmware must be specified');
    }
  }

  /// Physical device identity.
  final String deviceId;

  /// Corresponding printer model profile.
  final String profileId;

  /// Version string including its firmware family.
  final String version;

  /// Confirmed manufacturer model for model-specific release notes.
  /// A display name or connection alias is not a model assertion.
  final String? model;

  /// How the version was obtained.
  final KoiFirmwareSource source;

  /// HC100 ignores ^PR (ZPL programming guide, pp. 326–327).
  /// Do not infer the model from a user-editable profile name.
  bool get ignoresZplPrintRate => _hc100;

  bool get _hc100 => model?.trim().toUpperCase() == 'HC100';

  /// Model-specific deviations from the generic ZPL grammar. See the HC100
  /// table in docs/reviews/protocol-conformance/eleventh.
  KoiDiagnostic? zplDeviation(String id, List<String> values, int index) {
    if (!_hc100) return null;
    final value = values.firstOrNull;
    final offset = id == '^LT' ? int.tryParse(value ?? '') : null;
    final message = switch (id) {
      '^PR' => 'HC100 会忽略 ^PR。请移除调速指令后重新预检，或更换机型',
      '~JC' ||
      '~JS' ||
      '^LL' ||
      '^ML' ||
      '^MM' ||
      '^MN' ||
      '^MN <mark>' ||
      '^MT' ||
      '^PW' ||
      '^SS' => 'HC100 忽略 $id，请移除此指令或更换机型',
      '^LT' when (offset == null || offset < 0 || offset > 120) =>
        'HC100 的 ^LT 偏移范围为 0 至 120 点，请调整后重试',
      '^PO' when (value ?? '').toUpperCase() != 'I' =>
        'HC100 不支持 ^PO 的 N 参数，请移除此指令或更换机型',
      '~JG' => 'HC100 仅打印传感器图，不执行校准',
      _ => null,
    };
    if (message == null) return null;
    return KoiDiagnostic(
      id == '^PR'
          ? 'unsupportedPrintRate'
          : id == '~JG'
          ? 'sensorGraphOnly'
          : 'unsupportedModelCommand',
      message,
      path: 'commands[$index]',
      property: 'firmware',
      isError: id != '~JG',
    );
  }

  /// Observation or manual confirmation time.
  final DateTime confirmedAt;

  // Do not compare A and V firmware families. A missing patch on the exact
  // threshold minor is insufficient to certify a patch-specific feature.
  (int, int?)? get _ez {
    final match = RegExp(r'^V([0-9]{1,3})\.([0-9]{2})(?:\.([0-9]{1,9}))? ?EZ$')
        .firstMatch(version.trim());
    if (match == null) return null;
    return (
      int.parse(match[1]!) * 100 + int.parse(match[2]!),
      int.tryParse(match[3] ?? ''),
    );
  }
}

Iterable<KoiDiagnostic> _ezIssues(
  KoiFirmwareBinding? firmware,
  bool strict,
  String path,
  String feature,
  String property,
  int minimum, {
  int? patch,
}) sync* {
  final version = firmware?._ez;
  final unknown =
      version == null ||
      (version.$1 == minimum && patch != null && version.$2 == null);
  if (version != null &&
      (version.$1 > minimum ||
          (version.$1 == minimum &&
              (patch == null || (version.$2 ?? -1) >= patch)))) {
    return;
  }
  final minor = (minimum % 100).toString().padLeft(2, '0');
  final release =
      'V${minimum ~/ 100}.$minor${patch == null ? "" : ".$patch"} EZ';
  yield KoiDiagnostic(
    unknown ? 'unknownFirmware' : 'unsupportedFirmware',
    '$feature 需要 $release 或更新版本，'
    '${unknown ? "目标固件未核实" : "当前固件不支持"}',
    path: path,
    property: property,
    isError: strict || !unknown,
  );
}

// Link-OS 7.3 pp. 6–7, KB 000031692, ZPL programming guide p. 883.
// A branch number is shared by several models. Do not extrapolate it.
const _smallLabel = 'media.small_label.enhanced_length_calibration';
const _beforeSmallLabel = {
  'V80.20.20Z',
  'V80.20.21Z',
  'V80.20.22Z',
  'V80.20.23Z',
  'V80.20.24Z',
  'V80.20.25Z',
  'V80.20.27Z',
  'V80.20.29Z',
  'V96.21.26Z',
  'V96.21.27Z',
  'V96.21.30Z',
  'V96.21.33Z',
  'V96.21.34Z',
  'V96.21.37Z',
};

Iterable<KoiDiagnostic> _calibrationIssues(
  KoiFirmwareBinding? binding,
  bool strict,
  String path,
) sync* {
  final version = binding?.model == 'ZT610' ? binding?.version.trim() : null;
  if (version == 'V96.21.38Z') return;
  final unsupported = _beforeSmallLabel.contains(version);
  yield KoiDiagnostic(
    unsupported ? 'unsupportedFirmware' : 'unknownFirmware',
    unsupported
        ? 'ZT610 $version 尚不支持小标签增强校准，请移除该操作或核实新版固件'
        : '小标签增强校准未核实目标机型及固件',
    path: path,
    property: 'firmware',
    isError: strict || unsupported,
  );
}

bool _usesCalibration(KoiNativeStep step, bool sgd) {
  final id = step.command.id.toLowerCase();
  if (sgd) return id == 'setvar $_smallLabel' || id == 'getvar $_smallLabel';
  return const {
        'setvar',
        'getvar',
        'setvar <session>',
        'getvar <session>',
      }.contains(id) &&
      step.values.firstOrNull?.toLowerCase() == _smallLabel;
}

// Only accept complete sequences of framed text. Never scan inside a
// print field, a quoted setting or an arbitrary binary payload.
final _operation = RegExp(
  r'(setvar|getvar|do) "([a-z0-9_.]+)"(?: "[^"\r\n]*")?',
  caseSensitive: false,
);
final _prefix = RegExp('! U(1?) ', caseSensitive: false);
final _separator = RegExp(r'(?: \r?\n| |\r?\n)');

List<Match> _sgdSequence(String text) {
  var offset = 0;
  final result = <Match>[];
  while (offset < text.length) {
    final prefix = _prefix.matchAsPrefix(text, offset);
    if (prefix == null) return const [];
    final batch = prefix[1] == '';
    offset = prefix.end;
    while (true) {
      final op = _operation.matchAsPrefix(text, offset);
      if (op == null) return const [];
      result.add(op);
      offset = op.end;
      if (!batch) break;
      if (!text.startsWith(' ', offset)) return const [];
      offset++;
      if (text.startsWith('END ', offset)) {
        offset += 3;
        break;
      }
    }
    if (offset == text.length) break;
    final separator = _separator.matchAsPrefix(text, offset);
    if (separator == null) return const [];
    offset = separator.end;
  }
  return result;
}

KoiDiagnostic _setterConflict(String path, String property, bool strict) =>
    KoiDiagnostic(
      'ambiguousSgdSetter',
      'setvar device.unpause 未核实，恢复打印可另选 do device.unpause',
      path: path,
      property: property,
      isError: strict,
    );

/// Checks structured and raw elements without scanning literal print text.
Iterable<KoiDiagnostic> koiCompatibilityIssues(
  KoiPrintDocument document,
  KoiCommandProtocol protocol, {
  required KoiCompatibilityMode mode,
  required String? profileId,
  KoiEscPosCapabilities? escPos,
  KoiFirmwareBinding? firmware,
}) sync* {
  final strict = mode == KoiCompatibilityMode.strict;
  if (strict && profileId == null) {
    yield const KoiDiagnostic(
      'unknownProfile',
      '严格校验需要目标设备配置',
      property: 'profile',
    );
  }
  final elements = switch (document) {
    KoiTicketDocument() => document.elements,
    KoiLabelDocument() => document.elements,
  };
  for (final (index, element) in elements.indexed) {
    final path = 'elements[$index]';
    if (element is KoiRawCommandElement || element is KoiRawBytesElement) {
      if (element is KoiRawCommandElement &&
          (protocol == KoiCommandProtocol.zpl ||
              protocol == KoiCommandProtocol.cpcl)) {
        final sequence = _sgdSequence(element.command);
        for (final (i, match) in sequence.indexed) {
          final path = sequence.length == 1
              ? 'elements[$index]'
              : 'elements[$index].commands[$i]';
          final name = match[2]?.toLowerCase();
          if (name == 'device.unpause' && match[1]?.toLowerCase() == 'setvar') {
            yield _setterConflict(path, 'command', strict);
          } else if (name == _smallLabel && match[1]?.toLowerCase() != 'do') {
            yield* _calibrationIssues(
              firmware?.profileId == profileId ? firmware : null,
              strict,
              path,
            );
          }
        }
      }
      if (element is KoiRawBytesElement &&
          protocol == KoiCommandProtocol.escPos &&
          escPos != null &&
          (index == 0 || elements[index - 1] is! KoiRawBytesElement)) {
        // The renderer concatenates adjacent byte elements. Inspect the
        // same stream so a chunk boundary cannot hide a command or turn
        // image data into one. Keep per-element warnings for strict mode.
        var end = index + 1;
        while (end < elements.length && elements[end] is KoiRawBytesElement) {
          end++;
        }
        final bytes = end == index + 1
            ? element.bytes
            : [
                for (var i = index; i < end; i++)
                  ...(elements[i] as KoiRawBytesElement).bytes,
              ];
        var owner = index;
        var base = 0;
        yield* koiEpsonPacketIssues(
          bytes,
          escPos,
          path,
          locate: (offset) {
            while (owner + 1 < end) {
              final count =
                  (elements[owner] as KoiRawBytesElement).bytes.length;
              if (offset < base + count) break;
              base += count;
              owner++;
            }
            return ('elements[$owner]', offset - base);
          },
        );
      }
      yield KoiDiagnostic(
        'unverifiedRaw',
        '原始指令未经过机型能力验证',
        path: path,
        property: 'type',
        isError: strict,
      );
      continue;
    }
    if (protocol != KoiCommandProtocol.tspl) continue;
    Iterable<KoiDiagnostic> requireEz(
      String feature,
      String property,
      int minimum,
    ) => _ezIssues(
      firmware?.profileId == profileId ? firmware : null,
      strict,
      path,
      feature,
      property,
      minimum,
    );

    // GAP and BLINE above one inch, TSPL/TSPL2 3.0 pp. 3 and 9.
    if (element is KoiLabelSetupElement) {
      if (element.paperType == KoiLabelPaperType.gap && element.gapMm > 25) {
        yield* requireEz('GAP 超过 25.4 mm', 'gapMm', 621);
      }
      if (element.paperType == KoiLabelPaperType.blackMark &&
          element.blackMarkMm > 25) {
        yield* requireEz('BLINE 超过 25.4 mm', 'blackMarkMm', 621);
      }
    }
    // TSPL/TSPL2 3.0, pp. 73, 114–115, 118–119.
    if (element is KoiLabelEllipseElement) {
      yield* requireEz('ELLIPSE', 'type', 691);
    }
    final font = switch (element) {
      KoiPositionedTextElement() => element.font,
      KoiLabelBlockTextElement() => element.font,
      _ => null,
    };
    if (font != null) {
      if (strict) {
        yield KoiDiagnostic(
          'previewFontDifference',
          '设备字体 $font 的预览字形、宽度及换行可能不同',
          path: path,
          property: 'font',
          isError: false,
        );
      }
      if (const {
        '1.EFT',
        '2.EFT',
        '3.EFT',
        '4.EFT',
        '5.EFT',
        'A.FNT',
        'B.FNT',
        'D.FNT',
        'E8.FNT',
        'F.FNT',
        'G.FNT',
        'H8.FNT',
        'GS.FNT',
      }.contains(font.toUpperCase())) {
        yield* requireEz(font, 'font', 680);
      }
    }
    if (element is KoiLabelBlockTextElement && element.align != 0) {
      yield* requireEz('BLOCK 对齐', 'align', 673);
    }
    if (element is! KoiPositionedTextElement) continue;
    if (element.tsplAlignment != null) {
      yield* requireEz('TEXT 对齐', 'tsplAlignment', 673);
    }
    if (!element.tsplDeviceExpression) continue;
    final Set<String> refs;
    try {
      refs = KoiTsplDeviceExpression.parse(element.text).references;
    } on FormatException {
      // The renderer owns syntax diagnostics.
      continue;
    }
    for (final ref in refs) {
      final number = int.tryParse(ref.substring(1));
      if (number == null || number < 51) continue;
      // TSC TSPL/TSPL2 3.0, p. 269. Versions are tuples, not decimals.
      final minimum = number <= 55 ? 637 : 674;
      yield* requireEz(ref, 'text', minimum);
    }
  }
}

/// Returns a separate candidate for an unsupported native QR operation.
/// The caller must preflight the candidate, then ask before saving or sending.
/// Explicit image rendering only supports UTF-8 text. Never reinterpret bytes.
KoiTicketDocument? koiQrImageAlternative(
  KoiTicketDocument ticket,
  KoiPrinterProfile profile,
) {
  if (profile.supportsQrCode ||
      !profile.protocols.contains(KoiCommandProtocol.escPos) ||
      (profile.escPosCapabilities != null &&
          profile.escPosCapabilities!.qrImageMode == null)) {
    return null;
  }
  final elements = <KoiTicketElement>[];
  var changed = false;
  for (final item in ticket.elements) {
    if (item is! KoiQrCodeElement ||
        item.strategy == KoiQrRenderStrategy.img ||
        item.strategy == KoiQrRenderStrategy.barcode) {
      elements.add(item);
      continue;
    }
    final encoding = item.encodingExplicit
        ? item.encoding
        : profile.qrEncoding ?? item.encoding;
    if (item.rawData != null || encoding != KoiQrEncoding.utf8) return null;
    elements.add(
      item.copyWith(strategy: KoiQrRenderStrategy.img, encoding: encoding),
    );
    changed = true;
  }
  return changed ? ticket.copyWith(elements: elements) : null;
}

/// Checks historical limits before a native sequence is exported for a target.
/// A raw sequence still has unverified effects in strict mode.
extension KoiNativeTargetChecks on KoiNativeProgram {
  /// Generic CPCL setters are retained for legacy devices. The documented
  /// pause/resume conflict must never silently change the requested verb.
  Iterable<KoiDiagnostic> sgdConflicts(KoiCompatibilityMode mode) sync* {
    if (protocol != KoiCommandProtocol.cpcl || framing != null) return;
    for (final (index, step) in steps.indexed) {
      if (const {
            'setvar',
            'setvar <session>',
          }.contains(step.command.id.toLowerCase()) &&
          step.values.firstOrNull?.toLowerCase() == 'device.unpause') {
        yield _setterConflict(
          'commands[$index]',
          'values[0]',
          mode == KoiCompatibilityMode.strict,
        );
      }
    }
  }

  /// Target-specific checks never change the stored program or its wire data.
  List<KoiDiagnostic> checkTarget(
    KoiPrinterProfile profile, {
    KoiCompatibilityMode mode = KoiCompatibilityMode.compatible,
    KoiFirmwareBinding? firmware,
  }) {
    if (!profile.protocols.contains(protocol)) {
      return const [
        KoiDiagnostic('protocolMismatch', '目标机型不支持当前协议', property: 'protocol'),
      ];
    }
    final caps = profile.escPosCapabilities;
    return [
      ...sgdConflicts(mode),
      for (final (index, step) in steps.indexed) ...[
        if ((framing != null || protocol == KoiCommandProtocol.cpcl) &&
            _usesCalibration(step, framing != null))
          ..._calibrationIssues(
            firmware?.profileId == profile.id ? firmware : null,
            mode == KoiCompatibilityMode.strict,
            'commands[$index]',
          ),
        if (protocol == KoiCommandProtocol.zpl &&
            framing == null &&
            firmware?.profileId == profile.id)
          ?firmware?.zplDeviation(step.command.id, step.values, index),
        if (protocol == KoiCommandProtocol.tspl)
          ..._nativeTsplIssues(
            step,
            firmware?.profileId == profile.id ? firmware : null,
            mode == KoiCompatibilityMode.strict,
            'commands[$index]',
          ),
        if (protocol == KoiCommandProtocol.escPos && caps != null)
          ...koiEpsonPacketIssues(step.request.bytes, caps, 'commands[$index]'),
        if (!(framing != null &&
            _usesCalibration(step, true) &&
            firmware?.profileId == profile.id &&
            firmware?.model == 'ZT610' &&
            firmware?.version.trim() == 'V96.21.38Z'))
          KoiDiagnostic(
            'unverifiedRaw',
            '${step.command.id} 的完整设备行为未核实',
            path: 'commands[$index]',
            property: 'type',
            isError: mode == KoiCompatibilityMode.strict,
          ),
      ],
    ];
  }
}

// TSPL/TSPL2 3.0. A-series releases with a specified dialect require
// that exact dialect. A bare A version never proves EZC/EZD support.
Iterable<KoiDiagnostic> _aIssues(
  KoiFirmwareBinding? firmware,
  bool strict,
  String path,
  String id,
  int minimum,
  String dialect, {
  int? patch,
}) sync* {
  // The TSC download listing and the TSPL 3.0 family table both
  // name these four products. Do not normalize arbitrary archive suffixes.
  final reported = firmware?.version.trim();
  final versionText =
      reported == 'A2.17_EZD' &&
          const {'MB240', 'MB240T', 'MB340', 'MB340T'}.contains(firmware?.model)
      ? 'A2.17 EZD'
      : reported;
  final match = RegExp(
    r'^A([0-9]{1,3})\.([0-9]{2})(?:\.([0-9]{1,9}))?(?: ?(EZ[CD]?))?$',
  ).firstMatch(versionText ?? '');
  final version = match == null || (dialect.isNotEmpty && match[4] != dialect)
      ? null
      : int.parse(match[1]!) * 100 + int.parse(match[2]!);
  final build = int.tryParse(match?[3] ?? '');
  if (version != null &&
      (version > minimum ||
          version == minimum && (patch == null || (build ?? -1) >= patch))) {
    return;
  }
  final unknown =
      version == null || (version == minimum && patch != null && build == null);
  final minor = (minimum % 100).toString().padLeft(2, '0');
  final required =
      'A${minimum ~/ 100}.$minor${patch == null ? "" : ".$patch"}'
      '${dialect.isEmpty ? "" : " $dialect"}';
  yield KoiDiagnostic(
    unknown ? 'unknownFirmware' : 'unsupportedFirmware',
    '$id 需要 $required 或更新版本，${unknown ? "目标固件未核实" : "当前固件不支持"}',
    path: path,
    property: 'values',
    isError: strict || !unknown,
  );
}

// Command thresholds and manual references in sixth/thresholds.tsv.
// Use validated form IDs and slots, never look for substrings in print data.
Iterable<KoiDiagnostic> _nativeTsplIssues(
  KoiNativeStep step,
  KoiFirmwareBinding? firmware,
  bool strict,
  String path,
) sync* {
  final id = step.command.id;
  final args = step.values;
  final battery =
      id == 'GETSENSOR()' &&
      const {
        '"BATTERY VOLT"',
        '"BATTERY CAP"',
      }.contains(args[1].trim().toUpperCase());
  final aRule = switch (id) {
    'DISPLAY CLS' ||
    'DISPLAY <bar>' ||
    'DISPLAY <bmp>' ||
    'DISPLAY <colors>' ||
    'DISPLAY <text>' => (190, 'EZ'),
    'FSEARCH()' => (188, 'EZ'),
    'TOUCHPRESS()' => (176, 'EZ'),
    r'REPLACE$()' => (192, 'EZD'),
    'SET REGISTRATION' => (212, 'EZD'),
    'SET APPLICATOR' => (215, 'EZD'),
    'SET MENULOCK' || 'SET MENULOCK <password>' => (217, 'EZD'),
    'VERTICAL' ||
    'VERTICAL OFF' ||
    'SET RIBBON_SAVER' ||
    'SET SBPLIMCMD' ||
    'SET DPLIMCMD' ||
    'SET ZPLIMCMD' ||
    'NET SNMP' ||
    'RFIDDETECT' => (216, ''),
    'EXPORT CONFIG' ||
    'EXPORT CONFIG <device>' ||
    'EXPORT FIRMWARE' ||
    'EXPORT FIRMWARE <device>' => (218, ''),
    'BT PAIRMODE' || 'BT PAIRMODE <unquoted>' => (212, ''),
    'NET DNS' => (209, ''),
    'GPM' => (215, ''),
    'GETSENSOR()' when battery => (205, 'EZC'),
    _ => null,
  };
  if (aRule != null) {
    yield* _aIssues(
      firmware,
      strict,
      path,
      id,
      aRule.$1,
      aRule.$2,
      patch: id == 'GPM' ? 111 : null,
    );
    return;
  }
  final minimum = switch (id) {
    'DISPLAY IMAGE' || 'DISPLAY OFF' => 639,
    'DMATRIX' || 'DMATRIX <bytes>' => args[7].isEmpty ? 689 : 801,
    'CODABLOCK' => 689,
    'AZTEC' => 660,
    'AZTEC <bytes>' ||
    'PUTBMP BPP' ||
    'PUTBMP BPP CONTRAST' ||
    'PUT' ||
    'GET' ||
    'INP( )' ||
    'SET RIBBONEND' => 691,
    'RSS' => 656,
    _ when id.startsWith('RSS ') => 656,
    '<ESC>!C' => 523,
    '<ESC>!D' || '~!E' || 'TEXTPIXEL( )' => 661,
    '<ESC>!O' || '<ESC>!P' || 'OUT' => 693,
    '<ESC>!Q' || 'BARCODEPIXEL( )' || r'GETSETTING$()' => 672,
    '<ESC>!S' => 629,
    '<ESC>!F' || '<ESC>!.' => 700,
    r'XOR$( )' => 638,
    'LOC( )' || 'SET AUTORUN' => 686,
    'COPY' || 'LOB( )' => 678,
    'WHILE' ||
    'WEND' ||
    'DO' ||
    'DO WHILE' ||
    'DO UNTIL' ||
    'LOOP' ||
    'LOOP WHILE' ||
    'LOOP UNTIL' ||
    'EXITDO' ||
    'SET FEED_LEN' => 510,
    'PREINPUT' ||
    'PREINPUT <character>' ||
    'POSTINPUT' ||
    'POSTINPUT <character>' ||
    'SET FILTER ON/OFF' ||
    'STRCOMP( )' ||
    r'NOW$( )' ||
    r'FORMAT$( )' => 681,
    'OUTR' => 668,
    'INSTR( )' || r'TRIM$( )' || r'LTRIM$( )' || r'RTRIM$( )' => 659,
    'NOW' || 'DATEADD()' => 687,
    'LABELRATIO' => 800,
    'GETSENSOR()' => 675,
    'SET USBHOST' => 695,
    'SET RESPONSE' || 'SET RESPONSE <job>' => 709,
    'SET DAYLIGHT_SAVE' || 'SET DAYLIGHT_SAVE <schedule>' => 803,
    'AUTODETECT' || 'AUTODETECT <size>' => 686,
    'BOX RADIUS' => 528,
    'DELAY' || 'LIMITFEED' => 634,
    'ELLIPSE' => 691,
    'EOJ' => 639,
    'TLC39' => 689,
    'MPDF417' => 661,
    _ => null,
  };
  if (minimum != null) {
    yield* _ezIssues(firmware, strict, path, id, 'type', minimum);
  }
  if (id == 'SIZE <width>') {
    // V8.13 and A2.10 are separate documented families. Neither can
    // establish dot-unit support in the other family.
    final match = RegExp(
      r'^([AV])([0-9]{1,3})\.([0-9]{2})(?:\.[0-9]{1,9})?(?: ?EZ)?$',
    ).firstMatch(firmware?.version.trim() ?? '');
    if (match == null ||
        int.parse(match[2]!) * 100 + int.parse(match[3]!) <
            (match[1] == 'V' ? 813 : 210)) {
      yield KoiDiagnostic(
        match == null ? 'unknownFirmware' : 'unsupportedFirmware',
        '省略 SIZE 高度需要 V8.13 或 A2.10 及对应系列的更新版本',
        path: path,
        property: 'values',
        isError: strict || match != null,
      );
    }
  }
  if (id == 'LIMITFEED <paper>') {
    yield* _ezIssues(firmware, strict, path, id, 'values[2]', 698, patch: 7);
  }
  if (id.startsWith('BARCODE')) {
    final symbol = id == 'BARCODE' || id == 'BARCODE <bytes>'
        ? args[2]
        : id.substring(8);
    final min = switch (symbol) {
      'TELEPEN' || 'TELEPENN' || 'PLANET' || 'CODE49' => 689,
      'DPI' || 'DPL' => 691,
      'LOGMARS' => 688,
      _ => null,
    };
    if (min != null) {
      yield* _ezIssues(firmware, strict, path, symbol, 'type', min);
    }
  }
  if (const {'GAP', 'BLINE', 'SIZE', 'SIZE <width>', 'OFFSET'}.contains(id) &&
      args.first == 'dot') {
    yield* _ezIssues(firmware, strict, path, id, 'values[0]', 627);
  }
  if ((id == 'GAP' || id == 'BLINE') &&
      (args[0] == 'mm' || args[0] == 'inch') &&
      double.parse(args[1]) > (args[0] == 'mm' ? 25.4 : 1)) {
    yield* _ezIssues(firmware, strict, path, id, 'values[1]', 621);
  }
}
