import 'package:koi_printer/koi_printer.dart';

/// TMS 货物标签模板 — 80mm x 50mm (支持 6 种样式切换)
/// 常用于物流中转站的货物分拣标签。
class KoiSenderLabelTemplate implements KoiLabelTemplate<Map<String, dynamic>> {
  const KoiSenderLabelTemplate();

  @override
  List<KoiLabelDocument> build(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    switch (config.labelStyle) {
      case KoiLabelStyle.style2:
        return [_buildStyle2(data, config)];
      case KoiLabelStyle.style3:
        return [_buildStyle3(data, config)];
      case KoiLabelStyle.style4:
        return [_buildStyle4(data, config)];
      case KoiLabelStyle.style5:
        return [_buildStyle5(data, config)];
      case KoiLabelStyle.style6:
        return [_buildStyle6(data, config)];
      case KoiLabelStyle.style1:
        return [_buildStyle1(data, config)];
    }
  }

  /// 样式 1: 标准物流标签 (80x50mm - 头部到站与路由，中间条码，底部收件与件数)
  KoiLabelDocument _buildStyle1(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    final waybillNo = data['waybillNo']?.toString() ?? 'N/A';
    final receiverCity = data['receiverCity']?.toString() ?? '收件市';
    final address = data['address']?.toString() ?? '';
    final routeNo = data['routeNo']?.toString() ?? '';
    final location = data['location']?.toString() ?? '';
    final totalPackages = data['totalPackages']?.toString() ?? '1';

    const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

    return KoiLabelDocument(
      name: 'TMS货物标签(Style1)-$waybillNo',
      elements: [
        setup,
        // 外边框
        const KoiLabelBoxElement(
          x: 10,
          y: 10,
          width: 620,
          height: 380,
          thickness: 4,
        ),
        // 顶部区域: 目的地 + 路由信息
        const KoiLabelBoxElement(
          x: 10,
          y: 10,
          width: 620,
          height: 90,
          thickness: 4,
        ),
        const KoiPositionedTextElement(x: 20, y: 25, text: '到站:', fontSize: 48),
        KoiPositionedTextElement(
          x: 160,
          y: 15,
          text: receiverCity,
          fontSize: 64,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 420,
          y: 25,
          text: routeNo,
          fontSize: 32,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 420,
          y: 60,
          text: '区位: $location',
        ),

        // 中间区域: 条码
        KoiPositionedBarcodeElement(x: 60, y: 120, data: waybillNo, height: 80),
        KoiPositionedTextElement(
          x: 180,
          y: 210,
          text: waybillNo,
          fontSize: 32,
          bold: true,
        ),

        // 分割线
        const KoiLabelBoxElement(x: 10, y: 260, width: 620, height: 4),

        // 底部区域: 地址 + 件数
        const KoiPositionedTextElement(
          x: 20,
          y: 280,
          text: '收件:',
          fontSize: 32,
        ),
        KoiLabelBlockTextElement(
          x: 110,
          y: 280,
          width: 350,
          height: 90,
          text: address,
        ),
        const KoiLabelLineElement(x: 480, y: 260, width: 4, height: 130),
        const KoiPositionedTextElement(
          x: 500,
          y: 280,
          text: '件数',
        ),
        KoiPositionedTextElement(
          x: 500,
          y: 310,
          text: totalPackages,
          fontSize: 48,
          bold: true,
        ),

        const KoiLabelPrintElement(),
      ],
    );
  }

  /// 样式 2: 双码核验标签 (二维码 + 一维码，左侧二维码核验)
  KoiLabelDocument _buildStyle2(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    final waybillNo = data['waybillNo']?.toString() ?? 'N/A';
    final receiverCity = data['receiverCity']?.toString() ?? '收件市';
    final senderCity = data['senderCity']?.toString() ?? '发件市';
    final address = data['address']?.toString() ?? '';
    final routeNo = data['routeNo']?.toString() ?? '';
    final totalPackages = data['totalPackages']?.toString() ?? '1';

    const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

    return KoiLabelDocument(
      name: 'TMS双码标签(Style2)-$waybillNo',
      elements: [
        setup,
        const KoiLabelBoxElement(
          x: 10,
          y: 10,
          width: 620,
          height: 380,
          thickness: 3,
        ),

        const KoiLabelBoxElement(x: 10, y: 10, width: 620, height: 50),
        const KoiPositionedTextElement(
          x: 20,
          y: 20,
          text: '【双码核验寄件单】',
          fontSize: 28,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 420,
          y: 20,
          text: '件数: $totalPackages',
          fontSize: 28,
          bold: true,
        ),

        KoiPositionedQrCodeElement(x: 30, y: 80, data: waybillNo),

        KoiPositionedTextElement(
          x: 230,
          y: 80,
          text: '$senderCity ➔ $receiverCity',
          fontSize: 44,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 230,
          y: 140,
          text: '路由: $routeNo',
          fontSize: 32,
        ),
        KoiLabelBlockTextElement(
          x: 230,
          y: 180,
          width: 380,
          height: 55,
          text: '地址: $address',
        ),

        const KoiLabelLineElement(x: 10, y: 240, width: 620, height: 3),

        KoiPositionedBarcodeElement(x: 80, y: 260, data: waybillNo, height: 70),
        KoiPositionedTextElement(
          x: 200,
          y: 345,
          text: waybillNo,
          fontSize: 28,
          bold: true,
        ),

        const KoiLabelPrintElement(),
      ],
    );
  }

  /// 样式 3: 反显强调标签 (反显黑底白字高亮目的地)
  KoiLabelDocument _buildStyle3(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    final waybillNo = data['waybillNo']?.toString() ?? 'N/A';
    final receiverCity = data['receiverCity']?.toString() ?? '收件市';
    final location = data['location']?.toString() ?? '';
    final driver = data['driver']?.toString() ?? '未指派';
    final totalPackages = data['totalPackages']?.toString() ?? '1';

    const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

    return KoiLabelDocument(
      name: 'TMS反显标签(Style3)-$waybillNo',
      elements: [
        setup,
        const KoiLabelBoxElement(
          x: 10,
          y: 10,
          width: 620,
          height: 380,
          thickness: 4,
        ),

        const KoiLabelBoxElement(x: 10, y: 10, width: 620, height: 100),
        KoiPositionedTextElement(
          x: 30,
          y: 25,
          text: '到站: $receiverCity',
          fontSize: 56,
          bold: true,
        ),
        const KoiLabelReverseElement(x: 10, y: 10, width: 620, height: 100),

        KoiPositionedTextElement(
          x: 30,
          y: 125,
          text: '司机: $driver',
          fontSize: 32,
        ),
        KoiPositionedTextElement(
          x: 350,
          y: 125,
          text: '区位: $location',
          fontSize: 32,
          bold: true,
        ),

        const KoiLabelLineElement(x: 10, y: 175, width: 620, height: 3),

        KoiPositionedBarcodeElement(x: 50, y: 190, data: waybillNo, height: 90),
        KoiPositionedTextElement(
          x: 180,
          y: 290,
          text: waybillNo,
          fontSize: 32,
          bold: true,
        ),

        const KoiLabelLineElement(x: 10, y: 330, width: 620, height: 3),
        KoiPositionedTextElement(
          x: 30,
          y: 342,
          text: '总包数: $totalPackages 件',
          fontSize: 36,
          bold: true,
        ),

        const KoiLabelPrintElement(),
      ],
    );
  }

  /// 样式 4: 左右双栏分块标签 (寄件信息/收件信息/编码分栏)
  KoiLabelDocument _buildStyle4(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    final waybillNo = data['waybillNo']?.toString() ?? 'N/A';
    final senderName = data['senderName']?.toString() ?? '寄件人';
    final receiverName = data['receiverName']?.toString() ?? '收件人';
    final receiverCity = data['receiverCity']?.toString() ?? '收件市';
    final address = data['address']?.toString() ?? '';

    const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

    return KoiLabelDocument(
      name: 'TMS双栏标签(Style4)-$waybillNo',
      elements: [
        setup,
        const KoiLabelBoxElement(
          x: 10,
          y: 10,
          width: 620,
          height: 380,
          thickness: 3,
        ),
        const KoiLabelLineElement(x: 320, y: 10, width: 3, height: 380),

        const KoiPositionedTextElement(
          x: 25,
          y: 25,
          text: '[寄件信息]',
          fontSize: 28,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 25,
          y: 65,
          text: '寄件: $senderName',
          fontSize: 26,
        ),

        const KoiLabelLineElement(x: 10, y: 110, width: 310, height: 2),

        const KoiPositionedTextElement(
          x: 25,
          y: 125,
          text: '[收件信息]',
          fontSize: 28,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 25,
          y: 165,
          text: '收件: $receiverName',
          fontSize: 26,
        ),
        KoiPositionedTextElement(
          x: 25,
          y: 205,
          text: '城市: $receiverCity',
          fontSize: 32,
          bold: true,
        ),
        KoiLabelBlockTextElement(
          x: 25,
          y: 250,
          width: 280,
          height: 120,
          text: '地址: $address',
        ),

        KoiPositionedQrCodeElement(x: 380, y: 30, data: waybillNo),
        const KoiLabelLineElement(x: 320, y: 210, width: 310, height: 2),
        KoiPositionedBarcodeElement(
          x: 335,
          y: 235,
          data: waybillNo,
          height: 80,
        ),
        KoiPositionedTextElement(
          x: 340,
          y: 330,
          text: waybillNo,
          bold: true,
        ),

        const KoiLabelPrintElement(),
      ],
    );
  }

  /// 样式 5: 货品清单明细标签 (展示货品明细列表与总金额)
  KoiLabelDocument _buildStyle5(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    final waybillNo = data['waybillNo']?.toString() ?? 'N/A';
    final receiverCity = data['receiverCity']?.toString() ?? '收件市';
    final orderNo = data['orderNo']?.toString() ?? '';
    final amount = data['amount']?.toString() ?? '0.00';
    final items = (data['items'] as List?) ?? [];

    const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

    final itemElements = <KoiLabelElement>[];
    var startY = 135;
    for (var i = 0; i < items.length && i < 3; i++) {
      final item = items[i] as Map<String, dynamic>;
      final name = item['name']?.toString() ?? '';
      final count = item['count']?.toString() ?? '0';
      final weight = item['weight']?.toString() ?? '0';
      itemElements.add(
        KoiPositionedTextElement(
          x: 25,
          y: startY,
          text: '${i + 1}. $name x$count (${weight}kg)',
          fontSize: 26,
        ),
      );
      startY += 35;
    }

    return KoiLabelDocument(
      name: 'TMS清单标签(Style5)-$waybillNo',
      elements: [
        setup,
        const KoiLabelBoxElement(
          x: 10,
          y: 10,
          width: 620,
          height: 380,
          thickness: 3,
        ),
        const KoiPositionedTextElement(
          x: 25,
          y: 20,
          text: '【货品交接明细单】',
          fontSize: 32,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 380,
          y: 25,
          text: '订单: $orderNo',
        ),
        const KoiLabelLineElement(x: 10, y: 65, width: 620, height: 3),

        KoiPositionedTextElement(
          x: 25,
          y: 80,
          text: '到站: $receiverCity',
          fontSize: 36,
          bold: true,
        ),
        KoiPositionedTextElement(
          x: 380,
          y: 80,
          text: '金额: ¥$amount',
          fontSize: 32,
          bold: true,
        ),
        const KoiLabelLineElement(x: 10, y: 125, width: 620, height: 2),

        ...itemElements,

        const KoiLabelLineElement(x: 10, y: 255, width: 620, height: 3),
        KoiPositionedBarcodeElement(x: 80, y: 270, data: waybillNo, height: 70),
        KoiPositionedTextElement(
          x: 200,
          y: 345,
          text: waybillNo,
          fontSize: 28,
          bold: true,
        ),

        const KoiLabelPrintElement(),
      ],
    );
  }

  /// 样式 6: 极速大字大码标签 (适合中转站快速分拣与扫描)
  KoiLabelDocument _buildStyle6(
    Map<String, dynamic> data,
    KoiPrintConfig config,
  ) {
    final waybillNo = data['waybillNo']?.toString() ?? 'N/A';
    final receiverCity = data['receiverCity']?.toString() ?? '收件市';
    final code = data['code']?.toString() ?? '0000';
    final routeNo = data['routeNo']?.toString() ?? '';

    const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

    return KoiLabelDocument(
      name: 'TMS极速标签(Style6)-$waybillNo',
      elements: [
        setup,
        const KoiLabelBoxElement(
          x: 10,
          y: 10,
          width: 620,
          height: 380,
          thickness: 5,
        ),

        KoiPositionedTextElement(
          x: 30,
          y: 20,
          text: receiverCity,
          fontSize: 80,
          bold: true,
        ),

        const KoiLabelBoxElement(
          x: 360,
          y: 20,
          width: 250,
          height: 90,
          thickness: 4,
        ),
        const KoiPositionedTextElement(
          x: 375,
          y: 30,
          text: '分拣码:',
        ),
        KoiPositionedTextElement(
          x: 375,
          y: 55,
          text: code,
          fontSize: 50,
          bold: true,
        ),

        const KoiLabelLineElement(x: 10, y: 125, width: 620, height: 4),
        KoiPositionedTextElement(
          x: 30,
          y: 140,
          text: '线路: $routeNo',
          fontSize: 36,
          bold: true,
        ),

        KoiPositionedBarcodeElement(
          x: 40,
          y: 195,
          data: waybillNo,
          height: 110,
        ),
        KoiPositionedTextElement(
          x: 160,
          y: 315,
          text: waybillNo,
          fontSize: 36,
          bold: true,
        ),

        const KoiLabelPrintElement(),
      ],
    );
  }
}
