import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:koi_printer/src/config/koi_print_config.dart';
import 'package:koi_printer/src/config/koi_user_preferences.dart';
import 'package:koi_printer/src/koi_printer_factory.dart';
import 'package:koi_printer/src/koi_template_engine.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/service/koi_print_job_queue.dart';
import 'package:koi_printer/src/storage/koi_printer_storage.dart';
import 'package:koi_printer/src/template/koi_print_template.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// 打印机管理器 — 同时管理小票机 + 标签机。
/// Dual-printer manager supporting ticket + label printers simultaneously.
///
/// 来源: 旧 XIIPrinterService (292 LOC, Singleton)
/// 改进: 构造函数注入, 独立队列, 无 Singleton。
///
/// 使用方式:
/// ```dart
/// final manager = KoiPrinterManager(storage: storage);
/// await manager.connectAll();
///
/// final result = await manager.printTicket(
///   template: SenderTicketTemplate(),
///   data: ticketInfo,
///   config: config,
/// );
/// ```
class KoiPrinterManager extends ChangeNotifier {
  /// 初始化打印机管理器。
  ///
  /// [profileDb] 可选, 传入后连接时自动识别型号并注入最佳配置。
  /// [preferences] 可选, 传入后可通过 [configFromPreferences] 自动读取用户偏好。
  KoiPrinterManager({
    required this.storage,
    this.profileDb,
    this.preferences,
    KoiPrinterAdapter? ticketAdapter,
    KoiPrinterAdapter? labelAdapter,
    KoiPrinterAdapter Function(KoiConnectionType)? adapterFactory,
  }) : // private fields keep public constructor names stable
       // ignore: prefer_initializing_formals // public ticket adapter parameter
       _ticketAdapter = ticketAdapter,
       // ignore: prefer_initializing_formals // public label adapter parameter
       _labelAdapter = labelAdapter,
       _adapterFactory = adapterFactory ?? KoiPrinterFactory.createAdapter {
    _ticketQueue = KoiPrintJobQueue(adapter: _ticketAdapter);
    _labelQueue = KoiPrintJobQueue(adapter: _labelAdapter);
  }

  /// 设备存储。
  final KoiPrinterStorage storage;

  /// 打印机能力数据库 (可选)。
  final KoiPrinterProfileDb? profileDb;

  /// 用户偏好设置 (可选)。
  final KoiUserPreferences? preferences;

  KoiPrinterAdapter? _ticketAdapter;
  KoiPrinterAdapter? _labelAdapter;
  final KoiPrinterAdapter Function(KoiConnectionType) _adapterFactory;
  late final KoiPrintJobQueue _ticketQueue;
  late final KoiPrintJobQueue _labelQueue;
  Future<void> _bindingTail = Future<void>.value();

  Timer? _autoConnectTimer;

  final _templateEngine = const KoiTemplateEngine();

  /// 当前已匹配到的小票打印机 Profile (连接后自动识别)。
  KoiPrinterProfile? _ticketProfile;

  /// 当前已匹配到的标签打印机 Profile (连接后自动识别)。
  KoiPrinterProfile? _labelProfile;

  /// 当前小票打印机 Profile (只读)。
  KoiPrinterProfile? get ticketProfile => _ticketProfile;

  /// 当前标签打印机 Profile (只读)。
  KoiPrinterProfile? get labelProfile => _labelProfile;

  // ── 适配器访问 ──

  /// 小票打印机适配器。
  KoiPrinterAdapter? get ticketAdapter => _ticketAdapter;

  /// 标签打印机适配器。
  KoiPrinterAdapter? get labelAdapter => _labelAdapter;

  /// 小票打印机连接状态。
  KoiConnectionState get ticketState =>
      _ticketAdapter?.state ?? KoiConnectionState.disconnected;

  /// 标签打印机连接状态。
  KoiConnectionState get labelState =>
      _labelAdapter?.state ?? KoiConnectionState.disconnected;

  // ── 连接管理 ──

  /// 连接所有已绑定的打印机。
  Future<void> connectAll() async {
    await Future.wait([_connectTicket(), _connectLabel()]);
  }

  /// 断开所有打印机。
  Future<void> disconnectAll() async {
    stopAutoConnect();
    await Future.wait([disconnectTicketPrinter(), disconnectLabelPrinter()]);
  }

  /// 取消小票队列并断开小票打印机。
  Future<void> disconnectTicketPrinter() async {
    await _ticketQueue.clear();
    await _ticketQueue.waitUntilIdle();
    await _ticketAdapter?.disconnect();
    _ticketProfile = null;
    notifyListeners();
  }

  /// 取消标签队列并断开标签打印机。
  Future<void> disconnectLabelPrinter() async {
    await _labelQueue.clear();
    await _labelQueue.waitUntilIdle();
    await _labelAdapter?.disconnect();
    _labelProfile = null;
    notifyListeners();
  }

  /// 连接小票打印机。
  Future<void> connectTicketPrinter(KoiConnectionConfig config) async {
    final adapter = _ticketAdapter;
    if (adapter == null) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'connectTicketPrinter',
        message: 'Ticket printer adapter is not configured.',
      );
    }
    await _ticketQueue.waitUntilIdle();
    await adapter.connect(config);
    _ticketQueue.adapter = _ticketAdapter;
  }

  /// 连接标签打印机。
  Future<void> connectLabelPrinter(KoiConnectionConfig config) async {
    final adapter = _labelAdapter;
    if (adapter == null) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'connectLabelPrinter',
        message: 'Label printer adapter is not configured.',
      );
    }
    await _labelQueue.waitUntilIdle();
    await adapter.connect(config);
    _labelQueue.adapter = _labelAdapter;
  }

  /// 绑定小票打印机适配器。
  void setTicketAdapter(KoiPrinterAdapter adapter) {
    _ticketAdapter = adapter;
    _ticketQueue.adapter = adapter;
    notifyListeners();
  }

  /// 绑定标签打印机适配器。
  void setLabelAdapter(KoiPrinterAdapter adapter) {
    _labelAdapter = adapter;
    _labelQueue.adapter = adapter;
    notifyListeners();
  }

  // ── 自动连接 ──

  /// 启动自动连接定时器。
  /// 来源: 旧 startAutoConnectTimer (3s 间隔)
  void startAutoConnect({Duration interval = const Duration(seconds: 3)}) {
    stopAutoConnect();
    _autoConnectTimer = Timer.periodic(interval, (_) => connectAll());
  }

  /// 停止自动连接。
  void stopAutoConnect() {
    _autoConnectTimer?.cancel();
    _autoConnectTimer = null;
  }

  // ── Profile 自动识别 ──

  /// 根据设备名/特征 UUID 自动查找 Profile。
  /// 连接成功后调用, 或外部手动调用。
  KoiPrinterProfile? resolveProfile(KoiDeviceInfo device) {
    if (profileDb == null) return null;
    // 优先按名称匹配
    return profileDb!.findByName(device.name);
  }

  /// 从用户偏好 + Profile 构建完整配置。
  /// 便捷方法, 将 UserPreferences 和 Profile 两个孤岛同时接入。
  KoiPrintConfig configFromPreferences({
    KoiPrinterProfile? profile,
    KoiDeviceRole deviceRole = KoiDeviceRole.ticketDesktop,
    int copies = 1,
  }) {
    final base = preferences != null
        ? KoiPrintConfig.fromPreferences(
            preferences!,
            deviceRole: deviceRole,
            copies: copies,
          )
        : KoiPrintConfig(deviceRole: deviceRole, copies: copies);
    return base.applyProfile(profile);
  }

  // ── 状态查询 ──

  /// 查询小票打印机硬件状态。
  Future<KoiPrinterHardwareState> checkTicketStatus() async {
    return _ticketAdapter?.queryHardwareState() ??
        Future.value(KoiPrinterHardwareState.unknown);
  }

  /// 查询标签打印机硬件状态。
  Future<KoiPrinterHardwareState> checkLabelStatus() async {
    return _labelAdapter?.queryHardwareState() ??
        Future.value(KoiPrinterHardwareState.unknown);
  }

  // ── 打印 ──

  /// 打印小票 (模板模式)。
  Future<KoiPrintResult> printTicket<T>({
    required KoiTicketTemplate<T> template,
    required T data,
    required KoiPrintConfig config,
  }) async {
    final documents = template.build(data, config);
    return _enqueueTicket(documents, config);
  }

  /// 打印小票 (文档模式 — 支持 ForEach 模板变量)。
  Future<KoiPrintResult> printTicketDocument(
    KoiTicketDocument document, {
    required KoiPrintConfig config,
    Map<String, List<Map<String, String>>>? templateData,
  }) async {
    final expanded = templateData != null
        ? _templateEngine.expandTicket(document, templateData)
        : document;
    return _enqueueTicket([expanded], config);
  }

  /// 打印标签 (模板模式)。
  Future<KoiPrintResult> printLabel<T>({
    required KoiLabelTemplate<T> template,
    required T data,
    required KoiPrintConfig config,
  }) async {
    final documents = template.build(data, config);
    return _enqueueLabel(documents, config);
  }

  /// 打印标签 (文档模式)。
  Future<KoiPrintResult> printLabelDocument(
    KoiLabelDocument document, {
    required KoiPrintConfig config,
  }) async {
    return _enqueueLabel([document], config);
  }

  // ── 内部方法 ──

  Future<KoiPrintResult> _enqueueTicket(
    List<KoiTicketDocument> docs,
    KoiPrintConfig config,
  ) async {
    return _ticketQueue.enqueue(
      KoiPrintJob(documents: docs, config: config, copies: config.copies),
    );
  }

  Future<KoiPrintResult> _enqueueLabel(
    List<KoiLabelDocument> docs,
    KoiPrintConfig config,
  ) async {
    return _labelQueue.enqueue(
      KoiPrintJob(documents: docs, config: config, copies: config.copies),
    );
  }

  Future<void> _connectTicket() async {
    final device = storage.getTicketPrinter();
    if (device == null) return;

    try {
      final adapter = await _ticketAdapterFor(device, ticket: true);
      if (_isConnectingOrReady(adapter)) return;

      await adapter.connect(device.config);
      // 连接成功后自动识别型号
      _ticketProfile = resolveProfile(device);
    } on Object catch (e) {
      debugPrint('KoiPrinterManager: ticket connect error: $e');
    }
  }

  Future<void> _connectLabel() async {
    final device = storage.getLabelPrinter();
    if (device == null) return;

    try {
      final adapter = await _ticketAdapterFor(device, ticket: false);
      if (_isConnectingOrReady(adapter)) return;

      await adapter.connect(device.config);
      // 连接成功后自动识别型号
      _labelProfile = resolveProfile(device);
    } on Object catch (e) {
      debugPrint('KoiPrinterManager: label connect error: $e');
    }
  }

  /// Ensures an automatic reconnect cannot reuse an adapter for a stale
  /// binding. A disconnected adapter with the same transport may safely be
  /// reconfigured by [KoiPrinterAdapter.connect], but an active connection to
  /// a different endpoint must be released first.
  Future<KoiPrinterAdapter> _ticketAdapterFor(
    KoiDeviceInfo device, {
    required bool ticket,
  }) => _serializeBinding(
    () => _resolveAdapterFor(device, ticket: ticket),
  );

  Future<KoiPrinterAdapter> _resolveAdapterFor(
    KoiDeviceInfo device, {
    required bool ticket,
  }) async {
    var current = ticket ? _ticketAdapter : _labelAdapter;
    if (!_needsAdapterReplacement(current, device)) return current!;

    final queue = ticket ? _ticketQueue : _labelQueue;
    await queue.waitUntilIdle();
    current = ticket ? _ticketAdapter : _labelAdapter;
    if (!_needsAdapterReplacement(current, device)) return current!;

    await current?.dispose();
    final replacement = _adapterFactory(device.connectionType);
    if (ticket) {
      _ticketAdapter = replacement;
      _ticketQueue.adapter = replacement;
    } else {
      _labelAdapter = replacement;
      _labelQueue.adapter = replacement;
    }
    notifyListeners();
    return replacement;
  }

  bool _needsAdapterReplacement(
    KoiPrinterAdapter? current,
    KoiDeviceInfo device,
  ) {
    return current == null ||
        current.connectionType != device.connectionType ||
        (_isConnectingOrReady(current) &&
            current.config != null &&
            !_sameConnectionConfig(current.config!, device.config));
  }

  Future<T> _serializeBinding<T>(Future<T> Function() operation) {
    final result = _bindingTail.then((_) => operation());
    _bindingTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  bool _isConnectingOrReady(KoiPrinterAdapter adapter) {
    return switch (adapter.state) {
      KoiConnectionState.connecting ||
      KoiConnectionState.connected ||
      KoiConnectionState.discovering ||
      KoiConnectionState.ready => true,
      KoiConnectionState.disconnected ||
      KoiConnectionState.disconnecting => false,
    };
  }

  bool _sameConnectionConfig(
    KoiConnectionConfig left,
    KoiConnectionConfig right,
  ) {
    if (left.connectionType != right.connectionType ||
        left.autoReconnect != right.autoReconnect ||
        left.connectionTimeout != right.connectionTimeout) {
      return false;
    }
    if (left is KoiBleConnectionConfig && right is KoiBleConnectionConfig) {
      return left.deviceName == right.deviceName &&
          left.deviceId == right.deviceId &&
          left.mtu == right.mtu &&
          _sameNullableText(left.serviceUuid, right.serviceUuid) &&
          _sameNullableText(
            left.writeCharacteristicUuid,
            right.writeCharacteristicUuid,
          ) &&
          _sameNullableText(
            left.notifyCharacteristicUuid,
            right.notifyCharacteristicUuid,
          );
    }
    if (left is KoiClassicBluetoothConnectionConfig &&
        right is KoiClassicBluetoothConnectionConfig) {
      return left.deviceName == right.deviceName &&
          left.address == right.address &&
          _sameNullableText(left.serviceUuid, right.serviceUuid) &&
          left.mfiProtocol == right.mfiProtocol;
    }
    if (left is KoiNetworkConnectionConfig &&
        right is KoiNetworkConnectionConfig) {
      return left.deviceName == right.deviceName &&
          left.host == right.host &&
          left.port == right.port;
    }
    return false;
  }

  bool _sameNullableText(String? left, String? right) =>
      left?.trim().toLowerCase() == right?.trim().toLowerCase();

  /// 释放资源。
  @override
  void dispose() {
    stopAutoConnect();
    unawaited(_ticketQueue.clear());
    unawaited(_labelQueue.clear());
    _ticketAdapter?.dispose().ignore();
    _labelAdapter?.dispose().ignore();
    super.dispose();
  }
}
