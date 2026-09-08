// coverage:ignore-file
// 本文件为 flutter_classic_bluetooth 平台通道的桥接层。
// 原生功能由 Android/iOS 主工程验证；适配器业务逻辑则通过注入的端口进行单元测试。

import 'dart:async';
import 'dart:io';

import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';

/// 独立于具体插件模型的经典蓝牙字节连接抽象。
abstract interface class KoiClassicConnection {
  /// 接收到的 RFCOMM / MFi 字节流。
  Stream<List<int>> get input;

  /// 底层物理链路当前是否处于连接状态。
  bool get isConnected;

  /// 链路状态更新流，`true` 表示已连接。
  Stream<bool> get connectionState;

  /// 写入单帧字节数据。
  Future<void> write(List<int> bytes);

  /// 优雅关闭连接链路。
  Future<void> close();
}

/// 经典蓝牙适配器使用的操作接口。
// ignore: one_member_abstracts
abstract interface class KoiClassicTransport {
  /// 打开 RFCOMM (Android) 或 MFi (iOS) 连接。
  Future<KoiClassicConnection> connect(
    KoiClassicBluetoothConnectionConfig config,
  );
}

/// 基于 `flutter_classic_bluetooth` 的生产环境经典蓝牙传输实现。
class FlutterClassicBluetoothTransport implements KoiClassicTransport {
  /// 使用插件单例创建传输实例。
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

/// 用于已配对设备发现的轻量 Provider 接口。
// ignore: one_member_abstracts
abstract interface class KoiClassicBluetoothProvider {
  /// 返回已配对设备列表（iOS 上返回已连接的 MFi 配件）。
  Future<List<BtcDevice>> getPairedDevices();
}

/// 生产环境已配对设备 Provider 实现。
class FlutterClassicBluetoothProvider implements KoiClassicBluetoothProvider {
  /// 使用插件单例创建 Provider 实例。
  FlutterClassicBluetoothProvider({FlutterClassicBluetooth? bluetooth})
    : _bluetooth = bluetooth ?? FlutterClassicBluetooth();

  final FlutterClassicBluetooth _bluetooth;

  @override
  Future<List<BtcDevice>> getPairedDevices() => _bluetooth.getPairedDevices();
}
