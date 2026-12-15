import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:koi_printer/src/config/koi_print_config.dart';
import 'package:koi_printer/src/config/koi_user_preferences.dart';
import 'package:koi_printer/src/koi_printer_factory.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/service/koi_compatibility.dart';
import 'package:koi_printer/src/service/koi_hardware_status.dart';
import 'package:koi_printer/src/service/koi_print_job_queue.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer/src/storage/koi_printer_storage.dart';
import 'package:koi_printer/src/template/koi_print_template.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

class _PrinterBinding {
  Future<void> tail = Future<void>.value();
  int generation = 0;
  Object? transition;
  bool createdByManager = false;
  ({KoiDeviceInfo device, int generation, Future<void> done})? automatic;
  StreamSubscription<KoiConnectionState>? _states;

  void watch(KoiPrinterAdapter? adapter, VoidCallback notify) {
    if (_states != null) joinCleanup(unsubscribe());
    _states = adapter?.stateStream.listen((_) => notify());
  }

  Future<void> unsubscribe() async {
    final cancellation = _states?.cancel();
    _states = null;
    await cancellation;
  }

  // A synchronous adapter setter cannot await cleanup. Keep it with the
  // binding so a subsequent connect or close always joins that work.
  void joinCleanup(Future<void> cleanup) {
    tail = Future.wait([tail, cleanup]).then<void>(
      (_) {},
      onError: (Object error, StackTrace _) {
        debugPrint('Replaced printer cleanup: $error');
      },
    );
  }
}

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
    _ticketProfile = _attachedProfile(_ticketAdapter);
    _labelProfile = _attachedProfile(_labelAdapter);
    _ticketBinding.watch(_ticketAdapter, notifyListeners);
    _labelBinding.watch(_labelAdapter, notifyListeners);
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
  final _ticketBinding = _PrinterBinding();
  final _labelBinding = _PrinterBinding();
  bool _disposed = false;
  Future<void>? _closeTask;
  bool _notifierDisposed = false;

  void _ensureActive() {
    if (_disposed) throw StateError('Printer manager is closed');
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Timer? _autoConnectTimer;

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
    await Future.wait([
      _connectStoredPrinter(ticket: true),
      _connectStoredPrinter(ticket: false),
    ]);
  }

  /// 断开所有打印机。
  Future<void> disconnectAll() async {
    stopAutoConnect();
    await Future.wait([disconnectTicketPrinter(), disconnectLabelPrinter()]);
  }

  /// 取消小票队列并断开小票打印机。
  Future<void> disconnectTicketPrinter() => _disconnectPrinter(ticket: true);

  /// 取消标签队列并断开标签打印机。
  Future<void> disconnectLabelPrinter() => _disconnectPrinter(ticket: false);

  Future<void> _disconnectPrinter({required bool ticket}) {
    final binding = _bindingFor(ticket);
    final generation = ++binding.generation;
    final disconnect = _duringBinding(binding, () async {
      await _queueFor(ticket).interrupt();
      if (generation != binding.generation) return;
      await _adapterFor(ticket)?.disconnect();
      if (generation != binding.generation) return;
      _setProfile(ticket, null);
    });
    // Cancel the current link promptly. A new binding still waits for cleanup.
    binding.tail = Future.wait([binding.tail, disconnect]).then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return disconnect;
  }

  /// 连接小票打印机。
  Future<void> connectTicketPrinter(
    KoiConnectionConfig config, {
    String? profileId,
  }) => _connectPrinter(config, profileId, ticket: true);

  /// 连接标签打印机。
  Future<void> connectLabelPrinter(
    KoiConnectionConfig config, {
    String? profileId,
  }) => _connectPrinter(config, profileId, ticket: false);

  Future<void> _connectPrinter(
    KoiConnectionConfig config,
    String? profileId, {
    required bool ticket,
  }) => _bindPrinter(
    KoiDeviceInfo(
      name: config.deviceName,
      config: config,
      profileId: profileId,
    ),
    ticket: ticket,
    reuse: false,
    generation: ++_bindingFor(ticket).generation,
  );

  /// 绑定小票打印机适配器。
  void setTicketAdapter(KoiPrinterAdapter adapter) =>
      _setAdapter(adapter, ticket: true);

  /// 绑定标签打印机适配器。
  void setLabelAdapter(KoiPrinterAdapter adapter) =>
      _setAdapter(adapter, ticket: false);

  void _setAdapter(KoiPrinterAdapter adapter, {required bool ticket}) {
    _ensureActive();
    if (adapter.state == KoiConnectionState.disposed) {
      throw ArgumentError('Adapter is disposed');
    }
    final binding = _bindingFor(ticket);
    final previous = _adapterFor(ticket);
    final replaced = !identical(previous, adapter);
    binding.generation++;
    _setProfile(ticket, _attachedProfile(adapter));
    _attachAdapter(adapter, ticket: ticket);
    if (replaced) {
      // Manual replacement returns an injected adapter to its caller. A
      // factory-created adapter has no other owner to release its link.
      final owned = binding.createdByManager;
      binding.createdByManager = false;
      if (owned &&
          previous != null &&
          !identical(previous, _adapterFor(!ticket))) {
        binding.joinCleanup(Future<void>.sync(previous.dispose));
      }
    }
    binding.transition = null;
    notifyListeners();
  }

  KoiPrinterProfile? _attachedProfile(KoiPrinterAdapter? adapter) {
    final config = adapter?.config;
    return config == null
        ? null
        : resolveProfile(
            KoiDeviceInfo(name: config.deviceName, config: config),
          );
  }

  // ── 自动连接 ──

  /// 启动自动连接定时器。
  /// 来源: 旧 startAutoConnectTimer (3s 间隔)
  void startAutoConnect({Duration interval = const Duration(seconds: 3)}) {
    _ensureActive();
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
    if (device.profileId != null) {
      final profile = profileDb?.findById(device.profileId!);
      if (profile == null) {
        throw FormatException(
          'Unknown printer profile ID: ${device.profileId}',
        );
      }
      return profile;
    }
    return profileDb?.findByName(device.name) ??
        (device.config is KoiBleConnectionConfig &&
                (device.config as KoiBleConnectionConfig)
                        .writeCharacteristicUuid !=
                    null
            ? profileDb?.findByCharacteristic(
                (device.config as KoiBleConnectionConfig)
                    .writeCharacteristicUuid!,
              )
            : null);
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
    final configured = base.applyProfile(profile);
    if (deviceRole != KoiDeviceRole.labelDesktop &&
        deviceRole != KoiDeviceRole.labelPortable) {
      return configured;
    }
    final protocol =
        profile?.protocols
            .where((value) => value != KoiCommandProtocol.escPos)
            .firstOrNull ??
        KoiCommandProtocol.tspl;
    return configured.copyWith(
      renderer: configured.renderer.copyWith(protocol: protocol),
      cutBehavior: protocol == KoiCommandProtocol.zpl
          ? KoiCutBehavior.noCut
          : null,
    );
  }

  // ── 状态查询 ──

  /// 查询小票打印机硬件状态。
  Future<KoiPrinterHardwareState> checkTicketStatus() =>
      _checkStatus(KoiCommandProtocol.escPos, ticket: true);

  /// Queries the label printer using [protocol] or its single-protocol profile.
  Future<KoiPrinterHardwareState> checkLabelStatus({
    KoiCommandProtocol? protocol,
  }) => _checkStatus(
    protocol ?? _labelProfile?.protocols.singleOrNull,
    ticket: false,
  );

  Future<KoiPrinterHardwareState> _checkStatus(
    KoiCommandProtocol? protocol, {
    required bool ticket,
  }) async {
    final binding = _bindingFor(ticket);
    final adapter = _adapterFor(ticket);
    if (_disposed ||
        binding.transition != null ||
        adapter == null ||
        !adapter.isReady) {
      return KoiPrinterHardwareState.unknown;
    }
    if (protocol == null) return KoiPrinterHardwareState.unsupported;
    final generation = binding.generation;
    final result = await koiQueryHardwareStatus(adapter, protocol);
    return !_disposed &&
            binding.transition == null &&
            generation == binding.generation &&
            identical(adapter, _adapterFor(ticket))
        ? result.state
        : KoiPrinterHardwareState.unknown;
  }

  // ── 打印 ──

  /// 打印小票 (模板模式)。
  Future<KoiPrintResult> printTicket<T>({
    required KoiTicketTemplate<T> template,
    required T data,
    required KoiPrintConfig config,
  }) async {
    final documents = template.build(data, config);
    return _enqueue(documents, config, ticket: true);
  }

  /// 打印小票 (文档模式 — 支持 ForEach 模板变量)。
  Future<KoiPrintResult> printTicketDocument(
    KoiTicketDocument document, {
    required KoiPrintConfig config,
    Map<String, dynamic>? templateData,
  }) async {
    return _enqueue([document], config, ticket: true, data: templateData);
  }

  /// 打印标签 (模板模式)。
  Future<KoiPrintResult> printLabel<T>({
    required KoiLabelTemplate<T> template,
    required T data,
    required KoiPrintConfig config,
  }) async {
    final documents = template.build(data, config);
    return _enqueue(documents, config, ticket: false);
  }

  /// 打印标签 (文档模式)。
  Future<KoiPrintResult> printLabelDocument(
    KoiLabelDocument document, {
    required KoiPrintConfig config,
    Map<String, dynamic>? templateData,
  }) async {
    return _enqueue([document], config, ticket: false, data: templateData);
  }

  /// Attaches firmware evidence only to the selected, stable binding.
  void bindFirmware(KoiFirmwareBinding? value, {required bool ticket}) {
    _ensureActive();
    if (value != null &&
        (_bindingFor(ticket).transition != null ||
            value.profileId != _profileFor(ticket)?.id)) {
      throw StateError('Firmware does not match the active profile');
    }
    _queueFor(ticket).bindFirmware(value);
  }

  /// Validates and snapshots the request before scheduling transmission.
  Future<KoiPrintResult> submit(KoiPrintRequest request) {
    _ensureActive();
    final ticket = request.program == null
        ? request.documents.firstOrNull is KoiTicketDocument
        : request.program!.protocol == KoiCommandProtocol.escPos;
    if (_bindingFor(ticket).transition != null) {
      return Future.value(_bindingInProgress(request.jobId));
    }
    return _queueFor(ticket).submit(
      request,
      profile: _profileFor(ticket),
      userCutBehavior: preferences == null
          ? null
          : preferences!.isCutEnabled(KoiCutBehavior.cutPerCopy)
          ? KoiCutBehavior.cutPerCopy
          : KoiCutBehavior.noCut,
    );
  }

  /// Cancels the matching job and disconnects an active partial transfer.
  Future<void> cancel(String jobId) =>
      Future.wait([_ticketQueue.cancel(jobId), _labelQueue.cancel(jobId)]);

  // ── 内部方法 ──

  Future<KoiPrintResult> _enqueue(
    List<KoiPrintDocument> docs,
    KoiPrintConfig config, {
    required bool ticket,
    Map<String, dynamic>? data,
  }) {
    _ensureActive();
    if (_bindingFor(ticket).transition != null) {
      return Future.value(_bindingInProgress());
    }
    return _queueFor(ticket).enqueue(
      KoiPrintJob(
        documents: docs,
        config: config,
        copies: config.copies,
        data: data ?? const {},
      ),
      profile: _profileFor(ticket),
    );
  }

  static KoiPrintFailure _bindingInProgress([String jobId = '']) =>
      KoiPrintFailure(
        error: '打印机连接正在切换',
        errorCode: 'disconnected',
        jobId: jobId,
      );

  _PrinterBinding _bindingFor(bool ticket) =>
      ticket ? _ticketBinding : _labelBinding;

  KoiPrintJobQueue _queueFor(bool ticket) =>
      ticket ? _ticketQueue : _labelQueue;

  KoiPrinterAdapter? _adapterFor(bool ticket) =>
      ticket ? _ticketAdapter : _labelAdapter;

  KoiPrinterProfile? _profileFor(bool ticket) =>
      ticket ? _ticketProfile : _labelProfile;

  KoiDeviceInfo? _storedPrinter(bool ticket) =>
      ticket ? storage.getTicketPrinter() : storage.getLabelPrinter();

  void _setProfile(bool ticket, KoiPrinterProfile? profile) {
    if (ticket) {
      _ticketProfile = profile;
    } else {
      _labelProfile = profile;
    }
  }

  Future<void> _duringBinding(
    _PrinterBinding binding,
    Future<void> Function() connect,
  ) async {
    // Close admission in the caller's turn, before any wait on the old link.
    final token = binding.transition = Object();
    try {
      await connect();
    } finally {
      if (identical(binding.transition, token)) {
        binding.transition = null;
        notifyListeners();
      }
    }
  }

  Future<void> _connectStoredPrinter({required bool ticket}) async {
    if (_disposed) return;
    final device = _storedPrinter(ticket);
    if (device == null) return;
    final binding = _bindingFor(ticket);
    final generation = binding.generation;
    final pending = binding.automatic;
    if (pending != null &&
        pending.generation == generation &&
        _sameDevice(pending.device, device)) {
      return pending.done;
    }
    final done =
        _bindPrinter(
          device,
          ticket: ticket,
          reuse: true,
          generation: generation,
        ).then<void>(
          (_) {},
          onError: (Object error, StackTrace _) {
            if (error is KoiConnectionException &&
                error.code == KoiConnectionErrorCode.cancelled) {
              return;
            }
            final role = ticket ? 'ticket' : 'label';
            debugPrint('KoiPrinterManager: $role connect error: $error');
          },
        );
    binding.automatic = (device: device, generation: generation, done: done);
    try {
      await done;
    } finally {
      if (identical(binding.automatic?.done, done)) binding.automatic = null;
    }
  }

  Future<void> _bindPrinter(
    KoiDeviceInfo device, {
    required bool ticket,
    required bool reuse,
    required int generation,
  }) async {
    _ensureActive();
    final binding = _bindingFor(ticket);
    final queue = _queueFor(ticket);
    final profile = resolveProfile(device);
    final config = koiResolveConnectionConfig(device.config, profile)
      ..validate();
    final resolved = device.copyWith(config: config);

    bool isCurrent() =>
        !_disposed &&
        generation == binding.generation &&
        (!reuse || _sameDevice(device, _storedPrinter(ticket)));

    void ensureCurrent() {
      _ensureActive();
      if (isCurrent()) return;
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.cancelled,
        operation: 'connect',
        message: 'Printer selection changed',
      );
    }

    bool canReuse(KoiPrinterAdapter? adapter) =>
        reuse &&
        adapter != null &&
        _isConnectingOrReady(adapter) &&
        !_needsAdapterReplacement(adapter, resolved) &&
        identical(_profileFor(ticket), profile) &&
        identical(queue.adapter, adapter);

    if (canReuse(_adapterFor(ticket))) return;
    await _duringBinding(binding, () {
      final operation = binding.tail.then((_) async {
        ensureCurrent();
        if (canReuse(_adapterFor(ticket))) return;
        final adapter = await _resolveAdapterFor(
          resolved,
          ticket: ticket,
          ensureCurrent: ensureCurrent,
        );
        ensureCurrent();
        if (_isConnectingOrReady(adapter) &&
            !identical(_profileFor(ticket), profile)) {
          await queue.interrupt();
          ensureCurrent();
          await adapter.disconnect();
        } else {
          await queue.waitUntilIdle();
        }
        ensureCurrent();
        // READY can arrive before connect returns. Attach the queue only
        // after confirming the connection and profile are still current.
        queue.adapter = null;
        await adapter.connect(config);
        if (!isCurrent()) await adapter.disconnect();
        ensureCurrent();
        _setProfile(ticket, profile);
        queue.adapter = adapter;
      });
      binding.tail = operation.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
      return operation;
    });
  }

  bool _sameDevice(KoiDeviceInfo first, KoiDeviceInfo? second) =>
      second != null &&
      first.name == second.name &&
      first.profileId == second.profileId &&
      _sameConnectionConfig(first.config, second.config);

  Future<KoiPrinterAdapter> _resolveAdapterFor(
    KoiDeviceInfo device, {
    required bool ticket,
    required void Function() ensureCurrent,
  }) async {
    ensureCurrent();
    var current = _adapterFor(ticket);
    if (!_needsAdapterReplacement(current, device)) return current!;

    final previous = current;
    await _queueFor(ticket).interrupt();
    ensureCurrent();
    current = _adapterFor(ticket);
    if (!identical(current, previous) &&
        !_needsAdapterReplacement(current, device)) {
      return current!;
    }

    await current?.dispose();
    ensureCurrent();
    final replacement = _adapterFactory(device.connectionType);
    _bindingFor(ticket).createdByManager = true;
    _attachAdapter(replacement, ticket: ticket);
    notifyListeners();
    return replacement;
  }

  void _attachAdapter(KoiPrinterAdapter adapter, {required bool ticket}) {
    if (ticket) {
      _ticketAdapter = adapter;
    } else {
      _labelAdapter = adapter;
    }
    _queueFor(ticket).adapter = adapter;
    _bindingFor(ticket).watch(adapter, notifyListeners);
  }

  bool _needsAdapterReplacement(
    KoiPrinterAdapter? current,
    KoiDeviceInfo device,
  ) {
    return current == null ||
        current.state == KoiConnectionState.disposed ||
        current.connectionType != device.connectionType ||
        (_isConnectingOrReady(current) &&
            current.config != null &&
            !_sameConnectionConfig(current.config!, device.config));
  }

  bool _isConnectingOrReady(KoiPrinterAdapter adapter) {
    return switch (adapter.state) {
      KoiConnectionState.connecting ||
      KoiConnectionState.connected ||
      KoiConnectionState.discovering ||
      KoiConnectionState.ready => true,
      KoiConnectionState.disposed ||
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

  /// Invalidates pending bindings synchronously, then awaits resource cleanup.
  Future<void> close() {
    if (_closeTask != null) return _closeTask!;
    _disposed = true;
    stopAutoConnect();
    return _closeTask = _closeResources();
  }

  Future<void> _closeResources() async {
    Object? firstError;
    StackTrace? firstStack;
    Future<void> attempt(Future<void> Function() action) async {
      try {
        await action();
      } on Object catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
    }

    await attempt(() async {
      await Future.wait([
        _ticketBinding.unsubscribe(),
        _labelBinding.unsubscribe(),
      ]);
    });
    await attempt(() async {
      await Future.wait([_ticketQueue.close(), _labelQueue.close()]);
    });
    await attempt(() async {
      await Future.wait([
        _ticketAdapter?.dispose() ?? Future<void>.value(),
        _labelAdapter?.dispose() ?? Future<void>.value(),
      ]);
    });
    await attempt(() async {
      await Future.wait([_ticketBinding.tail, _labelBinding.tail]);
    });
    if (firstError != null) Error.throwWithStackTrace(firstError!, firstStack!);
  }

  @override
  void dispose() {
    if (_notifierDisposed) return;
    _notifierDisposed = true;
    unawaited(
      close().catchError((Object error) {
        debugPrint('Printer manager close failed: $error');
      }),
    );
    super.dispose();
  }
}
