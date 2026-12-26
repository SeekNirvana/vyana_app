import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/ring/ring_kind.dart';
import 'package:vyana_sdk/vyana_sdk.dart' hide RingKind;
import 'package:vyana_sdk/vyana_sdk.dart' as sdk show RingKind;

import 'support/temp_folder.dart';

/// v1.2.0: a saved PRANA is reconnected by its address first. The direct
/// connect used to fail every time, so every reconnect paid for a scan.
const _address = '08:00:00:00:01:5A';

class _FakeRing extends RingRepository {
  _FakeRing({this.answersDirectly = false, this.answersScan = false});

  final bool answersDirectly;
  final bool answersScan;
  bool connected = false;
  bool unpairs = true;
  int state = BluetoothState.on;
  final log = <String>[];

  /// What happens while the ring is busy with each of these.
  Future<void> Function()? duringCheck;
  Future<void> Function()? duringScan;
  Future<void> Function()? duringConnect;
  Future<void> Function()? duringUnpair;

  @override
  Future<void> initialize(
    void Function(dynamic event) onEvent, {
    SavedPranaRing? savedRing,
  }) async =>
      log.add('start ${savedRing?.kind.id}');
  @override
  Future<bool> isConnected() async => connected;
  @override
  Future<int?> bluetoothState() async => state;
  @override
  Future<DeviceBasicSnapshot?> probeConnectedBasicInfo() async {
    await duringCheck?.call();
    return null;
  }

  @override
  Future<bool> disconnect() async {
    connected = false;
    return true;
  }

  @override
  Future<RingUnpairResult> unpair() async {
    log.add('unpair');
    connected = false;
    await duringUnpair?.call();
    return RingUnpairResult(unpaired: unpairs);
  }

  @override
  Future<String?> connectedRingMac() async => null;
  @override
  Future<void> adopt(SavedPranaRing ring) async {}
  @override
  Future<bool> reconnect(SavedPranaRing ring) async {
    log.add('reconnect ${ring.deviceIdentifier}');
    return connected = answersDirectly;
  }

  @override
  Future<ScanAccess> ensureScanAccess() async =>
      const ScanAccess.granted();
  @override
  Future<List<dynamic>> scanDevices({int seconds = 6}) async {
    log.add('scan');
    await duringScan?.call();
    return [
      if (answersScan) {'name': 'PRANA', 'macAddress': _address},
    ];
  }

  @override
  Future<bool> connect(dynamic device) async {
    log.add('connect');
    await duringConnect?.call();
    return connected = answersScan;
  }

  @override
  Future<RingSyncResult> sync({bool includeSleep = true}) async {
    log.add('sync');
    return RingSyncResult(
      basicInfo: null,
      features: null,
      history: RingHistory.empty(),
      vitals: RingVitals.empty(),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  runInTempFolder();

  Future<RingController> launch(_FakeRing repo, RingKind kind) async {
    SharedPreferences.setMockInitialValues({});
    await PranaRingStore.save(
      SavedPranaRing.fromDevice(
        const {
          'name': 'My ring',
          'macAddress': _address,
          'deviceIdentifier': _address,
        },
        kind: kind,
      ),
    );
    final controller = RingController(repository: repo);
    addTearDown(controller.dispose);
    await controller.initialize();
    // Joins the reconnect that starting begins, however long it takes.
    await controller.reconnectSavedRing();
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return controller;
  }

  test('a saved PRANA in reach needs no scan', () async {
    final repo = _FakeRing(answersDirectly: true);
    final c = await launch(repo, RingKind.prana);
    expect(repo.log, ['start prana', 'reconnect $_address', 'sync']);
    expect(c.isConnected, isTrue);
    expect(c.pairedRing!.name, 'My ring');
  });

  test('a PRANA that does not answer directly is still looked for', () async {
    final repo = _FakeRing(answersScan: true);
    final c = await launch(repo, RingKind.prana);
    expect(repo.log, [
      'start prana',
      'reconnect $_address',
      'scan',
      'connect',
      'sync',
    ]);
    expect(c.isConnected, isTrue);
  });

  test('a PRANA out of reach leaves the app saying so', () async {
    final repo = _FakeRing();
    final c = await launch(repo, RingKind.prana);
    expect(repo.log, ['start prana', 'reconnect $_address', 'scan']);
    expect(c.isConnected, isFalse);
  });

  test('a PRANA unpaired during the check is not called again', () async {
    final repo = _FakeRing();
    final c = await launch(repo, RingKind.prana);
    repo.log.clear();
    repo.duringCheck = () async {
      repo.duringCheck = null;
      await c.unpairCurrentRing();
    };
    expect(await c.reconnectSavedRing(force: true), isFalse);
    expect(repo.log, ['unpair']);
    expect(c.pairedRing, isNull);
  });

  test('a PRANA unpaired during the scan is not paired again', () async {
    final repo = _FakeRing(answersScan: true);
    final c = await launch(repo, RingKind.prana);
    await c.disconnect();
    repo.log.clear();
    repo.duringScan = () async {
      repo.duringScan = null;
      await c.unpairCurrentRing();
    };
    expect(await c.reconnectSavedRing(force: true), isFalse);
    expect(repo.log, ['reconnect $_address', 'scan', 'unpair']);
    expect(c.pairedRing, isNull);
    expect(c.isConnected, isFalse);
  });

  test('a PRANA unpaired while it connects is let go of', () async {
    final repo = _FakeRing(answersScan: true);
    final c = await launch(repo, RingKind.prana);
    await c.disconnect();
    repo.log.clear();
    repo.duringConnect = () async {
      repo.duringConnect = null;
      await c.unpairCurrentRing();
    };
    expect(await c.reconnectSavedRing(force: true), isFalse);
    expect(repo.log, ['reconnect $_address', 'scan', 'connect', 'unpair']);
    expect(repo.connected, isFalse);
    expect(c.pairedRing, isNull);
    // The next ring pairs as usual.
    expect(
      await c.connect(const {'name': 'PRANA', 'macAddress': _address}),
      isTrue,
    );
    expect(c.pairedRing, isNotNull);
  });

  // Unpairing ends the connection first, and the poll looks every 2 seconds.
  for (final kind in RingKind.values) {
    test('a ${kind.name} is not called back while it is unpaired', () async {
      final repo = _FakeRing(answersDirectly: true);
      final c = await launch(repo, kind);
      expect(c.isConnected, isTrue);
      repo.log.clear();
      bool? calledBack;
      repo.duringUnpair = () async {
        await c.disconnect();
        calledBack = await c.reconnectSavedRing(force: true);
      };
      expect((await c.unpairCurrentRing()).unpaired, isTrue);
      expect(calledBack, isFalse);
      expect(repo.log, ['unpair']);
      expect(c.pairedRing, isNull);
    });
  }

  test('a ring that could not be unpaired is reconnected again', () async {
    final repo = _FakeRing(answersDirectly: true)..unpairs = false;
    final c = await launch(repo, RingKind.svara);
    expect((await c.unpairCurrentRing()).unpaired, isFalse);
    await c.disconnect();
    repo.log.clear();
    expect(await c.reconnectSavedRing(force: true), isTrue);
    expect(repo.log.first, 'reconnect $_address');
  });

  test('a SVARA is left to its own SDK, which does the looking', () async {
    final repo = _FakeRing();
    final c = await launch(repo, RingKind.svara);
    expect(repo.log, ['start svara', 'reconnect $_address']);
    expect(c.isConnected, isFalse);
  });

  test('a SVARA that is away is not looked for without a pause', () async {
    final repo = _FakeRing();
    await launch(repo, RingKind.svara);
    int tries() => repo.log.where((e) => e.startsWith('reconnect')).length;
    // Two polls later, both of which said that Bluetooth is on.
    await Future<void>.delayed(const Duration(milliseconds: 4500));
    expect(tries(), 1);
    // Bluetooth going off and on again is a reason to try at once.
    repo.state = BluetoothState.off;
    await Future<void>.delayed(const Duration(seconds: 2));
    repo.state = BluetoothState.on;
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(tries(), 2);
  });

  test('a SVARA keeps the name it has in the app', () async {
    final repo = _FakeRing(answersDirectly: true);
    final c = await launch(repo, RingKind.svara);
    final saved = c.pairedRing!;
    expect(saved.kind, RingKind.svara);
    final again = SavedPranaRing.fromDevice(
      DiscoveredRing.fromMap(sdk.RingKind.svara, const {
        'name': 'JY Ring',
        'macAddress': _address,
        'deviceIdentifier': _address,
        'rssiValue': -60,
      }),
      previous: saved,
    );
    expect(again.kind, RingKind.svara);
    expect(again.name, 'My ring');
    await c.renameRing('Night ring');
    expect(c.pairedRing!.name, 'Night ring');
  });
}
