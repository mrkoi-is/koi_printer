## 0.2.0

* 将底层 BLE 传输迁移至 `universal_ble` 2.3.0，实现更全面的跨平台覆盖。
* 将底层经典蓝牙传输迁移至 `flutter_classic_bluetooth` 1.2.0（Android SPP / iOS MFi）。
* 引入强类型连接配置体系：`KoiBleConnectionConfig`、`KoiClassicBluetoothConnectionConfig`、`KoiNetworkConnectionConfig`。
* 引入统一结构化异常模型 `KoiConnectionException`，支持错误码分级分类与自动重试标记。
* 实现单输入流协调器 `KoiByteStreamRouter` 与串行执行器，规范半双工请求响应时序。
* 在适配器中引入代际计数器（Generation 机制），彻底解决重连延时与手动断开的竞态冲突。
* 明确 USB 连接在 0.2.0 中暂不实现，建立向后兼容的 0.1.x 存储数据迁移保护。

## 0.1.0

* 首次开源版本发布。
* 提供低功耗蓝牙（BLE）与经典蓝牙适配器基础实现。
* 提供通用物理硬件扫码枪键盘事件拦截器 `KoiKeyboardScanner`。
