import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// 打印机能力数据库 — 型号→能力映射（支持协议、连接类型、最佳二维码策略等）。
///
/// 来源: 旧 XIIPrinterProfile + 架构文档 §9
///
/// 使用方式:
/// ```dart
/// final db = KoiPrinterProfileDb();
/// await db.load();
/// final profile = db.findByName('芯烨 XT-423');
/// final strategy = profile?.bestQrStrategy ?? KoiQrRenderStrategy.normal;
/// ```
class KoiPrinterProfile {
  /// 创建打印机能力配置。
  const KoiPrinterProfile({
    required this.id,
    required this.name,
    required this.vendor,
    required this.protocols,
    required this.connections,
    this.paperWidthMm = 80,
    this.dotsPerLine = 576,
    this.dpi = 203,
    this.supportsCut = true,
    this.cpclLegacyCut = false,
    this.cpclBinaryGraphics = false,
    this.tsplBitmapOneIsBlack = false,
    this.supportsQrCode = true,
    this.bestQrStrategy = KoiQrRenderStrategy.normal,
    this.qrEncoding,
    this.supportsChinese = true,
    this.rasterizeLabelChinese = false,
    this.zplLabelLengthAppliesToAllMedia = true,
    this.escPosCapabilities,
    this.characteristicFilter,
    this.aliases = const [],
    this.maxMtu,
    this.delayProfile = KoiDelayProfile.normal,
  });

  /// 从 JSON 数据反序列化配置。
  factory KoiPrinterProfile.fromJson(Map<String, dynamic> j) {
    return KoiPrinterProfile(
      aliases: (j['aliases'] as List?)?.cast<String>() ?? const [],
      id: j['id'] as String,
      name: j['name'] as String,
      vendor: j['vendor'] as String? ?? '',
      protocols: (j['protocols'] as List? ?? [])
          .map((e) => KoiCommandProtocol.values.byName(e as String))
          .toList(),
      connections: (j['connections'] as List? ?? [])
          .map((e) => KoiConnectionType.values.byName(e as String))
          .toList(),
      paperWidthMm: j['paperWidthMm'] as int? ?? 80,
      dotsPerLine: j['dotsPerLine'] as int? ?? 576,
      dpi: j['dpi'] as int? ?? 203,
      supportsCut: j['supportsCut'] as bool? ?? true,
      cpclLegacyCut: j['cpclLegacyCut'] as bool? ?? false,
      cpclBinaryGraphics: j['cpclBinaryGraphics'] as bool? ?? false,
      tsplBitmapOneIsBlack: j['tsplBitmapOneIsBlack'] as bool? ?? false,
      supportsQrCode: j['supportsQrCode'] as bool? ?? true,
      bestQrStrategy: _parseStrategy(j['bestQrStrategy']),
      qrEncoding: j['qrEncoding'] == null
          ? null
          : KoiQrEncoding.values.byName(j['qrEncoding'] as String),
      supportsChinese: j['supportsChinese'] as bool? ?? true,
      rasterizeLabelChinese: j['rasterizeLabelChinese'] as bool? ?? false,
      zplLabelLengthAppliesToAllMedia:
          j['zplLabelLengthAppliesToAllMedia'] as bool? ?? true,
      escPosCapabilities: switch (j['escPosCapabilities']) {
        null => null,
        final Map<String, dynamic> capabilities => _parseEscPos(capabilities),
        _ => throw const FormatException(
          'profile.escPosCapabilities: expected an object',
        ),
      },
      characteristicFilter: j['characteristicFilter'] as String?,
      maxMtu: j['maxMtu'] as int?,
      delayProfile: _parseDelay(j['delayProfile']),
    );
  }

  /// 设备配置的唯一标识符。
  final String id;

  /// 显示的设备名称。
  final String name;

  /// 设备生产厂商名称。
  final String vendor;

  /// 支持的指令协议列表（如 ESC/POS, TSPL 等）。
  final List<KoiCommandProtocol> protocols;

  /// 支持的连接类型列表（如 BLE, Classic BT 等）。
  final List<KoiConnectionType> connections;

  /// 纸张的默认宽度 (毫米)。
  final int paperWidthMm;

  /// 一行能打印的像素点数。
  final int dotsPerLine;

  /// 打印机的 DPI 分辨率 (通常为 203)。
  final int dpi;

  /// 硬件是否支持自动切纸。
  final bool supportsCut;

  /// This firmware accepts the legacy CPCL CUT command.
  final bool cpclLegacyCut;

  /// This firmware accepts the binary CPCL CG command for label images.
  final bool cpclBinaryGraphics;

  /// This firmware uses one bits for black TSPL bitmap dots.
  final bool tsplBitmapOneIsBlack;

  /// 硬件是否支持原生打印二维码指令。
  final bool supportsQrCode;

  /// 最适合当前型号的二维码渲染策略。
  final KoiQrRenderStrategy bestQrStrategy;

  /// Model default for QR payloads, independent of text code pages.
  final KoiQrEncoding? qrEncoding;

  /// 是否原生支持中文字符集。
  final bool supportsChinese;

  /// Prints Chinese label text as host-rendered dots on TSPL and CPCL.
  final bool rasterizeLabelChinese;

  /// Whether ZPL job length overrides calibrated gap or mark media length.
  final bool zplLabelLengthAppliesToAllMedia;

  /// Verified ESC/POS overrides for this particular firmware.
  final KoiEscPosCapabilities? escPosCapabilities;

  /// BLE 通信时的特征 UUID 过滤字符串。
  final String? characteristicFilter;

  /// Explicit normalized discovery aliases.
  final List<String> aliases;

  /// 数据包的最大传输单元限制。
  final int? maxMtu;

  /// 打印发送数据的延迟策略（解决丢包）。
  final KoiDelayProfile delayProfile;

  /// 将当前配置序列化为 JSON 格式。
  Map<String, dynamic> toJson() => {
    'id': id,
    if (aliases.isNotEmpty) 'aliases': aliases,
    'name': name,
    'vendor': vendor,
    'protocols': protocols.map((e) => e.name).toList(),
    'connections': connections.map((e) => e.name).toList(),
    'paperWidthMm': paperWidthMm,
    'dotsPerLine': dotsPerLine,
    'dpi': dpi,
    'supportsCut': supportsCut,
    if (cpclLegacyCut) 'cpclLegacyCut': true,
    if (cpclBinaryGraphics) 'cpclBinaryGraphics': true,
    if (tsplBitmapOneIsBlack) 'tsplBitmapOneIsBlack': true,
    'supportsQrCode': supportsQrCode,
    'bestQrStrategy': bestQrStrategy.name,
    if (qrEncoding != null) 'qrEncoding': qrEncoding!.name,
    'supportsChinese': supportsChinese,
    if (rasterizeLabelChinese) 'rasterizeLabelChinese': true,
    if (!zplLabelLengthAppliesToAllMedia)
      'zplLabelLengthAppliesToAllMedia': false,
    if (escPosCapabilities case final capabilities?)
      'escPosCapabilities': _encodeEscPos(capabilities),
    if (characteristicFilter != null)
      'characteristicFilter': characteristicFilter,
    if (maxMtu != null) 'maxMtu': maxMtu,
    'delayProfile': delayProfile.name,
  };

  /// Copies all device capabilities; nullable limits can explicitly be cleared.
  KoiPrinterProfile copyWith({
    String? id,
    String? name,
    String? vendor,
    List<KoiCommandProtocol>? protocols,
    List<KoiConnectionType>? connections,
    int? paperWidthMm,
    int? dotsPerLine,
    int? dpi,
    bool? supportsCut,
    bool? cpclLegacyCut,
    bool? cpclBinaryGraphics,
    bool? tsplBitmapOneIsBlack,
    bool? supportsQrCode,
    KoiQrRenderStrategy? bestQrStrategy,
    Object? qrEncoding = _profileUnchanged,
    bool? supportsChinese,
    bool? rasterizeLabelChinese,
    bool? zplLabelLengthAppliesToAllMedia,
    Object? escPosCapabilities = _profileUnchanged,
    Object? characteristicFilter = _profileUnchanged,
    List<String>? aliases,
    Object? maxMtu = _profileUnchanged,
    KoiDelayProfile? delayProfile,
  }) => KoiPrinterProfile(
    id: id ?? this.id,
    name: name ?? this.name,
    vendor: vendor ?? this.vendor,
    protocols: protocols ?? this.protocols,
    connections: connections ?? this.connections,
    paperWidthMm: paperWidthMm ?? this.paperWidthMm,
    dotsPerLine: dotsPerLine ?? this.dotsPerLine,
    dpi: dpi ?? this.dpi,
    supportsCut: supportsCut ?? this.supportsCut,
    cpclLegacyCut: cpclLegacyCut ?? this.cpclLegacyCut,
    cpclBinaryGraphics: cpclBinaryGraphics ?? this.cpclBinaryGraphics,
    tsplBitmapOneIsBlack: tsplBitmapOneIsBlack ?? this.tsplBitmapOneIsBlack,
    supportsQrCode: supportsQrCode ?? this.supportsQrCode,
    bestQrStrategy: bestQrStrategy ?? this.bestQrStrategy,
    qrEncoding: identical(qrEncoding, _profileUnchanged)
        ? this.qrEncoding
        : qrEncoding as KoiQrEncoding?,
    supportsChinese: supportsChinese ?? this.supportsChinese,
    rasterizeLabelChinese: rasterizeLabelChinese ?? this.rasterizeLabelChinese,
    zplLabelLengthAppliesToAllMedia:
        zplLabelLengthAppliesToAllMedia ?? this.zplLabelLengthAppliesToAllMedia,
    escPosCapabilities: identical(escPosCapabilities, _profileUnchanged)
        ? this.escPosCapabilities
        : escPosCapabilities as KoiEscPosCapabilities?,
    characteristicFilter: identical(characteristicFilter, _profileUnchanged)
        ? this.characteristicFilter
        : characteristicFilter as String?,
    aliases: aliases ?? this.aliases,
    maxMtu: identical(maxMtu, _profileUnchanged) ? this.maxMtu : maxMtu as int?,
    delayProfile: delayProfile ?? this.delayProfile,
  );

  static KoiEscPosCapabilities _parseEscPos(Map<String, dynamic> data) {
    final slots = <KoiCodePage, int>{};
    final slotData = data['codePageSlots'] as Map<String, dynamic>? ?? const {};
    for (final MapEntry(key: page, value: slot) in slotData.entries) {
      if (slot is! int || slot < 0 || slot > 255) {
        throw const FormatException(
          'profile.codePageSlots: ESC t slot must be in 0..255',
        );
      }
      slots[KoiCodePage.values.byName(page)] = slot;
    }
    final widths = <int, KoiEscPosBarWidths>{};
    final widthData =
        data['barcodeWidths'] as Map<String, dynamic>? ?? const {};
    for (final MapEntry(key: argument, :value) in widthData.entries) {
      final n = int.tryParse(argument);
      final bars = value as Map<String, dynamic>;
      final narrow = bars['narrow'] as int;
      final wide = bars['wide'] as int;
      if (n == null || n < 0 || n > 255 || narrow <= 0 || wide < narrow) {
        throw const FormatException(
          'profile.barcodeWidths: invalid GS w argument or widths',
        );
      }
      widths[n] = (narrow: narrow, wide: wide);
    }
    final imageModes = (data['imageModes'] as List?)?.cast<String>();
    final cutModes = (data['cutModes'] as List?)?.cast<String>();
    final maxImageWidth = data['maxImageWidthDots'] as int?;
    final maxRows = data['maxRasterRows'] as int?;
    final feed = data['cutFeedLines'] as int?;
    if ((maxImageWidth ?? 1) <= 0 ||
        (maxRows ?? 1) <= 0 ||
        feed != null && (feed < 0 || feed > 255)) {
      throw const FormatException(
        'profile.escPosCapabilities: invalid image or feed limits',
      );
    }
    final model = data['apg1013'];
    final contract = KoiEpsonApg1013.values
        .where((e) => e.model == model)
        .firstOrNull;
    if (model != null && contract == null) {
      throw const FormatException('Unknown Epson APG 10.13 model');
    }
    return KoiEscPosCapabilities(
      apg1013: contract,
      codePageSlots: Map.unmodifiable(slots),
      barcodeWidths: Map.unmodifiable(widths),
      imageModes: imageModes == null
          ? null
          : Set.unmodifiable(imageModes.map(KoiImageRenderMode.values.byName)),
      cutModes: cutModes == null
          ? null
          : Set.unmodifiable(cutModes.map(KoiCutMode.values.byName)),
      maxImageWidthDots: maxImageWidth,
      maxRasterRows: maxRows,
      cutFeedLines: feed,
      selectQrModel2: data['selectQrModel2'] as bool? ?? false,
    );
  }

  static Map<String, Object?> _encodeEscPos(
    KoiEscPosCapabilities capabilities,
  ) => {
    if (capabilities.codePageSlots.isNotEmpty)
      'codePageSlots': {
        for (final e in capabilities.codePageSlots.entries) e.key.name: e.value,
      },
    if (capabilities.barcodeWidths.isNotEmpty)
      'barcodeWidths': {
        for (final e in capabilities.barcodeWidths.entries)
          '${e.key}': {'narrow': e.value.narrow, 'wide': e.value.wide},
      },
    if (capabilities.imageModes case final modes?)
      'imageModes': modes.map((mode) => mode.name).toList(),
    if (capabilities.cutModes case final modes?)
      'cutModes': modes.map((mode) => mode.name).toList(),
    'maxImageWidthDots': ?capabilities.maxImageWidthDots,
    'apg1013': ?capabilities.apg1013?.model,
    'maxRasterRows': ?capabilities.maxRasterRows,
    'cutFeedLines': ?capabilities.cutFeedLines,
    if (capabilities.selectQrModel2) 'selectQrModel2': true,
  };

  static KoiQrRenderStrategy _parseStrategy(Object? value) {
    if (value == null) return KoiQrRenderStrategy.normal;
    for (final s in KoiQrRenderStrategy.values) {
      if (s.name == value.toString()) return s;
    }
    throw FormatException('profile.bestQrStrategy: unsupported $value');
  }

  static KoiDelayProfile _parseDelay(Object? value) {
    if (value == null) return KoiDelayProfile.normal;
    for (final d in KoiDelayProfile.values) {
      if (d.name == value.toString()) return d;
    }
    throw FormatException('profile.delayProfile: unsupported $value');
  }
}

/// 打印机能力数据库。
class KoiPrinterProfileDb {
  /// 实例化能力数据库，初始状态为空。
  KoiPrinterProfileDb();

  final List<KoiPrinterProfile> _profiles = [];

  /// 所有已加载的型号。
  List<KoiPrinterProfile> get profiles => List.unmodifiable(_profiles);

  /// 从 asset 加载内置数据库。
  Future<void> loadFromAsset({
    String path = 'packages/koi_printer/assets/printers.json',
  }) async {
    final source = await rootBundle.loadString(path);
    loadFromJsonString(source);
  }

  /// 从 JSON 字符串加载。
  void loadFromJsonString(String source) {
    final list = json.decode(source) as List;
    final parsed = list
        .map((e) => KoiPrinterProfile.fromJson(e as Map<String, dynamic>))
        .toList();
    if (parsed.map((p) => p.id).toSet().length != parsed.length) {
      throw const FormatException('profile.id: duplicate IDs');
    }
    _profiles
      ..clear()
      ..addAll(parsed);
  }

  /// 添加自定义型号。
  void addProfile(KoiPrinterProfile profile) {
    if (findById(profile.id) != null) {
      throw FormatException('profile.id: duplicate ${profile.id}');
    }
    _profiles.add(profile);
  }

  /// 按 ID 查找。
  KoiPrinterProfile? findById(String id) {
    for (final p in _profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 按规范化名称、型号 ID 或显式别名匹配，歧义返回 null。
  KoiPrinterProfile? findByName(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.isEmpty) return null;
    final matches = _profiles
        .where(
          (p) =>
              p.id.toLowerCase() == lower ||
              p.name.trim().toLowerCase() == lower ||
              p.aliases.any((a) => a.trim().toLowerCase() == lower),
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }

  /// 按 BLE 特征 UUID 查找。
  KoiPrinterProfile? findByCharacteristic(String uuid) {
    final lower = uuid.toLowerCase();
    final matches = _profiles.where((profile) {
      final filter = profile.characteristicFilter?.trim().toLowerCase();
      return filter != null && filter.isNotEmpty && lower.contains(filter);
    }).toList();
    return matches.length == 1 ? matches.single : null;
  }
}

/// Hardware packet caps constrain both negotiated and requested BLE MTU.
KoiConnectionConfig koiResolveConnectionConfig(
  KoiConnectionConfig config,
  KoiPrinterProfile? profile,
) {
  if (config is KoiBleConnectionConfig && profile?.maxMtu != null) {
    final cap = profile!.maxMtu!;
    if (cap < 23) {
      throw const FormatException('Profile maxMtu must be at least 23');
    }
    return config.copyWith(mtu: config.mtu < cap ? config.mtu : cap);
  }
  return config;
}

const _profileUnchanged = Object();
