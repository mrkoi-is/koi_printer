import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/template/ticket/koi_sender_ticket_template.dart';

void main() {
  test('Generate JSON template', () {
    final outputDirectory = Directory.systemTemp.createTempSync(
      'koi-printer-json-test-',
    );
    addTearDown(() => outputDirectory.deleteSync(recursive: true));

    final d = {
      'fromNodeInfo': '{{fromNodeInfo}}',
      'toNodeInfo': '{{toNodeInfo}}',
      'operatorId': '{{operatorId}}',
      'operatorName': '{{operatorName}}',
      'ticketSn': '{{ticketSn}}',
      'sequnceId': '{{sequnceId}}',
      'startDate': '{{startDate}}',
      'recieverName': '{{recieverName}}',
      'recieverPhone': '{{recieverPhone}}',
      'pickMethod': '{{pickMethod}}',
      'senderInfo': '{{senderInfo}}',
      'senderPhone': '{{senderPhone}}',
      'weight': '{{weight}}',
      'volume': '{{volume}}',
      'cargoInfo': '{{cargoInfo}}',
      'cargoCount': '{{cargoCount}}',
      'nodeRoleInfo': '{{nodeRoleInfo}}',
      'amount': '{{amount}}',
      'method': '{{method}}',
      'orderNo': '{{orderNo}}',
      'remark': '{{remark}}',
      'waybillNo': '{{waybillNo}}',
    };

    const tpl = KoiSenderTicketTemplate();
    final docs = tpl.build(d, const KoiPrintConfig());
    final doc = docs.first;

    final jsonStr = (doc as KoiPrintDocument).toJsonString();
    final output = File(
      '${outputDirectory.path}/sender_ticket_template.json',
    )..writeAsStringSync(jsonStr);
    expect(output.readAsStringSync(), jsonStr);
  });
}
