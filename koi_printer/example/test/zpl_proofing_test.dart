import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/print_target.dart';
import 'package:koi_printer_example/src/screens/koi_remote_receiver_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ZPL proofing sends the TMS template from WebSocket to TCP once', () async {
    const timeout = Duration(seconds: 10);
    final printer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final printerClients = <Socket>[];
    final printed = <int>[];
    final drained = Completer<void>();
    final printerListener = printer.listen((client) {
      printerClients.add(client);
      client.listen(
        printed.addAll,
        onDone: () {
          if (!drained.isCompleted) drained.complete();
        },
      );
    });
    addTearDown(() async {
      for (final client in printerClients) {
        client.destroy();
      }
      await printerListener.cancel();
      await printer.close();
    });

    SharedPreferences.setMockInitialValues({});
    final storage = KoiPrinterStorage(await SharedPreferences.getInstance());
    final config = KoiNetworkConnectionConfig(
      deviceName: 'Loopback ZPL',
      host: printer.address.address,
      port: printer.port,
    );
    expect(
      await storage.saveLabelPrinter(
        KoiDeviceInfo(
          name: config.deviceName,
          config: config,
          profileId: exampleZplProfileId,
        ),
      ),
      isTrue,
    );
    final profiles = KoiPrinterProfileDb();
    await profiles.loadFromAsset();
    final manager = KoiPrinterManager(storage: storage, profileDb: profiles);
    addTearDown(() async {
      await manager.close();
      manager.dispose();
    });
    await manager.connectAll();
    expect(manager.labelProfile?.id, exampleZplProfileId);
    expect(
      createReceiverController(
        manager,
        label: true,
        protocol: KoiCommandProtocol.tspl,
      ),
      isNull,
    );

    final controller = createReceiverController(
      manager,
      label: true,
      protocol: KoiCommandProtocol.zpl,
    );
    expect(controller, isNotNull);
    final receiver = KoiRemotePrintServer(controller!);
    final addresses = await receiver.start();
    addTearDown(receiver.close);
    final port = Uri.parse(addresses.first).port;
    final ws = await WebSocket.connect('ws://127.0.0.1:$port');
    addTearDown(ws.close);
    final responses = StreamIterator(ws);
    addTearDown(responses.cancel);

    final manifest = KoiTemplateManifest.fromJsonString(
      await File(
        '../../koi_printer_editor/assets/templates/tms_label_chuansuxing.json',
      ).readAsString(),
    );
    Future<List<Map<String, dynamic>>> send(
      String id, {
      String protocol = 'zpl',
      KoiTemplateManifest? template,
    }) async {
      ws.add(
        jsonEncode({
          'protocolVersion': 1,
          'requestId': id,
          'type': 'print',
          'manifest': (template ?? manifest).toJson(),
          'options': {'protocol': protocol, 'copies': 1},
        }),
      );
      final replies = <Map<String, dynamic>>[];
      while (await responses.moveNext().timeout(timeout)) {
        final reply =
            jsonDecode(responses.current as String) as Map<String, dynamic>;
        expect(reply['requestId'], id);
        replies.add(reply);
        if (reply['status'] != 'accepted') return replies;
      }
      throw StateError('WebSocket closed without a terminal reply');
    }

    final mismatch = await send('wrong-protocol', protocol: 'tspl');
    expect(mismatch.map((reply) => reply['status']), ['accepted', 'failed']);
    expect(mismatch.last['bytesSent'], 0);
    expect(mismatch.last['error'], contains('协议'));

    final valid = await send('zpl-proof');
    expect(
      valid.map((reply) => reply['status']),
      ['accepted', 'transferred'],
      reason: valid.last['error']?.toString(),
    );
    final duplicate = await send('zpl-proof');
    expect(duplicate.single, valid.last);

    final label = manifest.document as KoiLabelDocument;
    final invalid = await send(
      'invalid-element',
      template: manifest.copyWith(
        document: label.copyWith(
          elements: [...label.elements, const KoiLabelBeepElement()],
        ),
        elementIds: [],
      ),
    );
    expect(invalid.map((reply) => reply['status']), ['accepted', 'failed']);
    expect(invalid.last['bytesSent'], 0);
    final diagnostics = (invalid.last['diagnostics'] as List)
        .cast<Map<String, dynamic>>();
    expect(
      diagnostics.map((entry) => entry['path']),
      contains(contains('elements')),
    );

    await manager.close();
    await drained.future.timeout(timeout);
    expect(printed.length, valid.last['bytesSent']);
    final zpl = ascii.decode(printed);
    expect(zpl, startsWith('^XA'));
    expect(zpl.trimRight(), endsWith('^XZ'));
    expect('^XA'.allMatches(zpl), hasLength(1));
    expect(zpl, contains('^PW592'));
    expect(zpl, contains('^LL360'));
    expect(zpl, contains('^BCN,60'));
    expect(zpl, contains('CSX20260504002'));

    final heading = RegExp(
      r'\^FO120,8\s*\^GFA,(\d+),(\d+),(\d+),([0-9A-Fa-f\r\n]+)\^FS',
    ).firstMatch(zpl);
    expect(heading, isNotNull);
    final byteCount = int.parse(heading![1]!);
    final rowBytes = int.parse(heading[3]!);
    final pixels = heading[4]!.replaceAll(RegExp(r'\s'), '');
    expect(heading[2], heading[1]);
    expect(byteCount % rowBytes, 0);
    expect(8 + byteCount ~/ rowBytes, lessThanOrEqualTo(70));
    expect(pixels.length, byteCount * 2);
    expect(pixels, contains(RegExp('[1-9A-Fa-f]')));
    expect(pixels, contains('00'));
  });
}
