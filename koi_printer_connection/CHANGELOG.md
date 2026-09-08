## 0.2.0

* Replaced BLE transport with `universal_ble` 2.3.0.
* Replaced Classic Bluetooth transport with `flutter_classic_bluetooth` 1.2.0.
* Added typed BLE, Classic Bluetooth, and TCP connection configurations.
* Added structured `KoiConnectionException` error codes and adapter-owned reconnect policies.
* Added one-input-stream response coordination, BLE notification-before-write ordering, MTU fragmentation, and independent multi-printer connections.
* Classified transport input closure as `disconnected`, made BLE scan cancellation explicit, and filtered Android Classic discovery to SPP.
* Added iOS MFi-only handling for Classic Bluetooth and documented that USB is unsupported.
* Added the 0.1.x to 0.2.0 migration contract; unknown persisted transport types are rejected.

## 0.1.0

* Initial open-source release.
* Added support for BLE (Bluetooth Low Energy) and Classic Bluetooth.
* Added generic `KoiPrinterConnection` interface for seamless protocol swapping.
