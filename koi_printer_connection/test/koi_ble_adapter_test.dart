import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_ble_transport.dart';
import 'package:universal_ble/universal_ble.dart';

void main() {
  late FakeBleTransport transport;
  late KoiBleAdapter adapter;

  setUp(() {
    transport = FakeBleTransport();
    adapter = KoiBleAdapter(transport: transport);
  });

  tearDown(() async {
    await adapter.dispose();
    await transport.dispose();
  });

  test('requires a typed BLE configuration', () async {
    await expectLater(
      adapter.connect(
        const KoiNetworkConnectionConfig(
          deviceName: 'printer',
          host: '192.168.1.20',
        ),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.invalidConfiguration,
        ),
      ),
    );
  });

  test(
    'exposes connection state and rejects operations before connect',
    () async {
      final defaultAdapter = KoiBleAdapter();
      addTearDown(defaultAdapter.dispose);

      expect(adapter.state, KoiConnectionState.disconnected);
      expect(adapter.stateStream, isA<Stream<KoiConnectionState>>());
      expect(
        adapter.hardwareStateStream,
        isA<Stream<KoiPrinterHardwareState>>(),
      );
      expect(adapter.policy, isA<KoiConnectionPolicy>());
      expect(adapter.connectionType, KoiConnectionType.ble);
      expect(adapter.config, isNull);
      expect(adapter.isReady, isFalse);
      expect(defaultAdapter.connectionType, KoiConnectionType.ble);

      await expectLater(
        adapter.sendChunks(const []),
        throwsA(
          isA<KoiConnectionException>().having(
            (error) => error.code,
            'code',
            KoiConnectionErrorCode.disconnected,
          ),
        ),
      );
    },
  );

  test('treats MTU negotiation as best effort', () async {
    transport.mtuError = StateError('MTU unsupported');

    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );

    expect(adapter.isReady, isTrue);
  });

  test('subscribes notifications before the first write', () async {
    transport.onWrite = (bytes) =>
        transport.values.add(Uint8List.fromList([0x00]));
    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );

    final response = (await adapter.sendAndReceive(
      [0x10],
      timeout: const Duration(milliseconds: 100),
    )).rawBytes;

    expect(response, [0x00]);
    expect(transport.events, [
      'connect',
      'mtu',
      'discover',
      'subscribe',
      'write',
    ]);
  });

  test('supports separate write and notify characteristics', () async {
    transport.services = [
      BleService(
        'FF00',
        [
          BleCharacteristic(
            'FF01',
            [CharacteristicProperty.write],
            const [],
          ),
          BleCharacteristic(
            'FF02',
            [CharacteristicProperty.notify],
            const [],
          ),
        ],
      ),
    ];
    await adapter.connect(
      const KoiBleConnectionConfig(
        deviceName: 'BLE',
        deviceId: 'ble-1',
        serviceUuid: 'ff00',
        writeCharacteristicUuid: 'ff01',
        notifyCharacteristicUuid: 'ff02',
      ),
    );

    transport.onWrite = (bytes) =>
        transport.values.add(Uint8List.fromList([7]));
    expect(
      (await adapter.sendAndReceive([1])).rawBytes,
      [7],
    );
    expect(
      transport.lastWriteCharacteristic,
      '0000ff01-0000-1000-8000-00805f9b34fb',
    );
    expect(
      transport.lastNotifyCharacteristic,
      '0000ff02-0000-1000-8000-00805f9b34fb',
    );
  });

  test('skips standard system UUIDs in short form', () async {
    transport.services = [
      BleService(
        '1800',
        [
          BleCharacteristic(
            '2A00',
            [CharacteristicProperty.write],
            const [],
          ),
        ],
      ),
      BleService(
        'FF00',
        [
          BleCharacteristic(
            'FF01',
            [CharacteristicProperty.write],
            const [],
          ),
        ],
      ),
    ];

    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );
    await adapter.sendChunks([
      [1, 2, 3],
    ]);

    expect(
      transport.lastWriteCharacteristic,
      '0000ff01-0000-1000-8000-00805f9b34fb',
    );
    expect(adapter.isSystemUuid('1800'), isTrue);
    expect(adapter.isSystemUuid('2a00'), isTrue);
    expect(adapter.isSystemUuid('ff01'), isFalse);
  });

  test('fragments writes using the negotiated MTU', () async {
    transport
      ..negotiatedMtu = 23
      ..services = [
        BleService(
          'FF00',
          [
            BleCharacteristic(
              'FF01',
              [CharacteristicProperty.write],
              const [],
            ),
          ],
        ),
      ];
    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );
    await adapter.sendChunks([
      List<int>.generate(45, (index) => index),
    ]);

    expect(transport.writes.map((value) => value.length), [20, 20, 5]);
  });

  test(
    'uses the read fallback when a printer has no notify characteristic',
    () async {
      transport
        ..services = [
          BleService(
            'FF00',
            [
              BleCharacteristic(
                'FF01',
                [CharacteristicProperty.write],
                const [],
              ),
              BleCharacteristic(
                'FF02',
                [CharacteristicProperty.read],
                const [],
              ),
            ],
          ),
        ]
        ..readResult = Uint8List.fromList([0x04]);

      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
      );

      expect(
        (await adapter.sendAndReceive(
          [1],
          framing: KoiReplyFraming.fixedLength(1),
        )).rawBytes,
        [0x04],
      );
      expect(transport.lastReadCharacteristic, contains('ff02'));
      await expectLater(
        adapter.sendAndReceive([0x1d, 0x28, 0x43, 3, 0, 0, 5, 0]),
        throwsA(
          isA<KoiConnectionException>().having(
            (error) => error.code,
            'code',
            KoiConnectionErrorCode.unsupported,
          ),
        ),
      );
      await adapter.sendChunks([
        [2],
        [3],
      ]);
      expect(transport.writes.map((value) => value.toList()), [
        [1],
        [2],
        [3],
      ]);
    },
  );

  test('classifies requested service and characteristic failures', () async {
    await expectLater(
      adapter.connect(
        const KoiBleConnectionConfig(
          deviceName: 'BLE',
          deviceId: 'ble-1',
          serviceUuid: 'ee00',
        ),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.serviceNotFound,
        ),
      ),
    );

    transport.services = [
      BleService(
        'FF00',
        [
          BleCharacteristic(
            'FF01',
            [CharacteristicProperty.notify],
            const [],
          ),
        ],
      ),
    ];
    await expectLater(
      adapter.connect(
        const KoiBleConnectionConfig(
          deviceName: 'BLE',
          deviceId: 'ble-1',
          serviceUuid: 'ff00',
          writeCharacteristicUuid: 'ff01',
        ),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.characteristicNotFound,
        ),
      ),
    );
  });

  test('supports write-without-response and a separate auto-selected '
      'notify characteristic', () async {
    transport.services = [
      BleService(
        'FF00',
        [
          BleCharacteristic(
            'FF01',
            [CharacteristicProperty.writeWithoutResponse],
            const [],
          ),
          BleCharacteristic(
            'FF02',
            [CharacteristicProperty.notify],
            const [],
          ),
        ],
      ),
    ];

    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );
    await adapter.sendChunks([
      [1],
    ]);

    expect(transport.lastWriteCharacteristic, contains('ff01'));
    expect(transport.lastNotifyCharacteristic, contains('ff02'));
  });

  test('rejects invalid UUIDs and maps transport failures', () async {
    await expectLater(
      adapter.connect(
        const KoiBleConnectionConfig(
          deviceName: 'BLE',
          deviceId: 'ble-1',
          serviceUuid: 'not a uuid',
        ),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.invalidConfiguration,
        ),
      ),
    );
  });

  test('classifies response timeout and publishes hardware state', () async {
    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );
    final states = <KoiPrinterHardwareState>[];
    final subscription = adapter.hardwareStateStream.listen(states.add);
    addTearDown(subscription.cancel);

    transport.onWrite = (bytes) =>
        transport.values.add(Uint8List.fromList([0x32]));
    expect(
      await adapter.queryHardwareState(),
      KoiPrinterHardwareState.outOfPaper,
    );
    await Future<void>.delayed(Duration.zero);
    expect(states, [KoiPrinterHardwareState.outOfPaper]);

    transport.onWrite = (_) => transport.values.add(Uint8List.fromList([0x1a]));
    expect(await adapter.queryHardwareState(), KoiPrinterHardwareState.error);

    transport.onWrite = null;
    await expectLater(
      adapter.sendAndReceive(
        [1],
        timeout: const Duration(milliseconds: 1),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.timeout,
        ),
      ),
    );
  });

  test('BLE does not publish ready for an invalid real-time status', () async {
    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );
    final states = <KoiPrinterHardwareState>[];
    final subscription = adapter.hardwareStateStream.listen(states.add);
    addTearDown(subscription.cancel);
    transport.onWrite = (_) => transport.values.add(Uint8List.fromList([0]));
    expect(await adapter.queryHardwareState(), KoiPrinterHardwareState.unknown);
    await Future<void>.delayed(Duration.zero);
    expect(states, [KoiPrinterHardwareState.unknown]);
  });

  test(
    'BLE assembles a fragmented ZPL printer status from notifications',
    () async {
      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'ZPL', deviceId: 'ble-1'),
      );
      const reply =
          '\x02PRINTER STATUS\r\nERRORS: 0 00000000 00000000\r\n'
          'WARNINGS: 1 00000000 00000002\x03';
      transport.onWrite = (_) {
        transport.values
          ..add(Uint8List.fromList(reply.substring(0, 20).codeUnits))
          ..add(Uint8List.fromList(reply.substring(20).codeUnits));
      };
      expect(
        (await adapter.sendAndReceive(
          '~HQES'.codeUnits,
          timeout: const Duration(milliseconds: 100),
        )).rawBytes,
        reply.codeUnits,
      );
    },
  );

  test('maps read and write failures to typed exceptions', () async {
    transport.services = [
      BleService(
        'FF00',
        [
          BleCharacteristic(
            'FF01',
            [CharacteristicProperty.write, CharacteristicProperty.read],
            const [],
          ),
        ],
      ),
    ];
    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );

    transport.readError = StateError('read failed');
    expect(
      await adapter.queryHardwareState(),
      KoiPrinterHardwareState.unknown,
    );
    transport.writeError = StateError('write failed');
    await expectLater(
      adapter.sendChunks([
        [1],
      ]),
      throwsA(isA<KoiConnectionException>()),
    );
  });

  test(
    'handles notification subscription failure and cleanup errors',
    () async {
      transport.subscribeError = StateError('subscribe failed');
      await expectLater(
        adapter.connect(
          const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
        ),
        throwsA(isA<KoiConnectionException>()),
      );
      expect(transport.disconnectedDeviceIds, contains('ble-1'));

      transport.subscribeError = null;
      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
      );
      transport.disconnectError = StateError('disconnect failed');
      await adapter.disconnect();
      expect(adapter.state, KoiConnectionState.disconnected);
    },
  );

  test('reconnects after an unexpected disconnect', () async {
    adapter = KoiBleAdapter(
      transport: transport,
      policy: const KoiConnectionPolicy(
        autoReconnectInterval: Duration.zero,
        maxRetries: 1,
        retryDelay: Duration.zero,
      ),
    );
    await adapter.connect(
      const KoiBleConnectionConfig(
        deviceName: 'BLE',
        deviceId: 'ble-1',
        autoReconnect: true,
      ),
    );

    transport.connectionStates.add(false);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(transport.connectCalls, 2);
    expect(adapter.isReady, isTrue);
  });

  test(
    'does not let a pending reconnect replace an explicit connection',
    () async {
      adapter = KoiBleAdapter(
        transport: transport,
        policy: const KoiConnectionPolicy(
          autoReconnectInterval: Duration(milliseconds: 40),
          maxRetries: 1,
          retryDelay: Duration.zero,
        ),
      );
      await adapter.connect(
        const KoiBleConnectionConfig(
          deviceName: 'Old BLE',
          deviceId: 'ble-old',
          autoReconnect: true,
        ),
      );

      transport.connectionStates.add(false);
      await Future<void>.delayed(Duration.zero);
      await adapter.connect(
        const KoiBleConnectionConfig(
          deviceName: 'New BLE',
          deviceId: 'ble-new',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(transport.connectCalls, 2);
      expect((adapter.config! as KoiBleConnectionConfig).deviceId, 'ble-new');
      expect(adapter.isReady, isTrue);
    },
  );

  test(
    'reports unsupported response reads without notify or read support',
    () async {
      transport.services = [
        BleService(
          'FF00',
          [
            BleCharacteristic(
              'FF01',
              [CharacteristicProperty.write],
              const [],
            ),
          ],
        ),
      ];
      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
      );

      await expectLater(
        adapter.sendAndReceive([1]),
        throwsA(
          isA<KoiConnectionException>().having(
            (error) => error.code,
            'code',
            KoiConnectionErrorCode.unsupported,
          ),
        ),
      );
      await expectLater(
        adapter.sendChunks(const [
          [1],
        ]),
        completes,
      );
    },
  );

  test(
    'BLE queries use typed syntax, explicit overrides and mandatory ACK',
    () async {
      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
      );
      final zpl = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl)
          .singleWhere((c) => c.id == '~HQ')
          .encodeRequest(['SN'], zplSyntax: KoiZplSyntax(controlPrefix: 47));
      transport.onWrite = (_) {
        transport.values
          ..add(Uint8List.fromList([2, 65]))
          ..add(Uint8List.fromList([66, 3]));
      };
      expect((await adapter.queryNative(zpl)).rawBytes, [2, 65, 66, 3]);
      expect(transport.writes.single, '/HQSN'.codeUnits);
      transport.onWrite = (_) => transport.values.add(Uint8List.fromList([42]));
      expect(
        (await adapter.queryNative(
          zpl,
          framing: KoiReplyFraming.fixedLength(1),
        )).rawBytes,
        [42],
      );
      final epson = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.escPos,
      );
      final keys = epson
          .singleWhere((c) => c.id == 'GS ( L <fn=64>')
          .encodeRequest([]);
      const block = [0x37, 0x72, 0x40, 65, 66, 0];
      transport.onWrite = (data) {
        if (data.first == 0x1d) transport.values.add(Uint8List.fromList(block));
      };
      expect(
        (await adapter.queryNative(
          keys,
          framing: KoiReplyFraming.fixedLength(1),
        )).rawBytes,
        block,
      );
      expect(transport.writes.last, [6]);
      final before = transport.writes.length;
      final mcr = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.cpcl)
          .singleWhere((c) => c.id == 'MCR');
      for (final query in [
        epson.singleWhere((c) => c.id == 'NAK').encodeRequest([]),
        epson.singleWhere((c) => c.id == 'ESC i').encodeRequest([]),
        mcr.encodeRequest([for (final field in mcr.arguments) field.example]),
      ]) {
        await expectLater(
          adapter.queryNative(query),
          throwsA(
            isA<KoiConnectionException>().having(
              (e) => e.code,
              'code',
              KoiConnectionErrorCode.invalidConfiguration,
            ),
          ),
        );
      }
      expect(transport.writes, hasLength(before));
    },
  );

  test(
    'BLE read fallback checks inferred and explicit frames before writing',
    () async {
      transport
        ..services = [
          BleService('FF00', [
            BleCharacteristic('FF01', [
              CharacteristicProperty.write,
              CharacteristicProperty.read,
            ], const []),
          ]),
        ]
        ..readResult = Uint8List.fromList([4]);
      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
      );
      final tspl = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl);
      final files = tspl.singleWhere((c) => c.id == 'FILES').encodeRequest([]);
      final status = tspl
          .singleWhere((c) => c.id == '<ESC>!?')
          .encodeRequest([]);
      for (final read in [
        () => adapter.queryNative(files),
        () => adapter.sendAndReceive(files.bytes),
        () => adapter.queryNative(
          status,
          framing: KoiReplyFraming.responseWindow(maxBytes: 8),
        ),
      ]) {
        await expectLater(
          read(),
          throwsA(
            isA<KoiConnectionException>().having(
              (e) => e.code,
              'code',
              KoiConnectionErrorCode.unsupported,
            ),
          ),
        );
      }
      expect(transport.writes, isEmpty);
      expect((await adapter.queryNative(status)).rawBytes, [4]);
      expect((await adapter.sendAndReceive(status.bytes)).rawBytes, [4]);
      expect(
        (await adapter.queryNative(
          files,
          framing: KoiReplyFraming.fixedLength(1),
        )).rawBytes,
        [4],
      );
    },
  );

  test('applies the requested timeout to the read fallback', () async {
    transport
      ..services = [
        BleService(
          'FF00',
          [
            BleCharacteristic(
              'FF01',
              [CharacteristicProperty.write, CharacteristicProperty.read],
              const [],
            ),
          ],
        ),
      ]
      ..readDelay = const Duration(milliseconds: 20);
    await adapter.connect(
      const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
    );

    await expectLater(
      adapter.sendAndReceive([1], timeout: const Duration(milliseconds: 1)),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.timeout,
        ),
      ),
    );
  });
}

class FakeBleTransport implements KoiBleTransport {
  final connectionStates = StreamController<bool>.broadcast();
  final values = StreamController<Uint8List>.broadcast();
  final scan = StreamController<BleDevice>.broadcast();
  final events = <String>[];
  final writes = <Uint8List>[];
  List<BleService> services = [
    BleService(
      'FF00',
      [
        BleCharacteristic(
          'FF01',
          [CharacteristicProperty.write, CharacteristicProperty.notify],
          const [],
        ),
      ],
    ),
  ];
  int negotiatedMtu = 512;
  int connectCalls = 0;
  final disconnectedDeviceIds = <String>[];
  Error? disconnectError;
  Error? discoverError;
  Error? mtuError;
  Error? readError;
  Duration? readDelay;
  Uint8List readResult = Uint8List(0);
  Error? subscribeError;
  Error? writeError;
  String? lastWriteCharacteristic;
  String? lastNotifyCharacteristic;
  String? lastReadCharacteristic;
  void Function(Uint8List bytes)? onWrite;

  @override
  Stream<BleDevice> get scanStream => scan.stream;

  @override
  Future<void> startScan({Duration? timeout}) async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<void> connect(String deviceId, {required Duration timeout}) async {
    events.add('connect');
    connectCalls++;
  }

  @override
  Future<void> disconnect(String deviceId) async {
    disconnectedDeviceIds.add(deviceId);
    if (disconnectError != null) throw disconnectError!;
  }

  @override
  Stream<bool> connectionStream(String deviceId) => connectionStates.stream;

  @override
  Future<List<BleService>> discoverServices(String deviceId) async {
    events.add('discover');
    if (discoverError != null) throw discoverError!;
    return services;
  }

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) async {
    events.add('subscribe');
    if (subscribeError != null) throw subscribeError!;
    lastNotifyCharacteristic = characteristicUuid;
  }

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicUuid,
  ) => values.stream;

  @override
  Future<Uint8List> read(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) async {
    lastReadCharacteristic = characteristicUuid;
    if (readDelay != null) await Future<void>.delayed(readDelay!);
    if (readError != null) throw readError!;
    return readResult;
  }

  @override
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withoutResponse,
  }) async {
    if (writeError != null) throw writeError!;
    events.add('write');
    writes.add(value);
    lastWriteCharacteristic = characteristicUuid;
    onWrite?.call(value);
  }

  @override
  Future<int> requestMtu(String deviceId, int expectedMtu) async {
    events.add('mtu');
    if (mtuError != null) throw mtuError!;
    return negotiatedMtu;
  }

  Future<void> dispose() async {
    await connectionStates.close();
    await values.close();
    await scan.close();
  }
}
