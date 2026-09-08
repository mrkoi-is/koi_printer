// coverage:ignore-file
// This file is the flutter_classic_bluetooth platform bridge. Android/iOS
// host builds validate it; adapter logic is covered through the injected port.

import 'dart:async';
import 'dart:io';

import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';

/// A Classic Bluetooth byte connection independent of the plugin model.
abstract interface class KoiClassicConnection {
  /// Incoming RFCOMM/MFi bytes.
  Stream<List<int>> get input;

  /// Whether the underlying link is currently connected.
  bool get isConnected;

  /// Link state updates, where `true` means connected.
  Stream<bool> get connectionState;

  /// Writes one byte frame.
  Future<void> write(List<int> bytes);

  /// Gracefully closes the link.
  Future<void> close();
}

/// Classic Bluetooth operations used by the Classic Bluetooth adapter.
// ignore: one_member_abstracts
abstract interface class KoiClassicTransport {
  /// Opens an RFCOMM or iOS MFi connection.
  Future<KoiClassicConnection> connect(
    KoiClassicBluetoothConnectionConfig config,
  );
}

/// Production transport backed by `flutter_classic_bluetooth`.
class FlutterClassicBluetoothTransport implements KoiClassicTransport {
  /// Creates a transport using the plugin singleton.
  FlutterClassicBluetoothTransport({FlutterClassicBluetooth? bluetooth})
    : _bluetooth = bluetooth ?? FlutterClassicBluetooth();

  final FlutterClassicBluetooth _bluetooth;

  @override
  Future<KoiClassicConnection> connect(
    KoiClassicBluetoothConnectionConfig config,
  ) async {
    final uuid = Platform.isIOS
        ? config.mfiProtocol!
        : config.serviceUuid ?? BtcUuid.spp;
    final connection = await _bluetooth.connect(
      address: config.address,
      uuid: uuid,
      timeout: config.connectionTimeout,
    );
    return _BtcClassicConnection(connection);
  }
}

class _BtcClassicConnection implements KoiClassicConnection {
  _BtcClassicConnection(this._connection);

  final BtcConnection _connection;

  @override
  Stream<List<int>> get input => _connection.input;

  @override
  bool get isConnected => _connection.isConnected;

  @override
  Stream<bool> get connectionState => _connection.stateStream.map(
    (state) => state == BtcConnectionState.connected,
  );

  @override
  Future<void> write(List<int> bytes) => _connection.output.writeBytes(bytes);

  @override
  Future<void> close() async {
    try {
      await _connection.finish();
    } finally {
      _connection.dispose();
    }
  }
}

/// A small fake-friendly provider for paired-device discovery.
// ignore: one_member_abstracts
abstract interface class KoiClassicBluetoothProvider {
  /// Returns paired devices (or connected MFi accessories on iOS).
  Future<List<BtcDevice>> getPairedDevices();
}

/// Production paired-device provider.
class FlutterClassicBluetoothProvider implements KoiClassicBluetoothProvider {
  /// Creates a provider using the plugin singleton.
  FlutterClassicBluetoothProvider({FlutterClassicBluetooth? bluetooth})
    : _bluetooth = bluetooth ?? FlutterClassicBluetooth();

  final FlutterClassicBluetooth _bluetooth;

  @override
  Future<List<BtcDevice>> getPairedDevices() => _bluetooth.getPairedDevices();
}
