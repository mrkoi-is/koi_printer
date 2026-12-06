import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';

import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:universal_ble/universal_ble.dart' show BleUuidParser;

/// 强类型连接配置基类。
///
/// 配置与具体的物理传输介质严格绑定，防止持久化保存的 TCP 端点被误用作 BLE 标识符。
sealed class KoiConnectionConfig {
  /// 创建基础连接配置。
  const KoiConnectionConfig({
    required this.deviceName,
    this.autoReconnect = false,
    this.connectionTimeout = const Duration(seconds: 5),
  });

  /// 从 Schema-v2 Map 数据反序列化强类型连接配置。
  factory KoiConnectionConfig.fromMap(
    Map<String, dynamic> map, {
    String? defaultDeviceName,
  }) {
    final type = map['type'] as String?;
    final deviceName =
        map['deviceName'] as String? ?? defaultDeviceName ?? 'Unknown printer';
    final timeout = Duration(
      milliseconds: (map['connectionTimeoutMs'] as num? ?? 5000).toInt(),
    );
    switch (type) {
      case 'ble':
        return KoiBleConnectionConfig(
          deviceName: deviceName,
          deviceId: map['deviceId'] as String,
          mtu: (map['mtu'] as num? ?? 512).toInt(),
          serviceUuid: map['serviceUuid'] as String?,
          writeCharacteristicUuid:
              map['writeCharacteristicUuid'] as String? ??
              map['characteristicUuid'] as String?,
          notifyCharacteristicUuid: map['notifyCharacteristicUuid'] as String?,
          autoReconnect: map['autoReconnect'] as bool? ?? false,
          connectionTimeout: timeout,
        );
      case 'classicBluetooth':
        return KoiClassicBluetoothConnectionConfig(
          deviceName: deviceName,
          address: map['address'] as String,
          serviceUuid: map['serviceUuid'] as String?,
          mfiProtocol: map['mfiProtocol'] as String?,
          autoReconnect: map['autoReconnect'] as bool? ?? false,
          connectionTimeout: timeout,
        );
      case 'network':
        return KoiNetworkConnectionConfig(
          deviceName: deviceName,
          host: map['host'] as String,
          port: (map['port'] as num? ?? 9100).toInt(),
          autoReconnect: map['autoReconnect'] as bool? ?? false,
          connectionTimeout: timeout,
        );
      default:
        throw FormatException('未知连接配置类型: $type');
    }
  }

  /// 打印机显示名称。
  final String deviceName;

  /// 是否在非预期断开时自动重连。
  final bool autoReconnect;

  /// 单次连接尝试的最大超时时间。
  final Duration connectionTimeout;

  /// 该配置所对应的传输类型。
  KoiConnectionType get connectionType;

  /// 用于存储与诊断的稳定设备唯一标识。
  String get deviceId;

  /// Validates transport identifiers and limits before opening a connection.
  void validate() {
    final valid =
        connectionTimeout > Duration.zero &&
        switch (this) {
          final KoiBleConnectionConfig config =>
            config.deviceId.trim().isNotEmpty && config.mtu >= 23,
          final KoiClassicBluetoothConnectionConfig config =>
            config.address.trim().isNotEmpty,
          final KoiNetworkConnectionConfig config =>
            config.host.trim().isNotEmpty &&
                config.port >= 1 &&
                config.port <= 65535,
        };
    if (!valid) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'configuration',
        message: 'Invalid connection identifier, timeout or transport limit',
      );
    }
  }

  /// 将配置序列化为 Map 以供持久化存储。
  Map<String, dynamic> toMap();
}

/// 低功耗蓝牙 (BLE) 连接配置。
final class KoiBleConnectionConfig extends KoiConnectionConfig {
  /// 创建 BLE 配置。
  const KoiBleConnectionConfig({
    required super.deviceName,
    required this.deviceId,
    this.mtu = 512,
    this.serviceUuid,
    this.writeCharacteristicUuid,
    this.notifyCharacteristicUuid,
    super.autoReconnect,
    super.connectionTimeout,
  });

  /// 平台 BLE 设备标识符（Apple 平台为 UUID，Android 等其他平台为 MAC 地址）。
  @override
  final String deviceId;

  /// 请求协商的 ATT MTU（协商结果遵循尽力而为原则）。
  final int mtu;

  /// 可选限定的目标服务 UUID。
  final String? serviceUuid;

  /// 可选限定的写入特征 UUID。
  final String? writeCharacteristicUuid;

  /// 可选限定的通知/状态响应特征 UUID。
  final String? notifyCharacteristicUuid;

  /// 针对 0.1.x 单特征代码的向后兼容别名。
  String? get characteristicUuid => writeCharacteristicUuid;

  @override
  KoiConnectionType get connectionType => KoiConnectionType.ble;

  /// 返回替换指定字段后的副本。
  KoiBleConnectionConfig copyWith({
    String? deviceName,
    String? deviceId,
    int? mtu,
    Object? serviceUuid = _configurationUnchanged,
    Object? writeCharacteristicUuid = _configurationUnchanged,
    Object? notifyCharacteristicUuid = _configurationUnchanged,
    bool? autoReconnect,
    Duration? connectionTimeout,
  }) {
    return KoiBleConnectionConfig(
      deviceName: deviceName ?? this.deviceName,
      deviceId: deviceId ?? this.deviceId,
      mtu: mtu ?? this.mtu,
      serviceUuid: identical(serviceUuid, _configurationUnchanged)
          ? this.serviceUuid
          : serviceUuid as String?,
      writeCharacteristicUuid:
          identical(writeCharacteristicUuid, _configurationUnchanged)
          ? this.writeCharacteristicUuid
          : writeCharacteristicUuid as String?,
      notifyCharacteristicUuid:
          identical(notifyCharacteristicUuid, _configurationUnchanged)
          ? this.notifyCharacteristicUuid
          : notifyCharacteristicUuid as String?,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      connectionTimeout: connectionTimeout ?? this.connectionTimeout,
    );
  }

  @override
  Map<String, dynamic> toMap() => {
    'type': connectionType.name,
    'deviceName': deviceName,
    'deviceId': deviceId,
    'mtu': mtu,
    if (serviceUuid != null) 'serviceUuid': _normalizeUuid(serviceUuid!),
    if (writeCharacteristicUuid != null)
      'writeCharacteristicUuid': _normalizeUuid(writeCharacteristicUuid!),
    if (notifyCharacteristicUuid != null)
      'notifyCharacteristicUuid': _normalizeUuid(notifyCharacteristicUuid!),
    'autoReconnect': autoReconnect,
    'connectionTimeoutMs': connectionTimeout.inMilliseconds,
  };
}

/// 经典蓝牙 RFCOMM/SPP 或 iOS MFi 连接配置。
final class KoiClassicBluetoothConnectionConfig extends KoiConnectionConfig {
  /// 创建经典蓝牙配置。
  const KoiClassicBluetoothConnectionConfig({
    required super.deviceName,
    required this.address,
    this.serviceUuid,
    this.mfiProtocol,
    super.autoReconnect,
    super.connectionTimeout,
  });

  /// Android/桌面平台的 MAC 地址，或 iOS 平台的不透明配件标识符。
  final String address;

  /// RFCOMM 服务 UUID。若缺省则适配器默认使用标准 SPP UUID。
  final String? serviceUuid;

  /// MFi 协议字符串。在 iOS 平台上运行且连接 MFi 配件时必填。
  final String? mfiProtocol;

  @override
  String get deviceId => address;

  @override
  KoiConnectionType get connectionType => KoiConnectionType.classicBluetooth;

  /// 返回替换指定字段后的副本。
  KoiClassicBluetoothConnectionConfig copyWith({
    String? deviceName,
    String? address,
    Object? serviceUuid = _configurationUnchanged,
    Object? mfiProtocol = _configurationUnchanged,
    bool? autoReconnect,
    Duration? connectionTimeout,
  }) {
    return KoiClassicBluetoothConnectionConfig(
      deviceName: deviceName ?? this.deviceName,
      address: address ?? this.address,
      serviceUuid: identical(serviceUuid, _configurationUnchanged)
          ? this.serviceUuid
          : serviceUuid as String?,
      mfiProtocol: identical(mfiProtocol, _configurationUnchanged)
          ? this.mfiProtocol
          : mfiProtocol as String?,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      connectionTimeout: connectionTimeout ?? this.connectionTimeout,
    );
  }

  @override
  Map<String, dynamic> toMap() => {
    'type': connectionType.name,
    'deviceName': deviceName,
    'address': address,
    if (serviceUuid != null) 'serviceUuid': serviceUuid,
    if (mfiProtocol != null) 'mfiProtocol': mfiProtocol,
    'autoReconnect': autoReconnect,
    'connectionTimeoutMs': connectionTimeout.inMilliseconds,
  };
}

/// TCP RAW 网络打印连接配置。
final class KoiNetworkConnectionConfig extends KoiConnectionConfig {
  /// 创建 TCP 网络配置。
  const KoiNetworkConnectionConfig({
    required super.deviceName,
    required this.host,
    this.port = 9100,
    super.autoReconnect,
    super.connectionTimeout,
  });

  /// 打印机域名或 IP 地址（请勿携带端口后缀）。
  final String host;

  /// RAW 打印端口（标准热敏网络打印默认为 9100）。
  final int port;

  @override
  String get deviceId => endpoint;

  @override
  KoiConnectionType get connectionType => KoiConnectionType.network;

  /// 便于调试显示的端点字符串（格式为 host:port）。
  String get endpoint => '$host:$port';

  /// 返回替换指定字段后的副本。
  KoiNetworkConnectionConfig copyWith({
    String? deviceName,
    String? host,
    int? port,
    bool? autoReconnect,
    Duration? connectionTimeout,
  }) {
    return KoiNetworkConnectionConfig(
      deviceName: deviceName ?? this.deviceName,
      host: host ?? this.host,
      port: port ?? this.port,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      connectionTimeout: connectionTimeout ?? this.connectionTimeout,
    );
  }

  @override
  Map<String, dynamic> toMap() => {
    'type': connectionType.name,
    'deviceName': deviceName,
    'host': host,
    'port': port,
    'autoReconnect': autoReconnect,
    'connectionTimeoutMs': connectionTimeout.inMilliseconds,
  };
}

String _normalizeUuid(String value) {
  try {
    return BleUuidParser.string(value);
  } on Object {
    return value.trim().toLowerCase();
  }
}

const _configurationUnchanged = Object();
