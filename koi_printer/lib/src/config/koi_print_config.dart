import 'package:koi_printer/src/config/koi_user_preferences.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer_command/koi_printer_command.dart';

/// 渲染器配置 — 从旧 XIIPrinterConfig 中拆出的渲染层字段。
class KoiRendererConfig {
  /// 创建渲染器配置实例。
  const KoiRendererConfig({
    this.protocol = KoiCommandProtocol.escPos,
    this.qrStrategy = KoiQrRenderStrategy.normal,
  });

  /// 指令协议。
  final KoiCommandProtocol protocol;

  /// QR 码渲染策略。
  final KoiQrRenderStrategy qrStrategy;

  /// 拷贝渲染器配置并可选覆盖属性。
  KoiRendererConfig copyWith({
    KoiCommandProtocol? protocol,
    KoiQrRenderStrategy? qrStrategy,
  }) {
    return KoiRendererConfig(
      protocol: protocol ?? this.protocol,
      qrStrategy: qrStrategy ?? this.qrStrategy,
    );
  }
}

/// 打印配置 — 从旧 XIIPrinterConfig + XIIPrintSettings 拆出的业务层字段。
/// 来源: 旧 XIIPrinterConfig + XIIPrintSettings
class KoiPrintConfig {
  /// 创建打印配置。
  const KoiPrintConfig({
    this.deviceRole = KoiDeviceRole.ticketDesktop,
    this.paperSize = KoiPaperSize.mm80,
    this.renderer = const KoiRendererConfig(),
    KoiCutBehavior? cutBehavior,
    this.printStyle = KoiPrintStyle.normal,
    this.labelStyle = KoiLabelStyle.style1,
    this.delayProfile = KoiDelayProfile.normal,
    this.stubType = KoiStubType.withStub,
    this.headerEmptyLines = 0,
    this.copies = 1,
  })
    // Keep the public cutBehavior parameter separate from the private field.
    // ignore: prefer_initializing_formals
    : _cutBehavior = cutBehavior;

  /// 从用户偏好设置 [KoiUserPreferences] 构建打印配置。
  ///
  /// ```dart
  /// final prefs = KoiUserPreferences(sharedPrefs);
  /// final config = KoiPrintConfig.fromPreferences(prefs);
  /// ```
  factory KoiPrintConfig.fromPreferences(
    KoiUserPreferences prefs, {
    KoiDeviceRole deviceRole = KoiDeviceRole.ticketDesktop,
    KoiPaperSize paperSize = KoiPaperSize.mm80,
    KoiRendererConfig renderer = const KoiRendererConfig(),
    KoiDelayProfile delayProfile = KoiDelayProfile.normal,
    int copies = 1,
  }) {
    return KoiPrintConfig(
      deviceRole: deviceRole,
      paperSize: paperSize,
      renderer: renderer,
      cutBehavior: prefs.isCutEnabled(KoiCutBehavior.cutPerCopy)
          ? null
          : KoiCutBehavior.noCut,
      printStyle: prefs.printStyle,
      labelStyle: prefs.labelStyle,
      delayProfile: delayProfile,
      stubType: prefs.stubType,
      headerEmptyLines: prefs.headerEmptyLines,
      copies: copies,
    );
  }

  /// 设备角色 (小票台式/便携, 标签台式/便携)。
  final KoiDeviceRole deviceRole;

  /// 纸张大小。
  final KoiPaperSize paperSize;

  /// 渲染器配置 (协议 + QR 策略)。
  final KoiRendererConfig renderer;

  final KoiCutBehavior? _cutBehavior;

  /// 切纸行为。未显式设置时，兼容旧版的逐份切纸默认值。
  KoiCutBehavior get cutBehavior => _cutBehavior ?? KoiCutBehavior.cutPerCopy;

  /// Whether the caller explicitly chose a cut behavior.
  bool get hasExplicitCutBehavior => _cutBehavior != null;

  /// 打印样式 (标准/大字)。
  final KoiPrintStyle printStyle;

  /// 标签样式 (6 种企业样式)。
  final KoiLabelStyle labelStyle;

  /// 延迟配置 (控制不同打印机的发送间隔)。
  final KoiDelayProfile delayProfile;

  /// 存根类型 (客户联 + 存根联 / 仅客户联 / 仅存根联)。
  final KoiStubType stubType;

  /// 收货联顶部空行数。
  final int headerEmptyLines;

  /// 打印份数。
  final int copies;

  /// 复制配置项。
  KoiPrintConfig copyWith({
    KoiDeviceRole? deviceRole,
    KoiPaperSize? paperSize,
    KoiRendererConfig? renderer,
    KoiCutBehavior? cutBehavior,
    KoiPrintStyle? printStyle,
    KoiLabelStyle? labelStyle,
    KoiDelayProfile? delayProfile,
    KoiStubType? stubType,
    int? headerEmptyLines,
    int? copies,
  }) {
    return KoiPrintConfig(
      deviceRole: deviceRole ?? this.deviceRole,
      paperSize: paperSize ?? this.paperSize,
      renderer: renderer ?? this.renderer,
      cutBehavior: cutBehavior ?? _cutBehavior,
      printStyle: printStyle ?? this.printStyle,
      labelStyle: labelStyle ?? this.labelStyle,
      delayProfile: delayProfile ?? this.delayProfile,
      stubType: stubType ?? this.stubType,
      headerEmptyLines: headerEmptyLines ?? this.headerEmptyLines,
      copies: copies ?? this.copies,
    );
  }

  /// 将打印机能力配置覆盖到当前配置上。
  /// Overlays hardware-specific settings from [KoiPrinterProfile].
  ///
  /// ```dart
  /// final profile = profileDb.findByName('芯烨 XT-423');
  /// final config = baseConfig.applyProfile(profile);
  /// ```
  KoiPrintConfig applyProfile(KoiPrinterProfile? profile) {
    if (profile == null) return this;
    return copyWith(
      renderer: renderer.copyWith(qrStrategy: profile.bestQrStrategy),
      delayProfile: profile.delayProfile,
      cutBehavior: profile.supportsCut ? null : KoiCutBehavior.noCut,
      paperSize: KoiPaperSize(
        widthDots: profile.dotsPerLine,
        widthMm: profile.paperWidthMm,
        dpi: profile.dpi,
      ),
    );
  }
}
