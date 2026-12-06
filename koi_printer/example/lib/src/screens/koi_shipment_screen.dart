import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/screens/koi_device_management_screen.dart';
import 'package:koi_printer_example/src/template/ticket/koi_shipment_template.dart';
import 'package:material_ui/material_ui.dart';

// ═══════════════════════════════════════════════════════════
// 数据源 — 来自表格截图的襄阳批次
// ═══════════════════════════════════════════════════════════

/// 襄阳批次数据 (从截图中提取)。
const xiangYangBatch = ShipmentBatch(
  province: '襄阳云校',
  entries: [
    ShipmentEntry(
      schoolName: '兴山一中 24级28班',
      tabletCount: 20,
      recipientName: '陈秀雄',
      phone: '15629376229',
      address: '湖北省宜昌市兴山县第一中学（门卫室）',
    ),
    ShipmentEntry(
      schoolName: '襄阳24中29班',
      tabletCount: 18,
      recipientName: '勾莹莹',
      phone: '15971812523',
      address: '湖北省襄阳市第二十四中门卫室',
    ),
    ShipmentEntry(
      schoolName: '文理附中24级30班',
      tabletCount: 14,
      recipientName: '魏冉',
      phone: '17807202824',
      address: '湖北省襄阳市襄城区环城路西巷口盛丰路9号湖北文理学院附属中学-东北门',
    ),
    ShipmentEntry(schoolName: '黄陂六中24级2个班', tabletCount: 30),
    ShipmentEntry(
      schoolName: '枣阳二中25级3个班',
      tabletCount: 25,
      recipientName: '魏雅琪',
      phone: '18727067289',
      address: '湖北省襄阳市枣阳市第二中学',
    ),
    ShipmentEntry(
      schoolName: '黄陂六中25级1个班',
      tabletCount: 16,
      recipientName: '王书冉',
      phone: '19721362113',
    ),
    ShipmentEntry(
      schoolName: '兴山一中25级25班',
      tabletCount: 15,
      recipientName: '张婵娟',
      phone: '13972551098',
      address: '湖北省宜昌市兴山县第一中学（门卫室）',
    ),
  ],
);

/// 安徽云校批次数据。
// final anhuiBatch = ShipmentBatch(
//   province: '安徽云校',
//   tabletsPerBox: 10,
//   entries: [
//     const ShipmentEntry(
//       schoolName: '亳州风华高级中学27届',
//       tabletCount: 50,
//       recipientName: '张悦蒙',
//       phone: '15055548960',
//       address: '安徽省亳州市谯城区赵桥乡银杏路风华高级中学',
//     ),
//     const ShipmentEntry(
//       schoolName: '萧县鹏程中学2027届',
//       tabletCount: 36,
//       recipientName: '耿阳阳',
//       phone: '15505191989',
//       address: '安徽省宿州市萧县鹏程中学凤北校区',
//     ),
//     const ShipmentEntry(
//       schoolName: '利辛启明高级中学',
//       tabletCount: 60,
//       recipientName: '冉梦珂',
//       phone: '19856101312',
//       address: '安徽省亳州市利辛县城关镇利辛启明高级中学',
//     ),
//     const ShipmentEntry(
//       schoolName: '安徽师范大学第二附属中学27届',
//       tabletCount: 34,
//       recipientName: '郭淑娴',
//       phone: '18251767379',
//       address: '安徽省芜湖市弋江区安徽师范大学第二附属中学',
//     ),
//   ],
// );

/// 陕西云校批次数据。
// final shanxiBatch = ShipmentBatch(
//   province: '陕西云校',
//   tabletsPerBox: 10,
//   entries: [
//     const ShipmentEntry(
//       schoolName: '槐芽中学',
//       tabletCount: 37,
//       recipientName: '王涵',
//       phone: '18829518138',
//       address: '陕西省宝鸡市眉县槐芽镇眉县槐芽中学',
//     ),
//     const ShipmentEntry(
//       schoolName: '吴起高级中学',
//       tabletCount: 74,
//       recipientName: '张可春',
//       phone: '17358317558',
//       address: '陕西省延安市吴起县吴起高级中学',
//     ),
//     const ShipmentEntry(
//       schoolName: '港务实验',
//       tabletCount: 14,
//       recipientName: '李维',
//       phone: '18409181395',
//       address: '陕西省西安市灞桥区新筑街道十字东800米 西安国际港务区实验中学',
//     ),
//     const ShipmentEntry(
//       schoolName: '西港花园高级中学',
//       tabletCount: 51,
//       recipientName: '王二明',
//       phone: '15802917690',
//       address: '陕西省西安市灞桥区西港花园高级中学',
//     ),
//     const ShipmentEntry(
//       schoolName: '洛南中学',
//       tabletCount: 106,
//       recipientName: '路天祥',
//       phone: '15399316361',
//       address: '陕西省商洛市洛南县洛南中学',
//     ),
//   ],
// );

// ═══════════════════════════════════════════════════════════
// 发货打印页面
// ═══════════════════════════════════════════════════════════

/// 发货打印页面 — 展示数据表格 + 一键打印。
class KoiShipmentScreen extends StatefulWidget {
  const KoiShipmentScreen({super.key});

  @override
  State<KoiShipmentScreen> createState() => _KoiShipmentScreenState();
}

class _KoiShipmentScreenState extends State<KoiShipmentScreen> {
  final ShipmentBatch _batch = xiangYangBatch;
  bool _isPrinting = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('${_batch.province} · 发货清单'),
        actions: [
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${_batch.entries.length}校 ${_batch.totalTablets}台 ${_batch.totalBoxes}箱',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // ── 表头 ──
          Container(
            color: const Color(0xFF4A86C8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: const Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    '学校名称',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                SizedBox(
                  width: 50,
                  child: Text(
                    '数量',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    '邮寄信息',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── 数据列表 ──
          Expanded(
            child: ListView.separated(
              itemCount: _batch.entries.length,
              separatorBuilder: (context, index) =>
                  Divider(height: 1, color: Colors.grey.shade300),
              itemBuilder: (context, index) {
                final e = _batch.entries[index];
                return Container(
                  color: index.isEven ? Colors.white : Colors.grey.shade50,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 学校
                      Expanded(
                        flex: 3,
                        child: Text(
                          e.schoolName,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                      // 数量
                      SizedBox(
                        width: 50,
                        child: Text(
                          '${e.tabletCount}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      // 邮寄信息
                      Expanded(
                        flex: 4,
                        child: e.hasMailingInfo
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (e.recipientName != null)
                                    Text(
                                      e.recipientName!,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  if (e.phone != null)
                                    Text(
                                      e.phone!,
                                      style: TextStyle(
                                        color: Colors.grey.shade700,
                                      ),
                                    ),
                                  if (e.address != null)
                                    Text(
                                      e.address!,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                ],
                              )
                            : Text(
                                '待补充',
                                style: TextStyle(
                                  color: Colors.orange.shade700,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          // ── 底部统计 + 打印按钮 ──
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            padding: const EdgeInsets.all(16),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  // 统计信息
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '共 ${_batch.entries.length} 所学校',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '平板: ${_batch.totalTablets} 台  '
                          '共 ${_batch.totalBoxes} 箱  '
                          '(每箱${_batch.tabletsPerBox}台)',
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 打印按钮
                  FilledButton.icon(
                    onPressed: _isPrinting ? null : () => _doPrint(context),
                    icon: _isPrinting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.print),
                    label: Text(
                      _isPrinting ? '打印中...' : '打印全部 (${_batch.totalBoxes}张)',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _doPrint(BuildContext context) async {
    // 检查是否有绑定的小票打印机
    if (globalTicketDevices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请先前往设置页面绑定小票打印机'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isPrinting = true);

    try {
      const template = KoiShipmentTemplate();
      const config = KoiPrintConfig();

      // 生成所有文档 (每校每箱一张)
      final docs = template.build(_batch, config);

      // 执行打印
      await executePrintJob(
        context,
        globalTicketDevices.first,
        docs,
        false,
      );
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }
}
