// coverage:ignore-file
// This file is a thin universal_ble platform-channel bridge. Its concrete
// calls are verified by the Android and iOS host builds; adapter behaviour is
// covered through the injected transport port.

import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

/// BLE calls used by the adapter. Keeping the plugin behind this port
/// makes protocol behaviour testable without a platform channel.
abstract interface class KoiBleTransport {
  /// Device advertisements.
  Stream<BleDevice> get scanStream;

  /// Starts scanning.
  Future<void> startScan({Duration? timeout});

  /// Stops scanning.
  Future<void> stopScan();

  /// Connects with plugin auto-reconnect disabled.
  Future<void> connect(String deviceId, {required Duration timeout});

  /// Disconnects a device.
  Future<void> disconnect(String deviceId);

  /// Connection state updates.
  Stream<bool> connectionStream(String deviceId);

  /// Discovers GATT services.
  Future<List<BleService>> discoverServices(String deviceId);

  /// Enables notifications.
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );

  /// Notification values.
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicUuid,
  );

  /// Reads a characteristic.
  Future<Uint8List> read(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );

  /// Writes a characteristic.
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withoutResponse,
  });

  /// Requests a larger MTU where the platform allows it.
  Future<int> requestMtu(String deviceId, int expectedMtu);
}

/// Production BLE transport backed by `universal_ble`.
class UniversalBleTransport implements KoiBleTransport {
  /// Creates the transport and enables per-device plugin queueing.
  UniversalBleTransport() {
    UniversalBle.queueType = QueueType.perDevice;
  }

  @override
  Stream<BleDevice> get scanStream => UniversalBle.scanStream;

  @override
  Future<void> startScan({Duration? timeout}) => UniversalBle.startScan();

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  @override
  Future<void> connect(String deviceId, {required Duration timeout}) {
    return UniversalBle.connect(
      deviceId,
      timeout: timeout,
      // Koi owns reconnect timing instead of relying on plugin auto-connect.
      // ignore: avoid_redundant_argument_values
      autoConnect: false,
    );
  }

  @override
  Future<void> disconnect(String deviceId) => UniversalBle.disconnect(deviceId);

  @override
  Stream<bool> connectionStream(String deviceId) =>
      UniversalBle.connectionStream(deviceId);

  @override
  Future<List<BleService>> discoverServices(String deviceId) =>
      UniversalBle.discoverServices(deviceId);

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) => UniversalBle.subscribeNotifications(
    deviceId,
    serviceUuid,
    characteristicUuid,
  );

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicUuid,
  ) => UniversalBle.characteristicValueStream(deviceId, characteristicUuid);

  @override
  Future<Uint8List> read(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) => UniversalBle.read(deviceId, serviceUuid, characteristicUuid);

  @override
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withoutResponse,
  }) => UniversalBle.write(
    deviceId,
    serviceUuid,
    characteristicUuid,
    value,
    withoutResponse: withoutResponse,
  );

  @override
  Future<int> requestMtu(String deviceId, int expectedMtu) =>
      UniversalBle.requestMtu(deviceId, expectedMtu);
}
