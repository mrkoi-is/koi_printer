import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/print_target.dart';
import 'package:koi_printer_example/src/screens/koi_device_management_screen.dart';
import 'package:koi_printer_example/src/screens/koi_remote_receiver_screen.dart';
import 'package:koi_printer_example/src/screens/koi_shipment_screen.dart';
import 'package:koi_printer_example/src/template/koi_templates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Mock Data for the templates
final _mockData = <String, dynamic>{
  'waybillNo': 'YT1234567890987',
  'senderName': '李清照',
  'senderCity': '杭州市',
  'receiverName': '苏轼',
  'receiverInfo': '苏轼 13912345678',
  'receiverCity': '眉山市',
  'address': '四川省眉山市东坡区三苏祠',
  'routeNo': 'BJ-SH-001',
  'driver': '张三丰',
  'totalPackages': 156,
  'code': '8872',
  'location': 'A区-03架',
  'orderNo': 'PO202602260001',
  'amount': '128.50',
  'method': '微信支付',
  'items': [
    {'name': '丝绸长裙', 'count': 2, 'weight': 0.8},
    {'name': '西湖龙井礼盒', 'count': 1, 'weight': 1.2},
  ],
};

/// 示例应用入口点
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Storage and Preferences
  final sharedPrefs = await SharedPreferences.getInstance();
  final storage = KoiPrinterStorage(sharedPrefs);
  final prefs = KoiUserPreferences(sharedPrefs);

  // Initialize Printer Manager and Auto-Connect
  final bundledProfiles = KoiPrinterProfileDb();
  await bundledProfiles.loadFromAsset();
  final profiles = KoiPrinterProfileDb();
  final zplProfile = bundledProfiles.findById(exampleZplProfileId);
  if (zplProfile != null) profiles.addProfile(zplProfile);
  final manager = KoiPrinterManager(storage: storage, profileDb: profiles);
  manager.startAutoConnect();

  runApp(
    MultiProvider(
      providers: [
        Provider.value(value: storage),
        Provider.value(value: prefs),
        ChangeNotifierProvider.value(value: manager),
      ],
      child: const KoiPrinterExampleApp(),
    ),
  );
}

class KoiPrinterExampleApp extends StatelessWidget {
  const KoiPrinterExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Koi Printer Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          PreviewScreen(
            onNavigateToDeviceManagement: () =>
                setState(() => _currentIndex = 3),
          ),
          const EditorDemoScreen(),
          const KoiShipmentScreen(),
          const KoiDeviceManagementScreen(),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const KoiRemoteReceiverScreen(),
          ),
        ),
        icon: const Icon(Icons.wifi),
        label: const Text('接收打样'),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (v) => setState(() => _currentIndex = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.preview), label: '预览与模板'),
          NavigationDestination(icon: Icon(Icons.edit), label: '编辑器'),
          NavigationDestination(icon: Icon(Icons.local_shipping), label: '发货'),
          NavigationDestination(icon: Icon(Icons.settings), label: '设置'),
        ],
      ),
    );
  }
}

class PreviewScreen extends StatefulWidget {
  const PreviewScreen({required this.onNavigateToDeviceManagement, super.key});

  final VoidCallback onNavigateToDeviceManagement;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  KoiPrintConfig _config = const KoiPrintConfig();
  int _templateIndex = 0;

  final List<_PreviewTemplate> _templates = [
    _PreviewTemplate.ticket(
      'TMS 动态模板 (JSON+Engine)',
      (config) => const KoiDynamicTemplateDemo().build(_mockData, config),
    ),
    _PreviewTemplate.ticket(
      '寄件小票 (多联)',
      (config) => const KoiSenderTicketTemplate().build(_mockData, config),
    ),
    _PreviewTemplate.ticket(
      '到件小票',
      (config) => const KoiReceiverTicketTemplate().build(_mockData, config),
    ),
    _PreviewTemplate.ticket(
      '交接单',
      (config) => const KoiDeliveryNoteTemplate().build(_mockData, config),
    ),
    _PreviewTemplate.ticket(
      '寄存凭条',
      (config) => const KoiDepositTemplate().build(_mockData, config),
    ),
    _PreviewTemplate.ticket(
      '退款凭证',
      (config) => const KoiFinanceTicketTemplate(
        isPayment: true,
      ).build(_mockData, config),
    ),
    _PreviewTemplate.ticket(
      '收款凭证',
      (config) => const KoiFinanceTicketTemplate().build(_mockData, config),
    ),
    _PreviewTemplate.ticket(
      '功能测试页',
      (config) => const KoiTestTicketTemplate().build(null, config),
    ),
    _PreviewTemplate.label(
      '寄件标签 (6种样式)',
      (config) => const KoiSenderLabelTemplate().build(_mockData, config),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final template = _templates[_templateIndex];
    final isLabel = template.isLabel;

    final effectiveConfig = examplePrintConfig(
      _config,
      label: isLabel,
      labelProfile: context.watch<KoiPrinterManager>().labelProfile,
    );

    // Generate documents from template
    final docs = template.build(effectiveConfig);

    return Scaffold(
      appBar: AppBar(
        title: const Text('模板预览'),
        actions: [
          Builder(
            builder: (context) {
              return IconButton(
                icon: const Icon(Icons.tune),
                tooltip: '打印参数配置',
                onPressed: () => Scaffold.of(context).openEndDrawer(),
              );
            },
          ),
        ],
      ),
      endDrawer: Drawer(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                '通用配置',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
              const SizedBox(height: 16),
              DropdownButton<KoiPaperSize>(
                isExpanded: true,
                value: effectiveConfig.paperSize,
                items: const [
                  DropdownMenuItem(
                    value: KoiPaperSize.mm58,
                    child: Text('58mm (384点宽)'),
                  ),
                  DropdownMenuItem(
                    value: KoiPaperSize.mm80,
                    child: Text('80mm (576点宽)'),
                  ),
                ],
                onChanged: (v) =>
                    setState(() => _config = _config.copyWith(paperSize: v)),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('打印份数:'),
                  Text(
                    '${effectiveConfig.copies} 份',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('1份'),
                    onPressed: () =>
                        setState(() => _config = _config.copyWith(copies: 1)),
                    backgroundColor: effectiveConfig.copies == 1
                        ? Colors.blue.shade100
                        : null,
                  ),
                  ActionChip(
                    label: const Text('5份'),
                    onPressed: () =>
                        setState(() => _config = _config.copyWith(copies: 5)),
                    backgroundColor: effectiveConfig.copies == 5
                        ? Colors.blue.shade100
                        : null,
                  ),
                  ActionChip(
                    label: const Text('50份 (压力测试)'),
                    onPressed: () =>
                        setState(() => _config = _config.copyWith(copies: 50)),
                    backgroundColor: effectiveConfig.copies == 50
                        ? Colors.red.shade100
                        : null,
                  ),
                  ActionChip(
                    label: const Text('100份 (极限)'),
                    onPressed: () =>
                        setState(() => _config = _config.copyWith(copies: 100)),
                    backgroundColor: effectiveConfig.copies == 100
                        ? Colors.red.shade200
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text('顶部空行:'),
              Slider(
                value: effectiveConfig.headerEmptyLines.toDouble(),
                max: 10,
                divisions: 10,
                label: effectiveConfig.headerEmptyLines.toString(),
                onChanged: (v) => setState(
                  () => _config = _config.copyWith(headerEmptyLines: v.toInt()),
                ),
              ),
              const Divider(height: 32),
              if (!isLabel) ...[
                const Text(
                  '小票样式参数',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                DropdownButton<KoiStubType>(
                  isExpanded: true,
                  value: effectiveConfig.stubType,
                  items: KoiStubType.values
                      .map(
                        (e) => DropdownMenuItem(value: e, child: Text(e.name)),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _config = _config.copyWith(stubType: v)),
                ),
                const SizedBox(height: 16),
                DropdownButton<KoiCutBehavior>(
                  isExpanded: true,
                  value: effectiveConfig.cutBehavior,
                  items: KoiCutBehavior.values
                      .map(
                        (e) => DropdownMenuItem(value: e, child: Text(e.name)),
                      )
                      .toList(),
                  onChanged: (v) => setState(
                    () => _config = _config.copyWith(cutBehavior: v),
                  ),
                ),
              ] else ...[
                const Text(
                  '标签样式参数',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                DropdownButton<KoiLabelStyle>(
                  isExpanded: true,
                  value: effectiveConfig.labelStyle,
                  items: KoiLabelStyle.values
                      .map(
                        (e) => DropdownMenuItem(value: e, child: Text(e.name)),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _config = _config.copyWith(labelStyle: v)),
                ),
              ],
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          // 顶部模板选择器
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                isExpanded: true,
                value: _templateIndex,
                items: List.generate(
                  _templates.length,
                  (i) => DropdownMenuItem(
                    value: i,
                    child: Text(
                      _templates[i].name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                onChanged: (v) => setState(() => _templateIndex = v ?? 0),
              ),
            ),
          ),
          const Divider(height: 1),
          // 渲染预览区
          Expanded(
            child: ColoredBox(
              color: Colors.grey.shade200,
              child: ListView.separated(
                padding: const EdgeInsets.only(
                  top: 16,
                  bottom: 80,
                  left: 16,
                  right: 16,
                ),
                itemCount: docs.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 24),
                itemBuilder: (context, i) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '第 ${i + 1} 联: ${docs[i].name}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.black54,
                          ),
                        ),
                        const SizedBox(height: 8),
                        FittedBox(
                          alignment: Alignment.topCenter,
                          child: KoiPreviewRenderer.build(
                            document: docs[i],
                            paperWidthPx:
                                effectiveConfig.paperSize == KoiPaperSize.mm80
                                ? 576
                                : 384, // 动态适配纸张真实点数
                            fontFamily: koiPrintingFontFamily,
                            labelProtocol: effectiveConfig.renderer.protocol,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        onPressed: () {
          final isLabel = docs.isNotEmpty && docs.first is KoiLabelDocument;
          final devices = isLabel ? globalLabelDevices : globalTicketDevices;
          final printerTypeName = isLabel ? '标签打印机' : '小票打印机';

          if (devices.isNotEmpty) {
            final device = devices.first;
            executePrintJob(
              context,
              device,
              docs,
              isLabel,
              config: effectiveConfig,
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('请先前往设置页面绑定$printerTypeName')),
            );
            widget.onNavigateToDeviceManagement();
          }
        },
        child: const Icon(Icons.print),
      ),
    );
  }
}

class _PreviewTemplate {
  const _PreviewTemplate.ticket(this.name, this.build) : isLabel = false;

  const _PreviewTemplate.label(this.name, this.build) : isLabel = true;

  final String name;
  final bool isLabel;
  final List<KoiPrintDocument> Function(KoiPrintConfig config) build;
}

class EditorDemoScreen extends StatefulWidget {
  const EditorDemoScreen({super.key});

  @override
  State<EditorDemoScreen> createState() => _EditorDemoScreenState();
}

class _EditorDemoScreenState extends State<EditorDemoScreen> {
  Object _element = const KoiTextElement(
    text: 'Koi Printer 动态编辑器',
    size: KoiTextSize.size2,
    bold: true,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('元素编辑器演示')),
      body: Column(
        children: [
          Expanded(
            flex: 2,
            child: Container(
              color: Colors.grey[200],
              alignment: Alignment.center,
              child: SingleChildScrollView(
                child: KoiPreviewRenderer.build(
                  document: KoiTicketDocument(
                    elements: [_element as KoiTicketElement],
                  ),
                  paperWidthPx: 384,
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            flex: 3,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '编辑属性:',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  KoiElementEditor(
                    element: _element,
                    onChanged: (val) {
                      setState(() {
                        _element = val;
                      });
                    },
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    '切换元素类型:',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton(
                        onPressed: () => setState(
                          () => _element = const KoiTextElement(text: '文本元素'),
                        ),
                        child: const Text('Text'),
                      ),
                      ElevatedButton(
                        onPressed: () => setState(
                          () => _element = const KoiBarcodeElement(
                            data: '12345678',
                          ),
                        ),
                        child: const Text('Barcode'),
                      ),
                      ElevatedButton(
                        onPressed: () => setState(
                          () => _element = const KoiQrCodeElement(
                            data: 'https://koi.com',
                          ),
                        ),
                        child: const Text('QR Code'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
