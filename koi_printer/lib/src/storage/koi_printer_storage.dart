import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 持久化的打印机设备信息与连接配置。
class KoiDeviceInfo {
  /// 创建设备信息。
  const KoiDeviceInfo({
    required this.name,
    required this.config,
    this.profileId,
  });

  /// 恢复 schema-v2 数据，同时兼容 0.1.x 的旧格式。
  factory KoiDeviceInfo.fromMap(Map<String, dynamic> map) {
    final version = map['schemaVersion'] ?? 1;
    if (version != 1 && version != 2) {
      throw FormatException('Unsupported device schemaVersion: $version');
    }
    final name = map['name'] as String? ?? 'Unknown printer';
    final rawConfig = map['config'];
    if (rawConfig is Map) {
      final config = KoiConnectionConfig.fromMap(
        Map<String, dynamic>.from(rawConfig),
        defaultDeviceName: name,
      );
      return KoiDeviceInfo(
        name: name,
        config: config,
        profileId: map['profileId'] as String?,
      );
    }

    return _fromLegacyMap(map, name);
  }

  /// 从 JSON 字符串恢复设备信息。
  factory KoiDeviceInfo.fromJson(String source) =>
      KoiDeviceInfo.fromMap(json.decode(source) as Map<String, dynamic>);

  /// 打印机显示名称。
  final String name;

  /// 强类型的传输层连接配置。
  final KoiConnectionConfig config;

  /// Explicit model ID; null permits unambiguous name/alias discovery.
  final String? profileId;

  /// Copies persistent device metadata, including explicit profile clearing.
  KoiDeviceInfo copyWith({
    String? name,
    KoiConnectionConfig? config,
    Object? profileId = _deviceUnchanged,
  }) => KoiDeviceInfo(
    name: name ?? this.name,
    config: config ?? this.config,
    profileId: identical(profileId, _deviceUnchanged)
        ? this.profileId
        : profileId as String?,
  );

  /// 连接类型。
  KoiConnectionType get connectionType => config.connectionType;

  /// 兼容旧版本的地址显示视角。
  ///
  /// TCP 返回 `host:port` 仅用于展示；适配器依然使用结构化的 [KoiNetworkConnectionConfig]。
  String get address => switch (config) {
    KoiBleConnectionConfig(:final deviceId) => deviceId,
    KoiClassicBluetoothConnectionConfig(:final address) => address,
    KoiNetworkConnectionConfig(:final endpoint) => endpoint,
  };

  /// 序列化为 Map (使用架构版本 2)。
  Map<String, dynamic> toMap() => {
    'schemaVersion': 2,
    'name': name,
    if (profileId != null) 'profileId': profileId,
    'connectionType': connectionType.name,
    'config': config.toMap(),
  };

  /// 序列化为 JSON 字符串。
  String toJson() => json.encode(toMap());

  static KoiConnectionType _legacyType(Object? value) {
    if (value is String) {
      for (final type in KoiConnectionType.values) {
        if (type.name == value) return type;
      }
    }
    if (value is int && value >= 0 && value < KoiConnectionType.values.length) {
      return KoiConnectionType.values[value];
    }
    throw FormatException('Unknown legacy connection type: $value');
  }

  static KoiNetworkConnectionConfig _legacyNetworkConfig(
    String name,
    String address,
  ) {
    final input = address.trim();
    final firstColon = input.indexOf(':');
    final lastColon = input.lastIndexOf(':');
    final String host;
    String? portText;
    if (input.startsWith('[')) {
      final closing = input.indexOf(']');
      if (closing < 0) throw const FormatException('Unclosed IPv6 address');
      host = input.substring(1, closing);
      final suffix = input.substring(closing + 1);
      if (suffix.isNotEmpty) {
        if (!suffix.startsWith(':')) {
          throw const FormatException('Invalid IPv6 endpoint suffix');
        }
        portText = suffix.substring(1);
      }
      Uri.parseIPv6Address(host.split('%').first);
    } else if (firstColon != lastColon) {
      // Use brackets to distinguish an IPv6 literal from its port.
      host = input;
      Uri.parseIPv6Address(host.split('%').first);
    } else if (firstColon != -1) {
      host = input.substring(0, firstColon);
      portText = input.substring(firstColon + 1);
    } else {
      host = input;
    }
    if (host.isEmpty) throw const FormatException('Printer host is missing');
    final port = portText == null ? 9100 : int.tryParse(portText);
    if (port == null || port < 1 || port > 65535) {
      throw const FormatException('Invalid printer port');
    }
    return KoiNetworkConnectionConfig(
      deviceName: name,
      host: host,
      port: port,
    );
  }
}

KoiDeviceInfo _fromLegacyMap(Map<String, dynamic> map, String name) {
  final address = map['address'];
  if (address is! String || address.trim().isEmpty) {
    throw const FormatException('Legacy printer address is missing.');
  }
  final type = KoiDeviceInfo._legacyType(map['connectionType']);
  final config = switch (type) {
    KoiConnectionType.ble => KoiBleConnectionConfig(
      deviceName: name,
      deviceId: address,
    ),
    KoiConnectionType.classicBluetooth => KoiClassicBluetoothConnectionConfig(
      deviceName: name,
      address: address,
    ),
    KoiConnectionType.network => KoiDeviceInfo._legacyNetworkConfig(
      name,
      address,
    ),
    KoiConnectionType.usb => throw const FormatException(
      'USB printer configuration is not supported.',
    ),
  };
  return KoiDeviceInfo(
    name: name,
    config: config,
    profileId: map['profileId'] as String?,
  );
}

/// 小票打印机与标签打印机两类角色的持久化存储。
class KoiPrinterStorage {
  /// 创建基于 [SharedPreferences] 的存储实例。
  KoiPrinterStorage(this._prefs);

  final SharedPreferences _prefs;

  static const _ticketKey = 'koi_bind_ticket_printer';
  static const _labelKey = 'koi_bind_label_printer';

  /// 保存或解绑小票打印机。
  Future<bool> saveTicketPrinter(KoiDeviceInfo? device) async {
    if (device == null) return _prefs.remove(_ticketKey);
    return _prefs.setString(_ticketKey, device.toJson());
  }

  /// 读取当前绑定的小票打印机。
  KoiDeviceInfo? getTicketPrinter() => _read(_ticketKey);

  /// 保存或解绑标签打印机。
  Future<bool> saveLabelPrinter(KoiDeviceInfo? device) async {
    if (device == null) return _prefs.remove(_labelKey);
    return _prefs.setString(_labelKey, device.toJson());
  }

  /// 读取当前绑定的标签打印机。
  KoiDeviceInfo? getLabelPrinter() => _read(_labelKey);

  KoiDeviceInfo? _read(String key) {
    final source = _prefs.getString(key);
    if (source == null) return null;
    try {
      return KoiDeviceInfo.fromJson(source);
    } on Object catch (error) {
      debugPrint('KoiPrinterStorage: parse $key error: $error');
      return null;
    }
  }
}

const _deviceUnchanged = Object();
