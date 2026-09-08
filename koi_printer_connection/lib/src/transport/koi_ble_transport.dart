// coverage:ignore-file
// 本文件为 universal_ble 平台通道的精简桥接层。其具体原生调用由
// Android 与 iOS 构建进行校验，适配器业务逻辑则通过注入 Transport 接口进行单元测试。

import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

/// 适配器使用的 BLE 操作抽象接口。
/// 将第三方插件封装在此端口后，使协议行为无需依赖平台通道即可进行单元测试。
abstract interface class KoiBleTransport {
  /// 扫描到的设备广播流。
  Stream<BleDevice> get scanStream;

  /// 开始扫描。
  Future<void> startScan({Duration? timeout});

  /// 停止扫描。
  Future<void> stopScan();

  /// 发起连接（禁用插件自带的自动重连，由 Koi 自行接管）。
  Future<void> connect(String deviceId, {required Duration timeout});

  /// 断开设备连接。
  Future<void> disconnect(String deviceId);

  /// 连接状态流。
  Stream<bool> connectionStream(String deviceId);

  /// 发现 GATT 服务。
  Future<List<BleService>> discoverServices(String deviceId);

  /// 订阅特征通知。
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );

  /// 特征值通知流。
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicUuid,
  );

  /// 读取特征值。
  Future<Uint8List> read(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );

  /// 写入特征值。
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withoutResponse,
  });

  /// 在平台允许的情况下请求更大 MTU。
  Future<int> requestMtu(String deviceId, int expectedMtu);
}

/// 基于 `universal_ble` 的生产环境 BLE 传输实现。
class UniversalBleTransport implements KoiBleTransport {
  /// 创建传输实例并启用按设备隔离的队列调度。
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
      // Koi 自行接管重连时机，不依赖插件自带的自动重连。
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
