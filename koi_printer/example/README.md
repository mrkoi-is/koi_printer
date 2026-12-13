# Koi Printer 完整示例应用 (Example)

本目录为 `koi_printer` 生态系统的官方示例应用，展示了如何在真实 Flutter 业务项目中集成与使用 Koi Printer 的全套能力。

---

## 包含的功能演示

1. **双机独立绑定与管理 (`KoiDeviceManagementScreen`)**：
   - 支持独立绑定一台 **小票打印机 (Ticket)** 与一台 **标签打印机 (Label)**；
   - 实时展示连接状态（未连接、连接中、已就绪、出错）；
   - 支持解绑、重新连接与切换设备。切换时等待目标连接就绪再打印，离线任务不会自动补印。
2. **设备发现与扫描 (`KoiScannerScreen`)**：
   - 扫描周围的低功耗蓝牙（BLE）打印机；
   - 查询已配对的经典蓝牙（Classic Bluetooth SPP / iOS MFi）设备；
   - 自动探测局域网网段内的 TCP 网络打印机（端口 9100）。
3. **内置业务模板库演示**：
   - **寄存凭条 (`KoiDepositTemplate`)**：包含大字号取件码、居中二维码与全切刀；
   - **原返取货单 (`KoiDeliveryNoteTemplate`)**：演示带客户联与存根联的复合多联小票；
   - **提货单 (`KoiReceiverTicketTemplate`)**：演示根据业务配置动态决定是否打印存根联；
   - **面单标签 (`KoiSenderLabelTemplate`)**：演示六种 TSPL 绝对坐标排版。小票测试使用 ESC/POS，标签测试和标签预览使用 TSPL。
4. **所见即所得模板编辑器集成 (`KoiTemplateEditorScreen`)**：
   - 支持在移动端/桌面端直接编辑小票元素；
   - 按点宽和 DPI 预览；原生字体、固件码图与机械进纸是近似；
   - 支持导入与导出 JSON 格式模板。
5. **局域网接收打样**：
   - 从首页的“接收打样”进入，选择已连接打印机并启动接收；
   - 显示真实 WebSocket 地址，编辑器可连接发送完整 Manifest；
   - 关闭编辑器窗口后，已发送的作业继续执行。重开窗口后使用原请求 ID 查询结果。只有“取消作业”会发出取消请求。
   - 示例使用 SDK 内置 SQLite。首次运行新版本时建立空库，保留旧 JSON 文件，不导入历史测试回执。重启接收并连接新地址后，同一数据库仍能按原 ID 查单。未知结果需手动核对出纸。
   - 更换或重连打印机后需重新启动接收。停止接收时，接收器等待在途作业写完回执再关闭自有数据库。
   - 没有连接打印机时也可以启动接收并查旧单。新作业需要先连接目标、选择相应协议，再启动接收。
   - [移动端进程中断测试](../../tool/mobile_stability/README.md)使用独立模拟器和本机 TCP 模拟打印端，验证同一安装的冷启动恢复。测试不会向实体设备发单。
6. **硬件扫码枪全局监听**：
   - 演示如何使用 `KoiKeyboardScanner` 在后台监听物理 USB/蓝牙扫码枪的高速键入并捕获条形码。

---

## 快速运行

### 1. 启动应用

在项目根目录或本目录下执行：

```bash
# 进入示例目录
cd koi_printer/example

# 启动至连接的手机或桌面模拟器
flutter run
```

### 2. 原生工程配置说明

- **Android**：已配置蓝牙扫描与定位权限（`BLUETOOTH_SCAN`、`BLUETOOTH_CONNECT`、`ACCESS_FINE_LOCATION`），支持 Android 12+ 动态权限申请。
- **iOS**：基于 iOS 15.0+ 部署目标，使用 Swift Package Manager 原生工程结构；已在 `Info.plist` 中声明 `NSBluetoothAlwaysUsageDescription` 与局域网本地网络权限。
