import 'package:koi_printer/koi_printer.dart';

/// 发货条目数据模型。
/// Data model for a single school shipment entry.
class ShipmentEntry {
  /// 创建发货条目。
  const ShipmentEntry({
    required this.schoolName,
    required this.tabletCount,
    this.recipientName,
    this.phone,
    this.address,
  });

  /// 学校名称 (如 "兴山一中 24级28班")。
  final String schoolName;

  /// 平板需求数量。
  final int tabletCount;

  /// 收件人姓名 (可选)。
  final String? recipientName;

  /// 收件人电话 (可选)。
  final String? phone;

  /// 收件地址 (可选)。
  final String? address;

  /// 是否有完整的邮寄信息。
  bool get hasMailingInfo =>
      recipientName != null || phone != null || address != null;
}

/// 发货批次数据 — 一个省份下所有学校的集合。
/// Represents a full shipment batch for a single province/region.
class ShipmentBatch {
  /// 创建发货批次。
  const ShipmentBatch({
    required this.province,
    required this.entries,
    this.tabletsPerBox = 10,
  });

  /// 省份/地区名称 (如 "湖北省")。
  final String province;

  /// 所有学校条目。
  final List<ShipmentEntry> entries;

  /// 每箱平板数量 (用于计算箱数)。
  final int tabletsPerBox;

  /// 平板总数。
  int get totalTablets => entries.fold(0, (sum, e) => sum + e.tabletCount);

  /// 总箱数。
  int get totalBoxes =>
      entries.fold(0, (sum, e) => sum + _boxCount(e.tabletCount));

  /// 计算单个条目的箱数。
  int _boxCount(int tablets) => (tablets / tabletsPerBox).ceil();
}

// ═══════════════════════════════════════════════════════════
// 模板实现
// ═══════════════════════════════════════════════════════════

/// 发货小票模板 — 连续打印所有学校的发货信息。
/// Shipment ticket template that prints one receipt per school entry.
///
/// 打印布局 (80mm 小票):
/// ```
/// ═══════════════════════════
///        湖 北 省          ← 省份 (大字居中)
///    兴山一中 24级28班      ← 学校名 (居中)
/// ───────────────────────────
///  收件人: 陈秀雄
///  电  话: 15629376229
///  地  址: 湖北省宜昌市...
/// ───────────────────────────
///  第 1 箱 / 共 2 箱
///  平板数量: 20 台
///  平板总数: 138 台
/// ═══════════════════════════
///           [切纸]
/// ```
class KoiShipmentTemplate implements KoiTicketTemplate<ShipmentBatch> {
  /// 创建发货小票模板。
  const KoiShipmentTemplate();

  @override
  List<KoiTicketDocument> build(ShipmentBatch data, KoiPrintConfig config) {
    final documents = <KoiTicketDocument>[];

    for (final entry in data.entries) {
      final boxCount = (entry.tabletCount / data.tabletsPerBox).ceil();

      // 每个学校可能有多箱, 每箱打一张
      for (var box = 1; box <= boxCount; box++) {
        final tabletsInThisBox =
            (box == boxCount && entry.tabletCount % data.tabletsPerBox != 0)
            ? entry.tabletCount % data.tabletsPerBox
            : data.tabletsPerBox;

        documents.add(
          _buildEntry(
            data: data,
            entry: entry,
            boxIndex: box,
            boxTotal: boxCount,
            tabletsInThisBox: tabletsInThisBox,
            config: config,
          ),
        );
      }
    }

    return documents;
  }

  KoiTicketDocument _buildEntry({
    required ShipmentBatch data,
    required ShipmentEntry entry,
    required int boxIndex,
    required int boxTotal,
    required int tabletsInThisBox,
    required KoiPrintConfig config,
  }) {
    final elements = <KoiTicketElement>[
      // ── 顶部空行 ──
      const KoiSpacerElement(lines: 1),

      // ── 双线分隔 ──
      const KoiDividerElement(char: '═'),

      // ── 省份 (大字居中) ──
      KoiTextElement(
        text: data.province,
        size: KoiTextSize.size2,
        align: KoiTextAlign.center,
        bold: true,
      ),

      const KoiSpacerElement(lines: 1),

      // ── 学校名 (居中) ──
      KoiTextElement(
        text: entry.schoolName,
        size: KoiTextSize.size2,
        align: KoiTextAlign.center,
      ),

      // ── 分隔线 ──
      const KoiDividerElement(),

      // ── 邮寄信息 ──
      if (entry.hasMailingInfo) ...[
        if (entry.recipientName != null)
          KoiTextRowElement(
            columns: [
              const KoiTextColumn(text: '收件人:', ratio: 1, bold: true),
              KoiTextColumn(text: entry.recipientName!, ratio: 2),
            ],
          ),
        if (entry.phone != null)
          KoiTextRowElement(
            columns: [
              const KoiTextColumn(text: '电  话:', ratio: 1, bold: true),
              KoiTextColumn(text: entry.phone!, ratio: 2),
            ],
          ),
        if (entry.address != null)
          KoiTextElement(text: '地  址: ${entry.address!}'),
      ] else
        const KoiTextElement(text: '(邮寄信息待补充)', align: KoiTextAlign.center),

      // ── 分隔线 ──
      const KoiDividerElement(),

      // ── 箱号 / 总箱数 ──
      KoiTextElement(
        text: '第 $boxIndex 箱 / 共 $boxTotal 箱',
        size: KoiTextSize.size2,
        align: KoiTextAlign.center,
        bold: true,
      ),

      const KoiSpacerElement(lines: 1),

      // ── 平板数量 ──
      KoiTextRowElement(
        columns: [
          const KoiTextColumn(text: '平板数量:', ratio: 1, bold: true),
          KoiTextColumn(
            text: '$tabletsInThisBox/${entry.tabletCount} 台',
            ratio: 1,
            align: KoiTextAlign.right,
          ),
        ],
      ),

      // // ── 底部双线 ──
      // const KoiDividerElement(char: '═'),
    ];

    return KoiTicketDocument(
      name: '${entry.schoolName} $boxIndex/$boxTotal',
      paperSize: config.paperSize,
      elements: elements,
    );
  }
}
