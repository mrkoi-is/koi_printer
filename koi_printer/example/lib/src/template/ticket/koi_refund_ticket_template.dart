import 'package:koi_printer/koi_printer.dart';

/// 退票模板。
/// 打印退款/退货小票，含退款金额和原单号。
class KoiRefundTicketTemplate
    implements KoiTicketTemplate<Map<String, dynamic>> {
  const KoiRefundTicketTemplate();

  @override
  List<KoiTicketDocument> build(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    return [
      KoiTicketDocument(
        name: '退票',
        paperSize: config.paperSize,
        elements: [
          // 标题
          const KoiTextElement(
            text: '退  款  凭  证',
            align: KoiTextAlign.center,
            bold: true,
            size: KoiTextSize.size2,
          ),
          const KoiSpacerElement(),
          const KoiDividerElement(),

          // 公司信息
          const KoiTextElement(
            text: '{{company_name}}',
            align: KoiTextAlign.center,
          ),
          const KoiTextElement(
            text: '{{company_address}}',
            align: KoiTextAlign.center,
          ),
          const KoiDividerElement(),

          // 退款信息
          const KoiTextRowElement(
            columns: [
              KoiTextColumn(text: '原单号', ratio: 4),
              KoiTextColumn(text: '{{original_sn}}', ratio: 8),
            ],
          ),
          const KoiTextRowElement(
            columns: [
              KoiTextColumn(text: '退款单号', ratio: 4),
              KoiTextColumn(text: '{{refund_sn}}', ratio: 8),
            ],
          ),
          const KoiTextRowElement(
            columns: [
              KoiTextColumn(text: '退款原因', ratio: 4),
              KoiTextColumn(text: '{{reason}}', ratio: 8),
            ],
          ),
          const KoiTextRowElement(
            columns: [
              KoiTextColumn(text: '退款时间', ratio: 4),
              KoiTextColumn(text: '{{refund_time}}', ratio: 8),
            ],
          ),
          const KoiDividerElement(),

          // 金额
          const KoiTextRowElement(
            columns: [
              KoiTextColumn(text: '原金额', ratio: 6),
              KoiTextColumn(
                text: '¥{{original_amount}}',
                ratio: 6,
                align: KoiTextAlign.right,
              ),
            ],
          ),
          const KoiTextRowElement(
            columns: [
              KoiTextColumn(text: '退款金额', ratio: 6, bold: true),
              KoiTextColumn(
                text: '¥{{refund_amount}}',
                ratio: 6,
                align: KoiTextAlign.right,
              ),
            ],
          ),
          const KoiDividerElement(),

          // 操作员
          const KoiTextRowElement(
            columns: [
              KoiTextColumn(text: '经手人', ratio: 4),
              KoiTextColumn(text: '{{operator}}', ratio: 8),
            ],
          ),
          const KoiSpacerElement(),

          // 声明
          const KoiTextElement(
            text: '此票据作为退款凭证，请妥善保管',
            align: KoiTextAlign.center,
          ),
          const KoiSpacerElement(lines: 2),
          const KoiCutElement(),
        ],
      ),
    ];
  }
}
