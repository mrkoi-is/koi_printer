# koi_printer_connection

[![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/badge/coverage_gate-90%25-brightgreen.svg)](https://github.com/mrkoi-is/koi_printer)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.1-blue.svg)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.14.0-blue.svg)](https://dart.dev)
[![Version](https://img.shields.io/badge/version-0.3.0-orange.svg)](https://github.com/mrkoi-is/koi_printer)

`koi_printer_connection` 是 Koi Printer 生态系统的底层硬件连接适配与设备交互层。向下屏蔽不同物理传输通道的细节与碎片化，向上为业务层提供统一、强类型且线程安全的字节通信接口。

---

## 核心特性

- **传输层接口抽象（Port-Adapter 架构）**：
  将第三方插件（`universal_ble`、`flutter_classic_bluetooth`、`dart:io Socket`）隔离在抽象 Transport 接口之后，业务适配器与原生通道彻底解耦，保障单元测试可在脱机环境下确定性执行。
- **全物理介质适配**：
  - **低功耗蓝牙（BLE）**：基于 `universal_ble` 2.3.0，支持自动 MTU 协商、ATT 分片发送、先订阅通知后写入时序保障与代际重连。
  - **经典蓝牙（Classic Bluetooth）**：基于 `flutter_classic_bluetooth` 1.2.0，在 Android 上支持标准 SPP/RFCOMM 配对通信；在 iOS 上支持 MFi ExternalAccessory 协议设备。
  - **网络打印（Network/TCP）**：基于原生 TCP Socket，支持端口探测、长连接保活与自动断线重连。
  *(注：USB 传输适配计划在后续版本发布，当前 0.3.0 暂不实现)*。
- **并发与代际安全（Generation 保护）**：
  在适配器内部引入递增代际计数器，彻底解决重连延时回调与手动断开/重连之间的时序竞争冲突。
- **单输入流响应路由器 (`KoiByteStreamRouter`)**：
  为半双工硬件状态查询（如 ESC/POS 纸尽、开盖状态查询）提供串行执行队列与统一的请求/响应匹配协调。
- **结构化异常模型 (`KoiConnectionException`)**：
  将各平台零散的原生报错映射为稳定的错误码枚举（如 `permissionDenied`、`bluetoothOff`、`timeout` 等），并自动计算 `retryable` 可重试标记。
- **设备扫描与扫码枪劫持**：
  - 内置 `KoiBleScanner`、`KoiClassicBtScanner`、`KoiNetworkScanner` 统一扫描流；
  - 提供 `KoiKeyboardScanner`，在全局拦截物理 POS 扫码枪的键盘高速连击输入并提取条形码。

---

## 原生命令回复

用命令目录的 `command.encodeRequest(values)` 同时得到编码字节和该组参数对应的回复描述。
可独立查询的指令交给 `KoiFramedPrinterAdapter` 的 `queryNative(request)`。
无直接回复的指令使用写入接口。组合作业可用 `koiReplyFramingForNativeRequest(request)`
取得对应的收包规则。原始字节入口继续支持推断与显式规则，Epson 分块传输沿用专用握手。

`sendAndReceive` 和 `queryNative` 返回 `KoiDeviceReply`。读取 `data` 前先处理空值。
`strict: true` 时，完整性未知的响应仅保留 `rawBytes`、诊断与会话信息。
兼容模式允许读取带警告的单条响应，整批未归属数据只用于诊断。
对于 `^HV`，`expectedPayloadBytes` 应来自独立核实的目标字段。SDK 可在单个格式内
按唯一编号匹配多个字面量字段中的一个。重复编号、动态字段或多标签结果应保留未知长度。
请求中的计数只是上限。

传输异常时捕获 `KoiConnectionException`。如果 `reply` 有值，可读取其 `rawBytes`
和会话编号供诊断，此时 `data` 为空。异常回包最多保留前 2 MiB，`truncated` 为真
表示还有字节未保存。写入可能已开始时应先核对原作业，避免因超时重复打印。

BLE 仅支持读取特征值时，可以读取一次就能完整验证的回复。
需要多段通知或握手的查询会在写入前被拒绝。

## 快速使用

### 1. BLE 打印机连接与通信

```dart
import 'package:koi_printer_connection/koi_printer_connection.dart';

// 1. 创建 BLE 适配器
final adapter = KoiBleAdapter();

// 2. 监听连接状态
adapter.stateStream.listen((state) {
  print('当前连接状态: $state');
});

// 3. 使用强类型配置发起连接
try {
  await adapter.connect(
    const KoiBleConnectionConfig(
      deviceName: '热敏打印机-01',
      deviceId: 'AA:BB:CC:DD:EE:FF',
      // 可选指定服务与特征 UUID，不填则自动探测最佳可写特征
      autoReconnect: true,
      connectionTimeout: Duration(seconds: 5),
    ),
  );

  // 4. 发送指令分片数据
  await adapter.sendChunks([
    [0x1B, 0x40], // ESC @ (初始化打印机)
  ]);
} on KoiConnectionException catch (e) {
  print('连接失败 [${e.code.name}]: ${e.message}, 是否可重试: ${e.retryable}');
}
```

### 2. 经典蓝牙（SPP / iOS MFi）连接

```dart
final classicAdapter = KoiClassicBtAdapter();

// Android 连接已配对的 SPP 设备：
await classicAdapter.connect(
  const KoiClassicBluetoothConnectionConfig(
    deviceName: 'BT-Printer',
    address: '00:11:22:33:44:55',
  ),
);

// iOS 连接 MFi 配件设备：
await classicAdapter.connect(
  const KoiClassicBluetoothConnectionConfig(
    deviceName: 'MFi-Printer',
    address: 'EAAccessory-ID',
    mfiProtocol: 'com.printer.protocol', // iOS 必须提供 MFi 协议字符串
  ),
);
```

### 3. TCP/IP 局域网网络打印机

```dart
final networkAdapter = KoiNetworkAdapter();

await networkAdapter.connect(
  const KoiNetworkConnectionConfig(
    deviceName: '后厨票据机',
    host: '192.168.1.200',
    port: 9100, // 默认 RAW 打印端口为 9100
    autoReconnect: true,
  ),
);
```

### 4. 扫描周边设备

```dart
// 扫描周边 BLE 打印机
final bleScanner = KoiBleScanner();
final subscription = bleScanner.scan().listen((device) {
  print('发现设备: ${device.name} (${device.deviceId})');
});

// 5 秒后停止
await Future<void>.delayed(const Duration(seconds: 5));
await bleScanner.stopScan();
await subscription.cancel();
```

---

## 0.1.x → 0.3.0 升级指南

1. **依赖升级**：将各包更新为 `0.3.0`，从工作区根目录执行 `flutter pub get`。
2. **连接配置变迁**：
   - 移除原松散的通用 `KoiConnectionConfig` 构造函数；
   - 改为显式使用强类型配置：`KoiBleConnectionConfig`、`KoiClassicBluetoothConnectionConfig` 或 `KoiNetworkConnectionConfig`；
   - 网络打印配置的 `host` 与 `port` 字段分离，不再使用拼接字符串。
3. **异常处理变迁**：
   - `adapter.connect(...)` 返回值由 `Future<bool>` 调整为 `Future<void>`；
   - 失败时将统一抛出强类型 `KoiConnectionException`，调用方可通过 `e.code` 和 `e.retryable` 制定针对性重试策略。
