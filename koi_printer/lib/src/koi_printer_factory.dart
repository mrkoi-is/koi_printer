import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// 打印机工厂 — 根据协议和连接类型自动选择 renderer + adapter。
class KoiPrinterFactory {
  const KoiPrinterFactory._(); // coverage:ignore-line

  /// 根据协议创建对应的渲染器。
  static KoiCommandRenderer createRenderer(
    KoiCommandProtocol protocol, {
    KoiQrRenderStrategy qrStrategy = KoiQrRenderStrategy.normal,
    KoiPrinterProfile? profile,
  }) {
    return switch (protocol) {
      KoiCommandProtocol.escPos => KoiEscPosRenderer(
        defaultStrategy: qrStrategy,
        capabilities:
            profile?.escPosCapabilities ?? const KoiEscPosCapabilities(),
        supportsNativeQr: profile?.supportsQrCode ?? true,
      ),
      KoiCommandProtocol.tspl => KoiTsplRenderer(
        bitmapOneIsBlack: profile?.tsplBitmapOneIsBlack ?? false,
        maxWidthDots: profile?.dotsPerLine,
      ),
      KoiCommandProtocol.cpcl => KoiCpclRenderer(
        allowLegacyCut: profile?.cpclLegacyCut ?? false,
        useBinaryGraphics: profile?.cpclBinaryGraphics ?? false,
        maxWidthDots: profile?.dotsPerLine,
      ),
      KoiCommandProtocol.zpl => KoiZplRenderer(
        labelLengthAppliesToAllMedia:
            profile?.zplLabelLengthAppliesToAllMedia ?? true,
      ),
    };
  }

  /// 根据连接类型创建对应的适配器。
  static KoiPrinterAdapter createAdapter(KoiConnectionType type) {
    return switch (type) {
      KoiConnectionType.ble => KoiBleAdapter(),
      KoiConnectionType.classicBluetooth => KoiClassicBtAdapter(),
      KoiConnectionType.network => KoiNetworkAdapter(),
      KoiConnectionType.usb => throw UnimplementedError(
        'USB connections are not supported in koi_printer 0.3.0.',
      ),
    };
  }
}
