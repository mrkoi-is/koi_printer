import 'dart:async';

import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/print_target.dart';
import 'package:koi_printer_example/src/screens/koi_scanner_screen.dart';
import 'package:koi_printer_example/src/template/koi_templates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// 设备管理主界面 — 合并旧 XIIDeviceMainScreen + XIIBoundDeviceScreen。
/// 显示已绑定的小票 / 标签打印机, 支持添加 / 删除 / 重连。
class KoiDeviceManagementScreen extends StatefulWidget {
  const KoiDeviceManagementScreen({super.key});

  @override
  State<KoiDeviceManagementScreen> createState() =>
      _KoiDeviceManagementScreenState();
}

// 全局共享状态，仅用于 Example 演示。生产环境应使用 Provider/Redux。
final List<KoiBoundDevice> globalTicketDevices = [];
final List<KoiBoundDevice> globalLabelDevices = [];

class _KoiDeviceManagementScreenState extends State<KoiDeviceManagementScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final storage = context.read<KoiPrinterStorage>();
      final ticket = storage.getTicketPrinter();
      final label = storage.getLabelPrinter();

      setState(() {
        if (ticket != null && globalTicketDevices.isEmpty) {
          globalTicketDevices.add(
            KoiBoundDevice(name: ticket.name, config: ticket.config),
          );
        }
        if (label != null && globalLabelDevices.isEmpty) {
          globalLabelDevices.add(
            KoiBoundDevice(name: label.name, config: label.config),
          );
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final zplProfile = context.read<KoiPrinterManager>().profileDb?.findById(
      exampleZplProfileId,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('打印机管理')),
      body: ListView(
        children: [
          // ── 小票打印机区 ──
          _sectionHeader('小票打印机'),
          if (globalTicketDevices.isEmpty)
            const _EmptyDeviceTile(hint: '未绑定小票打印机'),
          for (final device in globalTicketDevices)
            _DeviceTile(
              device: device,
              isLabel: false,
              onDelete: () => unawaited(_removeDevice(device, isLabel: false)),
            ),
          _AddDeviceButton(
            onSelected: (type) => _addDevice(type, isLabel: false),
          ),

          const Divider(height: 32),

          // ── 标签打印机区 ──
          _sectionHeader('标签打印机'),
          if (globalLabelDevices.isEmpty)
            const _EmptyDeviceTile(hint: '未绑定标签打印机'),
          for (final device in globalLabelDevices)
            _DeviceTile(
              device: device,
              isLabel: true,
              onDelete: () => unawaited(_removeDevice(device, isLabel: true)),
            ),
          _AddDeviceButton(
            onSelected: (type) => _addDevice(type, isLabel: true),
            onAddZpl: zplProfile == null ? null : _addZplDevice,
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Container(
      color: Colors.grey.shade200,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }

  Future<void> _addDevice(
    KoiConnectionType type, {
    required bool isLabel,
  }) async {
    final device = await Navigator.of(context).push<KoiDiscoveredDevice>(
      MaterialPageRoute(builder: (_) => KoiScannerScreen(connectionType: type)),
    );

    if (device == null || !mounted) return;

    await _saveDevice(
      KoiDeviceInfo(
        name: device.name,
        config: device.config ?? _defaultConfig(device, type),
      ),
      isLabel: isLabel,
    );
  }

  Future<void> _addZplDevice() async {
    final config = await showDialog<KoiNetworkConnectionConfig>(
      context: context,
      builder: (_) => const _ZplDeviceDialog(),
    );
    if (config == null || !mounted) return;
    await _saveDevice(
      KoiDeviceInfo(
        name: config.deviceName,
        config: config,
        profileId: exampleZplProfileId,
      ),
      isLabel: true,
    );
  }

  Future<void> _saveDevice(KoiDeviceInfo info, {required bool isLabel}) async {
    final bound = KoiBoundDevice(name: info.name, config: info.config);
    final manager = context.read<KoiPrinterManager>();
    final storage = manager.storage;
    final saved = await (isLabel
        ? storage.saveLabelPrinter(info)
        : storage.saveTicketPrinter(info));
    if (!mounted) return;
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('保存打印机失败，请重新绑定')),
      );
      return;
    }
    setState(() {
      (isLabel ? globalLabelDevices : globalTicketDevices)
        ..clear()
        ..add(bound);
    });
    await manager.connectAll();
  }

  Future<void> _removeDevice(
    KoiBoundDevice device, {
    required bool isLabel,
  }) async {
    final storage = context.read<KoiPrinterStorage>();
    final manager = context.read<KoiPrinterManager>();
    setState(() {
      if (isLabel) {
        globalLabelDevices.remove(device);
      } else {
        globalTicketDevices.remove(device);
      }
    });
    if (isLabel) {
      await storage.saveLabelPrinter(null);
      await manager.disconnectLabelPrinter();
    } else {
      await storage.saveTicketPrinter(null);
      await manager.disconnectTicketPrinter();
    }
  }
}

// ── 辅助 Widget ──

class _EmptyDeviceTile extends StatelessWidget {
  const _EmptyDeviceTile({required this.hint});
  final String hint;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.print_disabled, color: Colors.grey),
      title: Text(hint, style: const TextStyle(color: Colors.grey)),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.device,
    required this.onDelete,
    required this.isLabel,
  });
  final KoiBoundDevice device;
  final VoidCallback onDelete;
  final bool isLabel;

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<KoiPrinterManager>();
    final adapter = boundPrinter(
      manager,
      label: isLabel,
      expected: device.config,
    );
    final state = adapter?.state ?? KoiConnectionState.disconnected;
    final isConnected = state == KoiConnectionState.ready;
    final statusText = isConnected
        ? '🟢 已连接'
        : (state == KoiConnectionState.connecting ? '🟡 连接中...' : '🔴 未连接');

    return ListTile(
      leading: Icon(
        _iconForType(device.connectionType),
        color: isConnected ? Colors.blue : Colors.grey,
      ),
      title: Text(device.name),
      subtitle: Text('${device.deviceId} - $statusText'),
      trailing: PopupMenuButton<String>(
        onSelected: (action) {
          switch (action) {
            case 'delete':
              onDelete();
            case 'test':
              final testConfig = examplePrintConfig(
                const KoiPrintConfig(),
                label: isLabel,
                labelProfile: manager.labelProfile,
              );
              final docs = isLabel
                  ? const KoiSenderLabelTemplate().build({}, testConfig)
                  : const KoiTestTicketTemplate().build(null, testConfig);
              executePrintJob(
                context,
                device,
                docs,
                isLabel,
                config: testConfig,
              );
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'test', child: Text('测试打印')),
          PopupMenuItem(value: 'delete', child: Text('删除')),
        ],
      ),
    );
  }

  IconData _iconForType(KoiConnectionType type) {
    return switch (type) {
      KoiConnectionType.ble => Icons.bluetooth,
      KoiConnectionType.classicBluetooth => Icons.bluetooth_audio,
      KoiConnectionType.network => Icons.wifi,
      KoiConnectionType.usb => Icons.usb,
    };
  }
}

class _AddDeviceButton extends StatelessWidget {
  const _AddDeviceButton({required this.onSelected, this.onAddZpl});
  final ValueChanged<KoiConnectionType> onSelected;
  final VoidCallback? onAddZpl;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.add_circle_outline, color: Colors.blue),
      title: const Text('添加打印机'),
      onTap: () => _showTypeSheet(context),
    );
  }

  void _showTypeSheet(BuildContext ctx) {
    showModalBottomSheet<void>(
      context: ctx,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.bluetooth),
              title: const Text('蓝牙 (BLE)'),
              onTap: () {
                Navigator.pop(ctx);
                onSelected(KoiConnectionType.ble);
              },
            ),
            ListTile(
              leading: const Icon(Icons.bluetooth_audio),
              title: const Text('经典蓝牙 (SPP)'),
              onTap: () {
                Navigator.pop(ctx);
                onSelected(KoiConnectionType.classicBluetooth);
              },
            ),
            ListTile(
              leading: const Icon(Icons.wifi),
              title: const Text('网络 (TCP/IP)'),
              onTap: () {
                Navigator.pop(ctx);
                onSelected(KoiConnectionType.network);
              },
            ),
            if (onAddZpl case final addZpl?)
              ListTile(
                leading: const Icon(Icons.label_outline),
                title: const Text('网络 ZPL II（203 dpi）'),
                onTap: () {
                  Navigator.pop(ctx);
                  addZpl();
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ZplDeviceDialog extends StatefulWidget {
  const _ZplDeviceDialog();

  @override
  State<_ZplDeviceDialog> createState() => _ZplDeviceDialogState();
}

class _ZplDeviceDialogState extends State<_ZplDeviceDialog> {
  final _form = GlobalKey<FormState>();
  late String _host;
  late int _port;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('网络 ZPL II 打印机'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            decoration: const InputDecoration(labelText: '主机名或 IP 地址'),
            validator: (value) {
              final host = value?.trim() ?? '';
              return host.isEmpty || RegExp(r'[\s/]').hasMatch(host)
                  ? '请输入主机名或 IP 地址'
                  : null;
            },
            onSaved: (value) => _host = value!.trim(),
          ),
          TextFormField(
            initialValue: '9100',
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'TCP 端口'),
            validator: (value) {
              final port = int.tryParse(value?.trim() ?? '');
              return port == null || port < 1 || port > 65535
                  ? '请输入有效端口'
                  : null;
            },
            onSaved: (value) => _port = int.parse(value!.trim()),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          final form = _form.currentState!;
          if (!form.validate()) return;
          form.save();
          Navigator.pop(
            context,
            KoiNetworkConnectionConfig(
              deviceName: 'ZPL $_host',
              host: _host,
              port: _port,
            ),
          );
        },
        child: const Text('绑定打印机'),
      ),
    ],
  );
}

// ── 数据模型 ──

class KoiBoundDevice {
  KoiBoundDevice({required this.name, required this.config});

  final String name;
  final KoiConnectionConfig config;

  String get deviceId => config.deviceId;
  KoiConnectionType get connectionType => config.connectionType;
}

KoiConnectionConfig _defaultConfig(
  KoiDiscoveredDevice device,
  KoiConnectionType type,
) {
  return switch (type) {
    KoiConnectionType.ble => KoiBleConnectionConfig(
      deviceName: device.name,
      deviceId: device.deviceId,
    ),
    KoiConnectionType.classicBluetooth => KoiClassicBluetoothConnectionConfig(
      deviceName: device.name,
      address: device.deviceId,
    ),
    KoiConnectionType.network => KoiNetworkConnectionConfig(
      deviceName: device.name,
      host: device.deviceId,
    ),
    KoiConnectionType.usb => throw const KoiConnectionException(
      code: KoiConnectionErrorCode.unsupported,
      operation: 'saveDevice',
      message: 'USB printer connections are not implemented.',
    ),
  };
}

Future<void> executePrintJob(
  BuildContext context,
  KoiBoundDevice device,
  List<KoiPrintDocument> docs,
  bool isLabel, {
  KoiPrintConfig config = const KoiPrintConfig(),
}) async {
  final manager = context.read<KoiPrinterManager>();

  final result = await _sendPrintJob(manager, device, docs, isLabel, config);
  if (!context.mounted) return;
  final message = switch (result) {
    KoiPrintSuccess() => '已传输 ${result.bytesSent} 字节，请核对出纸',
    KoiPrintFailure(mayHavePrinted: true) =>
      '传输中断，可能已部分打印，请先核对出纸。${result.error}',
    KoiPrintFailure() => '打印失败：${result.error}',
  };
  ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: result is KoiPrintFailure ? Colors.red : null,
      ),
    );
}

Future<KoiPrintResult> _sendPrintJob(
  KoiPrinterManager manager,
  KoiBoundDevice device,
  List<KoiPrintDocument> docs,
  bool isLabel,
  KoiPrintConfig config,
) async {
  try {
    final target = boundPrinter(
      manager,
      label: isLabel,
      expected: device.config,
    );
    if (target?.isReady != true) {
      return const KoiPrintFailure(error: '目标打印机未连接或已更换，请确认连接后重试');
    }
    if (docs.isEmpty ||
        docs.any((doc) => (doc is KoiLabelDocument) != isLabel)) {
      return const KoiPrintFailure(error: '请检查打印内容与目标打印机类型');
    }
    // Preflight the complete batch together and bind it to this session.
    return await manager.submit(
      KoiPrintRequest(
        documents: docs,
        options: KoiPrintOptions(
          copies: config.copies,
          protocol: config.renderer.protocol,
          paperSize: isLabel ? null : config.paperSize,
          qrStrategy: config.renderer.qrStrategy,
          cutBehavior: config.cutBehavior,
        ),
      ),
    );
  } on Object catch (error) {
    return KoiPrintFailure(error: error.toString());
  }
}
