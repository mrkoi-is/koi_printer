import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:universal_ble/universal_ble.dart' show BleUuidParser;

/// A typed connection configuration.
///
/// A configuration is deliberately tied to one transport. This prevents a
/// stored TCP endpoint from being silently interpreted as a BLE identifier.
sealed class KoiConnectionConfig {
  /// Creates a base connection configuration.
  const KoiConnectionConfig({
    required this.deviceName,
    this.autoReconnect = false,
    this.connectionTimeout = const Duration(seconds: 5),
  });

  /// Restores a typed configuration from a schema-v2 map.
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
        throw FormatException('Unknown connection config type: $type');
    }
  }

  /// Display name of the printer.
  final String deviceName;

  /// Whether the adapter should reconnect after an unexpected disconnect.
  final bool autoReconnect;

  /// Maximum duration of one connection attempt.
  final Duration connectionTimeout;

  /// The transport represented by this configuration.
  KoiConnectionType get connectionType;

  /// Stable device identifier used for storage and diagnostics.
  String get deviceId;

  /// Serializes the typed configuration for persistent storage.
  Map<String, dynamic> toMap();
}

/// BLE connection configuration.
final class KoiBleConnectionConfig extends KoiConnectionConfig {
  /// Creates a BLE configuration.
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

  /// The platform BLE identifier (UUID on Apple, platform address elsewhere).
  @override
  final String deviceId;

  /// Requested ATT MTU. The negotiated value is treated as best effort.
  final int mtu;

  /// Optional service UUID restriction.
  final String? serviceUuid;

  /// Optional characteristic used to send printer bytes.
  final String? writeCharacteristicUuid;

  /// Optional characteristic used for notifications/status responses.
  final String? notifyCharacteristicUuid;

  /// Compatibility alias for code that used the 0.1.x single characteristic.
  String? get characteristicUuid => writeCharacteristicUuid;

  @override
  KoiConnectionType get connectionType => KoiConnectionType.ble;

  /// Returns a copy with selected values replaced.
  KoiBleConnectionConfig copyWith({
    String? deviceName,
    String? deviceId,
    int? mtu,
    String? serviceUuid,
    String? writeCharacteristicUuid,
    String? notifyCharacteristicUuid,
    bool? autoReconnect,
    Duration? connectionTimeout,
  }) {
    return KoiBleConnectionConfig(
      deviceName: deviceName ?? this.deviceName,
      deviceId: deviceId ?? this.deviceId,
      mtu: mtu ?? this.mtu,
      serviceUuid: serviceUuid ?? this.serviceUuid,
      writeCharacteristicUuid:
          writeCharacteristicUuid ?? this.writeCharacteristicUuid,
      notifyCharacteristicUuid:
          notifyCharacteristicUuid ?? this.notifyCharacteristicUuid,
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

/// Bluetooth Classic RFCOMM/SPP or iOS MFi connection configuration.
final class KoiClassicBluetoothConnectionConfig extends KoiConnectionConfig {
  /// Creates a Classic Bluetooth configuration.
  const KoiClassicBluetoothConnectionConfig({
    required super.deviceName,
    required this.address,
    this.serviceUuid,
    this.mfiProtocol,
    super.autoReconnect,
    super.connectionTimeout,
  });

  /// MAC address on Android/desktop, or the opaque accessory identifier on
  /// iOS.
  final String address;

  /// RFCOMM service UUID. The adapter uses SPP when this is omitted.
  final String? serviceUuid;

  /// MFi protocol string. Required when running on iOS.
  final String? mfiProtocol;

  @override
  String get deviceId => address;

  @override
  KoiConnectionType get connectionType => KoiConnectionType.classicBluetooth;

  /// Returns a copy with selected values replaced.
  KoiClassicBluetoothConnectionConfig copyWith({
    String? deviceName,
    String? address,
    String? serviceUuid,
    String? mfiProtocol,
    bool? autoReconnect,
    Duration? connectionTimeout,
  }) {
    return KoiClassicBluetoothConnectionConfig(
      deviceName: deviceName ?? this.deviceName,
      address: address ?? this.address,
      serviceUuid: serviceUuid ?? this.serviceUuid,
      mfiProtocol: mfiProtocol ?? this.mfiProtocol,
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

/// TCP RAW printing connection configuration.
final class KoiNetworkConnectionConfig extends KoiConnectionConfig {
  /// Creates a TCP configuration.
  const KoiNetworkConnectionConfig({
    required super.deviceName,
    required this.host,
    this.port = 9100,
    super.autoReconnect,
    super.connectionTimeout,
  });

  /// DNS name or IP address. It must not contain the port suffix.
  final String host;

  /// RAW printing port.
  final int port;

  @override
  String get deviceId => host;

  @override
  KoiConnectionType get connectionType => KoiConnectionType.network;

  /// A displayable endpoint without changing the structured fields.
  String get endpoint => '$host:$port';

  /// Returns a copy with selected values replaced.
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
