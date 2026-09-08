import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted printer identity and its complete typed endpoint.
class KoiDeviceInfo {
  /// Creates device information.
  const KoiDeviceInfo({
    required this.name,
    required this.config,
  });

  /// Restores schema-v2 data, while accepting the 0.1.x numeric format.
  factory KoiDeviceInfo.fromMap(Map<String, dynamic> map) {
    final name = map['name'] as String? ?? 'Unknown printer';
    final rawConfig = map['config'];
    if (rawConfig is Map) {
      final config = KoiConnectionConfig.fromMap(
        Map<String, dynamic>.from(rawConfig),
        defaultDeviceName: name,
      );
      return KoiDeviceInfo(name: name, config: config);
    }

    return _fromLegacyMap(map, name);
  }

  /// Creates device information from JSON.
  factory KoiDeviceInfo.fromJson(String source) =>
      KoiDeviceInfo.fromMap(json.decode(source) as Map<String, dynamic>);

  /// User-facing printer name.
  final String name;

  /// The typed transport configuration.
  final KoiConnectionConfig config;

  /// Stable connection type.
  KoiConnectionType get connectionType => config.connectionType;

  /// Legacy-compatible address view.
  ///
  /// TCP returns `host:port` for display only; the adapter still consumes the
  /// structured [KoiNetworkConnectionConfig] fields.
  String get address => switch (config) {
    KoiBleConnectionConfig(:final deviceId) => deviceId,
    KoiClassicBluetoothConnectionConfig(:final address) => address,
    KoiNetworkConnectionConfig(:final endpoint) => endpoint,
  };

  /// Serializes using stable type names and schema version 2.
  Map<String, dynamic> toMap() => {
    'schemaVersion': 2,
    'name': name,
    'connectionType': connectionType.name,
    'config': config.toMap(),
  };

  /// Serializes to JSON.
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
    final separator = address.lastIndexOf(':');
    final host = separator > 0 ? address.substring(0, separator) : address;
    final parsedPort = separator > 0
        ? int.tryParse(address.substring(separator + 1))
        : null;
    return KoiNetworkConnectionConfig(
      deviceName: name,
      host: host,
      port: parsedPort ?? 9100,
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
  return KoiDeviceInfo(name: name, config: config);
}

/// Persistent storage for the two printer roles.
class KoiPrinterStorage {
  /// Creates storage backed by [SharedPreferences].
  KoiPrinterStorage(this._prefs);

  final SharedPreferences _prefs;

  static const _ticketKey = 'koi_bind_ticket_printer';
  static const _labelKey = 'koi_bind_label_printer';

  /// Saves or removes the ticket printer.
  Future<bool> saveTicketPrinter(KoiDeviceInfo? device) async {
    if (device == null) return _prefs.remove(_ticketKey);
    return _prefs.setString(_ticketKey, device.toJson());
  }

  /// Reads the ticket printer.
  KoiDeviceInfo? getTicketPrinter() => _read(_ticketKey);

  /// Saves or removes the label printer.
  Future<bool> saveLabelPrinter(KoiDeviceInfo? device) async {
    if (device == null) return _prefs.remove(_labelKey);
    return _prefs.setString(_labelKey, device.toJson());
  }

  /// Reads the label printer.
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
