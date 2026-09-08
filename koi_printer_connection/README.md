# koi_printer_connection

![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)
![Coverage](https://img.shields.io/badge/coverage-91.12%25-brightgreen.svg)
The connection layer for the `koi_printer` ecosystem.

The current release is `0.2.0`, targeting Flutter `3.47.2` / Dart `3.13.2`
and managed by the Pub Workspace at the repository root.

## Features

This package acts as an abstraction layer for various printer hardware connections. It shields the upper business layers from the complexities of managing physical connections, MTU chunking, and auto-reconnection logic.

Supported Adapters:
* **`KoiBleAdapter`**: Bluetooth Low Energy (BLE) using `universal_ble` 2.3.0.
* **`KoiClassicBtAdapter`**: Classic Bluetooth RFCOMM/SPP on Android using `flutter_classic_bluetooth` 1.2.0. On iOS it only supports MFi ExternalAccessory devices and requires `mfiProtocol`.
* **`KoiNetworkAdapter`**: TCP/IP Network printing via raw Dart Sockets.

USB is not implemented in 0.2.0. The `usb` enum value is reserved for a
future adapter and is rejected by the factory.

Supported Scanners:
* **`KoiKeyboardScanner`**: Global hardware keyboard interceptor for physical POS Barcode/QR scanners.
* **`KoiBleScanner` / `KoiClassicBtScanner` / `KoiNetworkScanner`**: Discover nearby printers.

## Usage

This package is intended to be used with `koi_printer`. You do not need to construct adapters manually unless you are building a custom implementation.

```dart
final adapter = KoiBleAdapter();
await adapter.connect(
  const KoiBleConnectionConfig(
    deviceName: 'Printer',
    deviceId: '00:11:22:33:44:55',
    serviceUuid: '0000ff00-0000-1000-8000-00805f9b34fb',
    writeCharacteristicUuid: '0000ff01-0000-1000-8000-00805f9b34fb',
    notifyCharacteristicUuid: '0000ff02-0000-1000-8000-00805f9b34fb',
  ),
);
await adapter.sendChunks([[0x1B, 0x40]]); // ESC @ (Initialize printer)
```

Other transports use their own typed configuration:

```dart
const classic = KoiClassicBluetoothConnectionConfig(
  deviceName: 'SPP printer',
  address: '00:11:22:33:44:55',
);
const network = KoiNetworkConnectionConfig(
  deviceName: 'Network printer',
  host: '192.168.1.50',
  port: 9100,
);
```

`KoiConnectionConfig` is deliberately sealed. A failed connection throws
`KoiConnectionException`, whose `code`, `operation`, `retryable`, and `cause`
fields can be used by the host app to decide whether to retry.

### iOS

The checked-in example uses the Flutter 3.47.2 Swift Package Manager template,
has an iOS deployment target of 15.0, and builds device artifacts for arm64.
It does not require CocoaPods for the BLE/TCP path. Classic Bluetooth on iOS
is only valid for MFi ExternalAccessory hardware; the host app must register
the printer's protocol string and pass the same value as `mfiProtocol`.

## Migration from 0.1.x to 0.2.0

Update all four Koi Printer ecosystem packages to `0.2.0`, then run
`flutter pub get` once from the workspace root. Replace the legacy generic
connection configuration with `KoiBleConnectionConfig`,
`KoiClassicBluetoothConnectionConfig`, or `KoiNetworkConnectionConfig`.
Network endpoints now use separate `host` and `port` fields, and failed
connections throw `KoiConnectionException` with a typed error code.
