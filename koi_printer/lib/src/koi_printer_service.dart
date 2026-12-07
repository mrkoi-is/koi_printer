import 'dart:async';

import 'package:koi_printer/src/koi_printer_factory.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/service/koi_hardware_status.dart';
import 'package:koi_printer/src/service/koi_print_job_queue.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// 打印服务 — 组合 command + connection 渲染、连接与模板展开的完整打印流程 API。
///
/// 适合单机场景。双机管理请使用 `KoiPrinterManager`。
///
/// 使用方式:
/// ```dart
/// final service = KoiPrinterService(
///   protocol: KoiCommandProtocol.escPos,
///   connectionType: KoiConnectionType.ble,
///   profileDb: profileDb, // 可选: 自动识别型号
/// );
///
/// await service.connect(config);
///
/// final result = await service.print(document);
/// switch (result) {
///   case KoiPrintSuccess(:final bytesSent):
///     print('Sent $bytesSent bytes');
///   case KoiPrintFailure(:final error):
///     print('Error: $error');
/// }
/// ```
class KoiPrinterService {
  /// 创建打印服务。
  ///
  /// [protocol] 指令协议。
  /// [connectionType] 连接类型。
  /// [profileDb] 可选, 传入后连接时自动识别型号并调整 QR 策略。
  /// [qrStrategy] QR 码渲染策略 (仅 ESC/POS, 若传了 profileDb 会被覆盖)。
  /// [renderer] 可选, 自定义渲染器 (覆盖 protocol 默认值)。
  /// [adapter] 可选, 自定义适配器 (覆盖 connectionType 默认值)。
  KoiPrinterService({
    required KoiCommandProtocol protocol,
    required KoiConnectionType connectionType,
    this.profileDb,
    this.profileId,
    KoiQrRenderStrategy? qrStrategy,
    KoiCommandRenderer? renderer,
    KoiPrinterAdapter? adapter,
  }) : // private fields keep public constructor names stable
       // ignore: prefer_initializing_formals // public protocol parameter
       _protocol = protocol,
       _qrStrategy = qrStrategy ?? KoiQrRenderStrategy.normal,
       _customRenderer = renderer,
       _adapter = adapter ?? KoiPrinterFactory.createAdapter(connectionType),
       _defaultQrStrategy = qrStrategy;

  final KoiCommandProtocol _protocol;
  KoiQrRenderStrategy _qrStrategy;
  final KoiCommandRenderer? _customRenderer;
  final KoiPrinterAdapter _adapter;
  final KoiQrRenderStrategy? _defaultQrStrategy;
  late final _queue = KoiPrintJobQueue(adapter: _adapter);

  /// 打印机能力数据库 (可选)。
  final KoiPrinterProfileDb? profileDb;

  /// Explicit model ID, resolved before name or characteristic hints.
  final String? profileId;

  /// 当前已匹配到的 Profile (只读)。
  KoiPrinterProfile? _matchedProfile;

  /// 当前已匹配的打印机 Profile。
  KoiPrinterProfile? get matchedProfile => _matchedProfile;

  /// 当前实际使用的渲染器。
  KoiCommandRenderer get _renderer =>
      _customRenderer ??
      KoiPrinterFactory.createRenderer(
        _protocol,
        qrStrategy: _qrStrategy,
        profile: _matchedProfile,
      );

  /// 当前连接状态。
  KoiConnectionState get connectionState => _adapter.state;

  /// 连接状态流 — 用于 UI 响应式更新。
  Stream<KoiConnectionState> get connectionStateStream => _adapter.stateStream;

  /// 是否已就绪。
  bool get isReady => _adapter.isReady;

  /// 连接到打印机。
  ///
  /// 如果设置了 [profileDb], 连接成功后会自动识别打印机型号,
  /// 并调整 QR 策略和其他能力参数。
  Future<void> connect(KoiConnectionConfig config) async {
    _matchedProfile = null;
    _qrStrategy = _defaultQrStrategy ?? KoiQrRenderStrategy.normal;
    final explicit = profileId == null ? null : profileDb?.findById(profileId!);
    if (profileId != null && explicit == null) {
      throw FormatException('Unknown printer profile ID: $profileId');
    }
    final resolved =
        explicit ??
        profileDb?.findByName(config.deviceName) ??
        (config is KoiBleConnectionConfig &&
                config.writeCharacteristicUuid != null
            ? profileDb?.findByCharacteristic(config.writeCharacteristicUuid!)
            : null);
    await _adapter.connect(koiResolveConnectionConfig(config, resolved));
    _matchedProfile = resolved;
    _qrStrategy =
        _defaultQrStrategy ??
        resolved?.bestQrStrategy ??
        KoiQrRenderStrategy.normal;
  }

  /// 断开连接。
  Future<void> disconnect() async {
    await _adapter.disconnect();
    _matchedProfile = null;
  }

  /// 查询打印机硬件状态。
  Future<KoiPrinterHardwareState> queryHardwareState() async =>
      (await queryStatus()).state;

  /// Detailed status using protocol capabilities instead of transport
  /// assumptions.
  Future<KoiHardwareStatus> queryStatus() =>
      koiQueryHardwareStatus(_adapter, _protocol);

  /// 打印文档。
  ///
  /// [document] 打印文档 (KoiTicketDocument 或 KoiLabelDocument)。
  /// [data] ForEach 模板数据 (可选)。
  /// [copies] 打印份数。
  Future<KoiPrintResult> print(
    KoiPrintDocument document, {
    Map<String, dynamic>? data,
    int copies = 1,
  }) => submit(
    KoiPrintRequest(
      documents: [document],
      data: data ?? const {},
      options: KoiPrintOptions(
        copies: copies,
        protocol: _protocol,
        qrStrategy: _defaultQrStrategy,
      ),
    ),
  );

  /// Unified, preflighted job entry point.
  Future<KoiPrintResult> submit(KoiPrintRequest request) => _queue.submit(
    KoiPrintRequest(
      jobId: request.jobId,
      documents: request.documents,
      data: request.data,
      options: request.options.copyWith(
        protocol: request.options.protocol ?? _protocol,
        qrStrategy: request.options.qrStrategy ?? _defaultQrStrategy,
      ),
    ),
    profile: _matchedProfile,
    renderer: _renderer,
  );

  /// Cancels the matching job and disconnects an active partial transfer.
  Future<void> cancel(String jobId) => _queue.cancel(jobId);

  /// 释放资源。
  Future<void> dispose() async {
    await _queue.close();
    await _adapter.dispose();
  }
}
