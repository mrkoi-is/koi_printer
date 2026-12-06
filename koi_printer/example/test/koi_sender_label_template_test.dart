import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/template/label/koi_sender_label_template.dart';

void main() {
  group('KoiSenderLabelTemplate', () {
    const template = KoiSenderLabelTemplate();
    final mockData = <String, dynamic>{
      'waybillNo': 'YT1234567890987',
      'senderName': '李清照',
      'senderCity': '杭州市',
      'receiverName': '苏轼',
      'receiverCity': '眉山市',
      'address': '四川省眉山市东坡区三苏祠',
      'routeNo': 'BJ-SH-001',
      'driver': '张三丰',
      'totalPackages': 156,
      'code': '8872',
      'location': 'A区-03架',
      'orderNo': 'PO202602260001',
      'amount': '128.50',
      'items': [
        {'name': '物品A', 'count': 2, 'weight': 1.0},
      ],
    };

    for (final style in KoiLabelStyle.values) {
      test('renders ${style.name} as a complete TSPL label', () {
        final config = KoiPrintConfig(labelStyle: style);
        final doc = template.build(mockData, config).single;
        final output = const KoiTsplRenderer().render(doc);
        expect(output.isValid, isTrue, reason: output.diagnostics.join('\n'));
        final text = String.fromCharCodes(output.expand((chunk) => chunk));
        expect(text, contains('SIZE 80 mm, 50 mm'));
        expect(text, contains('BARCODE '));
        expect(text, contains(mockData['waybillNo']));
        expect(text.trim(), endsWith('PRINT 1'));
      });
    }

    test('builds style 1 document', () {
      const config = KoiPrintConfig();
      final docs = template.build(mockData, config);
      expect(docs, hasLength(1));
      expect(docs.single.name, contains('Style1'));
    });

    test('builds style 2 document', () {
      const config = KoiPrintConfig(labelStyle: KoiLabelStyle.style2);
      final docs = template.build(mockData, config);
      expect(docs, hasLength(1));
      expect(docs.single.name, contains('Style2'));
    });

    test('uses a bounded block for the style 2 address', () {
      const config = KoiPrintConfig(labelStyle: KoiLabelStyle.style2);
      final document = template.build(mockData, config).single;
      final address = document.elements
          .whereType<KoiLabelBlockTextElement>()
          .singleWhere((element) => element.x == 230 && element.y == 180);

      expect(address.text, '地址: 四川省眉山市东坡区三苏祠');
      expect(address.width, 380);
      expect(address.height, 55);
      expect(address.y + address.height, lessThanOrEqualTo(240));
    });

    test('keeps the style 3 reverse command after the header content', () {
      const config = KoiPrintConfig(labelStyle: KoiLabelStyle.style3);
      final elements = template.build(mockData, config).single.elements;
      final headerIndex = elements.indexWhere(
        (element) =>
            element is KoiPositionedTextElement &&
            element.text.startsWith('到站:'),
      );
      final reverseIndex = elements.indexWhere(
        (element) => element is KoiLabelReverseElement,
      );

      expect(headerIndex, greaterThanOrEqualTo(0));
      expect(reverseIndex, greaterThan(headerIndex));
    });

    test('builds style 3 document', () {
      const config = KoiPrintConfig(labelStyle: KoiLabelStyle.style3);
      final docs = template.build(mockData, config);
      expect(docs, hasLength(1));
      expect(docs.single.name, contains('Style3'));
    });

    test('builds style 4 document', () {
      const config = KoiPrintConfig(labelStyle: KoiLabelStyle.style4);
      final docs = template.build(mockData, config);
      expect(docs, hasLength(1));
      expect(docs.single.name, contains('Style4'));
    });

    test('builds style 5 document', () {
      const config = KoiPrintConfig(labelStyle: KoiLabelStyle.style5);
      final docs = template.build(mockData, config);
      expect(docs, hasLength(1));
      expect(docs.single.name, contains('Style5'));
    });

    test('builds style 6 document', () {
      const config = KoiPrintConfig(labelStyle: KoiLabelStyle.style6);
      final docs = template.build(mockData, config);
      expect(docs, hasLength(1));
      expect(docs.single.name, contains('Style6'));
    });
  });
}
