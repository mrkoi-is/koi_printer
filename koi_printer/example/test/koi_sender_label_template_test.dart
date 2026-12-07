import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/template/label/koi_sender_label_template.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

      test('renders ${style.name} as a complete ZPL logistics label', () async {
        final data = {
          ...mockData,
          'items': List.generate(
            4,
            (index) => {'name': '货品$index', 'count': index, 'weight': 1.0},
          ),
        };
        final doc = template
            .build(data, KoiPrintConfig(labelStyle: style))
            .single;
        final prepared = await koiPrepareZplLabel(doc);
        final output = const KoiZplRenderer().render(prepared);
        expect(output.isValid, isTrue, reason: output.diagnostics.join('\n'));
        final zpl = String.fromCharCodes(output.expand((chunk) => chunk));
        expect(RegExp(r'\^XA').allMatches(zpl), hasLength(1));
        expect(RegExp(r'\^XZ').allMatches(zpl), hasLength(1));
        expect(zpl, allOf(contains('^PW640'), contains('^LL400')));
        expect(zpl, allOf(contains('^GFA'), contains('^BC')));
        expect(zpl, contains('YT1234567890987'));
        switch (style) {
          case KoiLabelStyle.style2:
            expect(zpl, contains('^BQ'));
            expect(RegExp('YT1234567890987').allMatches(zpl), hasLength(2));
            expect(zpl, contains('^FO230,180^GFA'));
          case KoiLabelStyle.style3:
            final reverse = zpl.indexOf('^FR');
            expect(reverse, greaterThan(zpl.indexOf('^GFA')));
            expect(reverse, lessThan(zpl.indexOf('^BC')));
          case KoiLabelStyle.style4:
            expect(zpl, allOf(contains('^BQ'), contains('^BY1')));
          case KoiLabelStyle.style5:
            for (final y in [135, 170, 205]) {
              expect(zpl, contains('^FO25,$y^GFA'));
            }
            expect(zpl, isNot(contains('^FO25,240^GFA')));
          case KoiLabelStyle.style6:
            expect(zpl, contains('^BCN,110'));
          case KoiLabelStyle.style1:
            expect(zpl, contains('^FO110,280^GFA'));
        }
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
