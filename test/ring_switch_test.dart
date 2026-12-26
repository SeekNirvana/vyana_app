import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/ring/ring_identity.dart';
import 'package:vyana/src/ring/ring_kind.dart';
import 'package:vyana/src/services/file_exchange_service.dart';
import 'package:vyana/src/theme/app_theme.dart';
import 'package:vyana_sdk/vyana_sdk.dart' show RingUnpairResult;

import 'support/temp_folder.dart';

/// v1.2.0: switching rings is all clean.
///
/// What is at stake is a history: cleared for the wrong ring it is gone, and
/// not cleared for another ring it is quietly wrong.
const _old = {
  'name': 'PRANA OLD',
  'macAddress': '08:00:00:00:01:5A',
  'deviceIdentifier': '08:00:00:00:01:5A',
};
const _new = {
  'name': 'PRANA NEW',
  'macAddress': '08:00:00:00:01:5B',
  'deviceIdentifier': '08:00:00:00:01:5B',
};

/// A ring at the end of a Bluetooth link that is not there. Notes what was
/// on the phone at the moment of each sync.
class _FakeRing extends RingRepository {
  _FakeRing(this.db);

  final VyanaDatabase db;
  bool connected = false;
  bool reachable = true;

  /// Does not answer the next monitoring request, and lets go of the link.
  bool deaf = false;
  String? mac;
  final log = <String>[];
  Future<void> Function()? duringSync;
  DeviceFeatureSnapshot? features;

  @override
  Future<void> initialize(
    void Function(dynamic event) onEvent, {
    SavedPranaRing? savedRing,
  }) async =>
      log.add('initialize');
  @override
  Future<bool> reconnect(SavedPranaRing ring) async => false;
  @override
  Future<void> adopt(SavedPranaRing ring) async {}
  @override
  Future<void> forget() async => log.add('forget');
  @override
  Future<bool> isConnected() async => connected;
  @override
  Future<int?> bluetoothState() async => null;
  @override
  Future<DeviceBasicSnapshot?> probeConnectedBasicInfo() async => null;
  @override
  Future<String?> connectedRingMac() async => mac;
  @override
  Future<bool> connect(dynamic device) async {
    if (reachable) connected = true;
    log.add('connect ${deviceLabel(device)} $connected');
    return connected;
  }

  @override
  Future<bool> disconnect() async {
    log.add('disconnect');
    connected = false;
    return true;
  }

  @override
  Future<HealthMonitoringApplyResult> setHealthMonitoring({
    required bool enabled,
    required int intervalMinutes,
  }) async {
    log.add('monitor $enabled every $intervalMinutes');
    final answers = !deaf;
    if (deaf) {
      // Gone as long as a ring takes to come back with its new name.
      deaf = false;
      connected = false;
      Timer(const Duration(milliseconds: 1500), () => connected = true);
    }
    return HealthMonitoringApplyResult(
      successful: answers,
      message: '',
      settings: HealthMonitoringSettings(
        enabled: enabled,
        intervalMinutes: intervalMinutes,
        ringAcknowledged: answers,
      ),
    );
  }

  @override
  Future<RingNameUpdateResult> renameConnectedRing(String name) async {
    log.add('name $name');
    return RingNameUpdateResult(successful: true, name: name, message: '');
  }

  @override
  Future<RingUnpairResult> unpair() async {
    connected = false;
    return const RingUnpairResult(unpaired: true);
  }

  @override
  Future<RingSyncResult> sync({bool includeSleep = true}) async {
    log.add('sync with ${await db.countEcgRecordings()} ECGs');
    await duringSync?.call();
    return RingSyncResult(
      basicInfo: null,
      features: features,
      history: RingHistory.empty(),
      vitals: RingVitals.empty(),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  runInTempFolder();
  late VyanaDatabase db;
  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = VyanaDatabase(NativeDatabase.memory());
    temp = await Directory.systemTemp.createTemp('vyana_switch');
    for (final channel in [
      'plugins.flutter.io/path_provider',
      'plugins.flutter.io/path_provider_macos',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              MethodChannel(channel), (_) async => temp.path);
    }
  });
  tearDown(() async {
    await db.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<void> addEcg(String id) => db.insertEcgRecording(
        id: id,
        capturedAt: DateTime(2026, 12, 1),
        durationMs: 30000,
        sampleRateHz: 250,
        sampleCount: 1,
        rawSamplesJson: '[1]',
        filteredSamplesJson: '[1]',
      );

  /// One of everything a ring records, and one of everything it does not.
  Future<void> fill() async {
    await addEcg('ecg1');
    await db.upsertRingHistoryCache(
      deviceId: '15',
      historyJson: '{}',
      recordCount: 3,
      syncedAt: DateTime(2026, 12, 1),
    );
    await db.startSession(
      id: 's1',
      category: 'sport',
      vyanaActivityType: 'outdoorRun',
      ringSportType: 1,
      startedAt: DateTime(2026, 12, 1, 8),
      phoneLocationEnabled: true,
    );
    await db.addSample(
      sessionId: 's1',
      timestamp: DateTime(2026, 12, 1, 8, 1),
      heartRate: 141,
      spo2: 97,
      steps: 900,
      gpsLat: 12.9,
      gpsLng: 77.6,
      altitude: 900,
    );
    await db.finishSession(
      's1',
      DateTime(2026, 12, 1, 8, 30),
      jsonEncode({
        'activity': 'outdoorRun',
        'durationSec': 1800,
        'distanceMeters': 5000,
        'avgHr': 141,
        'maxHr': 160,
        'minHr': 90,
        'zones': [1, 2, 3, 4, 5],
        'recovery': 12,
        'steps': 5200,
        'samples': 1,
      }),
    );
    await db.addJournalEntry(id: 'j1', type: 'dream', title: 'W', body: 'b');
    await db.addMeal(id: 'm1', label: 'Dal', mealType: 'dinner');

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vyana.ring.captured_readings_v1', '[]');
    await prefs.setString('vyana.baselines', '{}');
    await prefs.setStringList('vyana.sleep.extendedTo.v1', ['a']);
    await prefs.setStringList('vyana.sleep.declined.v1', ['b']);
    await prefs.setBool('health_monitoring_enabled_v1', false);
    await prefs.setString('vyana.ring.alert.snapshot', '{}');
    await prefs.setString('vyana.user_profile', '{"firstName":"Leena"}');
    await prefs.setString('vyana.wallet.solana', 'abc');
  }

  SavedPranaRing ring(Map<String, String> device, {RingKind? kind}) =>
      SavedPranaRing.fromDevice(device, kind: kind);

  Future<void> pairedBefore(Map<String, String> device) async {
    await PranaRingStore.save(ring(device));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'ring_onboarding_done_ids_v1',
      [ring(device).identityKey!],
    );
  }

  group('what is cleared', () {
    test('everything the ring recorded, and nothing the person wrote',
        () async {
      await fill();
      final data = RingRecordedData(db);
      expect(await data.exists(), isTrue);
      await data.clear();
      expect(await data.exists(), isFalse);

      expect(await db.countEcgRecordings(), 0);
      expect(await db.countRingRecordedRows(), 0);
      final prefs = await SharedPreferences.getInstance();
      for (final key in kRingRecordedPrefsKeys) {
        expect(prefs.containsKey(key), isFalse, reason: key);
      }
      expect(prefs.getString('vyana.user_profile'), isNotNull);
      expect(prefs.getString('vyana.wallet.solana'), 'abc');
      expect(await db.allEntries(), hasLength(1));
      expect(await db.watchMeals().first, hasLength(1));
    });

    test('a past practice keeps its time and route, not its heart rate',
        () async {
      await fill();
      await RingRecordedData(db).clear();

      final session = (await db.recentSessions()).single;
      expect(session.endedAt, DateTime(2026, 12, 1, 8, 30));
      final summary = jsonDecode(session.summaryJson!) as Map;
      expect(summary, {
        'activity': 'outdoorRun',
        'durationSec': 1800,
        'distanceMeters': 5000,
      });

      final sample = (await db.samplesFor('s1')).single;
      expect(sample.gpsLat, 12.9);
      expect(sample.altitude, 900);
      expect(sample.heartRate, isNull);
      expect(sample.spo2, isNull);
      expect(sample.steps, isNull);
    });

    test('every ring column in samples is cleared, or known to be the phone\'s',
        () async {
      // A column added later has to be put on one side or the other.
      final columns = await db.customSelect('PRAGMA table_info(samples)').get();
      expect({for (final c in columns) c.data['name']}, {
        'id', 'session_id', 'timestamp',
        'heart_rate', 'spo2', 'hrv', 'stress_pressure', 'temperature', //
        'steps', 'ring_distance', 'ring_calories', 'source_quality',
        'gps_lat', 'gps_lng', 'gps_speed', 'gps_pace', 'altitude',
        'elevation_gain',
      });
    });
  });

  group('which ring the readings came from', () {
    test('updating from v1.1.9 with a ring paired', () async {
      await pairedBefore(_old);
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db));
      expect((await keeper.check(ring(_old))).match, RingMatch.same);
      final other = await keeper.check(ring(_new));
      expect(other.match, RingMatch.different);
      expect(other.ecgs, 1);
    });

    test('updating from v1.1.9 with the ring already unpaired', () async {
      await pairedBefore(_old);
      await PranaRingStore.clear();
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db));
      expect((await keeper.check(ring(_old))).match, RingMatch.same);
      expect((await keeper.check(ring(_new))).match, RingMatch.different);
    });

    test('readings nobody can place are asked about, never cleared', () async {
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db));
      expect((await keeper.check(ring(_new))).match, RingMatch.unknown);
      expect(await keeper.admit(ring(_new)), RingAdmission.held);
      expect(await db.countEcgRecordings(), 1);

      keeper.confirmSame(ring(_new));
      expect(await keeper.admit(ring(_new)), RingAdmission.same);
      expect(await db.countEcgRecordings(), 1);
      // And from then on it is known.
      expect((await keeper.check(ring(_old))).match, RingMatch.different);
    });

    test('a first ring is asked nothing', () async {
      final keeper = RingDataKeeper(RingRecordedData(db));
      expect(await keeper.admit(ring(_new)), RingAdmission.same);
    });

    test('a different ring without an answer is held, and clears nothing',
        () async {
      await pairedBefore(_old);
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db));
      expect(await keeper.admit(ring(_new)), RingAdmission.held);
      expect(await db.countEcgRecordings(), 1);
    });

    test('a paired ring that reports less of itself is still known by its MAC',
        () async {
      await pairedBefore(_old);
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db));
      const partial = {'deviceIdentifier': '6F1D2B1C-0000-4000-8000-01'};
      expect(
        await keeper.admit(ring(partial), paired: ring(_old)),
        RingAdmission.same,
      );
      expect((await keeper.check(ring(_old))).match, RingMatch.same);
      expect((await keeper.check(ring(_new))).match, RingMatch.different);
    });

    test('an answer about one ring is not an answer about another', () async {
      await pairedBefore(_old);
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db))
        ..confirmSwitch(ring(_new));
      const third = {'macAddress': '08:00:00:00:01:5C'};
      expect(await keeper.admit(ring(third)), RingAdmission.held);
      expect(await db.countEcgRecordings(), 1);
    });

    test('nothing is cleared if the connected ring is the old one after all',
        () async {
      await pairedBefore(_old);
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db))
        ..confirmSwitch(ring(_new));
      expect(
        await keeper.admit(
          ring(_new),
          connectedMac: () async => _old['macAddress'],
        ),
        RingAdmission.held,
      );
      expect(await db.countEcgRecordings(), 1);
    });

    test('an iPhone ring that turns out to be the same is kept', () async {
      // Owner known by MAC, from another phone; the scan gave only a handle.
      await pairedBefore(_old);
      await fill();
      final keeper = RingDataKeeper(RingRecordedData(db));
      await keeper.owner();
      const scanned = {'deviceIdentifier': '6F1D2B1C-0000-4000-8000-01'};
      keeper.confirmSwitch(ring(scanned));
      expect(
        await keeper.admit(
          ring(scanned),
          connectedMac: () async => _old['macAddress'],
        ),
        RingAdmission.same,
      );
      expect(await db.countEcgRecordings(), 1);
    });
  });

  group('the controller', () {
    Future<(RingController, _FakeRing)> start({_FakeRing? fake}) async {
      final repo = fake ?? _FakeRing(db);
      final controller = RingController(
        recordedData: RingRecordedData(db),
        repository: repo,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      expect(controller.sdkFailure, isNull);
      // It is still reading the sync log, which these tests clear.
      await pumpEventQueue(times: 100);
      await controller.refreshHistoryLogStatus();
      return (controller, repo);
    }

    test('unpair, warn, connect, clear, and only then sync', () async {
      await pairedBefore(_old);
      final fake = _FakeRing(db)..connected = true;
      final (c, _) = await start(fake: fake);
      await fill();
      await c.unpairCurrentRing();
      // Unpairing is not a switch: the ECGs wait for the same ring.
      expect(await db.countEcgRecordings(), 1);
      expect((await c.checkRing(_old)).match, RingMatch.same);

      expect((await c.checkRing(_new)).match, RingMatch.different);
      c.confirmRingSwitch(_new);
      expect(await db.countEcgRecordings(), 1, reason: 'not connected yet');

      fake.log.clear();
      expect(await c.connect(_new), isTrue);
      expect(fake.log, ['connect PRANA NEW true', 'sync with 0 ECGs']);
      expect(c.pairedRing?.displayName, 'PRANA NEW');
      expect(c.currentRingNeedsOnboarding, isTrue);
      expect(await db.allEntries(), hasLength(1));
    });

    test('setup starts monitoring only on a ring that measures by itself',
        () async {
      await pairedBefore(_old);
      final (c, fake) = await start(fake: _FakeRing(db)..connected = true);
      fake.log.clear();
      await c.startHealthMonitoring();
      expect(fake.log, ['monitor true every $kHealthMonitoringDefaultInterval']);

      await c.unpairCurrentRing();
      final svara = {..._new, 'kind': 'svara'};
      c.confirmRingSwitch(svara);
      fake.features = const DeviceFeatureSnapshot([], {'isSupportStep': true});
      expect(await c.connect(svara), isTrue);
      expect(c.ringKind, RingKind.svara);
      expect(c.features, isNotNull);
      fake.log.clear();
      expect(await c.startHealthMonitoring(), isNull);
      expect(fake.log, isEmpty);
    });

    test('monitoring is asked for again when the ring let go after its name',
        () async {
      await pairedBefore(_old);
      final (c, fake) = await start(
          fake: _FakeRing(db)
            ..connected = true
            ..deaf = true);
      fake.log.clear();
      final result = await c.startHealthMonitoring();
      expect(fake.log.where((l) => l.startsWith('monitor')), hasLength(2));
      expect(result?.successful, isTrue);
      expect(c.healthMonitoring.ringAcknowledged, isTrue);
    });

    test('a PRANA is not sent the ending it adds to its own name', () async {
      await pairedBefore({..._old, 'name': 'alpha 015A 015A'});
      final (c, fake) = await start(fake: _FakeRing(db)..connected = true);
      expect(c.ringNameSuffix, '015A');
      expect(c.editableRingName, 'alpha');
      fake.log.clear();
      await c.renameRing('alpha 015A');
      expect(fake.log, ['name alpha']);
      // A name that is nothing else stays.
      expect(ringNameWithoutEnding('015A', _old['macAddress']), '015A');
      expect(ringNameWithoutEnding('AB123-2056', '11:22:33:44:20:56'),
          'AB123-2056');
    });

    test('nothing is cleared when the new ring does not connect', () async {
      await pairedBefore(_old);
      final (c, fake) = await start();
      await fill();
      await c.unpairCurrentRing();
      fake.reachable = false;
      c.confirmRingSwitch(_new);
      expect(await c.connect(_new), isFalse);
      expect(await db.countEcgRecordings(), 1);
      expect((await c.checkRing(_old)).match, RingMatch.same);
    });

    test('the same ring again keeps its ECGs and is not set up again',
        () async {
      await pairedBefore(_old);
      final (c, _) = await start();
      await fill();
      await c.unpairCurrentRing();
      expect(await c.connect(_old), isTrue);
      expect(await db.countEcgRecordings(), 1);
      expect(c.currentRingNeedsOnboarding, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('vyana.baselines'), isTrue);
    });

    test('a different ring nobody agreed to is let go, unsynced', () async {
      await pairedBefore(_old);
      final (c, fake) = await start();
      await fill();
      await c.unpairCurrentRing();
      fake.log.clear();
      expect(await c.connect(_new), isFalse);
      expect(fake.log, ['connect PRANA NEW true', 'disconnect', 'forget']);
      expect(c.pairedRing, isNull);
      expect(c.isConnected, isFalse);
      expect(await db.countEcgRecordings(), 1);
    });

    test('a ring already connected in system Bluetooth waits for the answer',
        () async {
      await pairedBefore(_old);
      await PranaRingStore.clear();
      await fill();
      final fake = _FakeRing(db)..connected = true;
      final (c, _) = await start(fake: fake);
      await pumpEventQueue();
      expect(fake.log, ['initialize'], reason: 'nothing synced');
      expect(c.isConnected, isFalse);

      c.confirmRingSwitch(_new);
      await c.handleScannerDetectedConnection(_new);
      await pumpEventQueue();
      expect(fake.log, ['initialize', 'sync with 0 ECGs']);
      expect(c.isConnected, isTrue);
    });

    test('a switch the app was closed during is finished before any sync',
        () async {
      await pairedBefore(_old);
      await fill();
      await RingSwitchMarker.save(ring(_new).toJson());
      final fake = _FakeRing(db)..connected = true;
      final (c, _) = await start(fake: fake);
      await pumpEventQueue();
      expect(fake.log, ['initialize', 'sync with 0 ECGs']);
      expect(c.pairedRing?.displayName, 'PRANA NEW');
      expect(c.currentRingNeedsOnboarding, isTrue);
      expect(await RingSwitchMarker.load(), isNull);
      expect((await c.checkRing(_new)).match, RingMatch.same);
    });

    test('a sync that began before unpairing does not bring the ring back',
        () async {
      await pairedBefore(_old);
      final fake = _FakeRing(db);
      final (c, _) = await start(fake: fake);
      expect(await c.connect(_old), isTrue);
      fake.duringSync = () async {
        fake.duringSync = null;
        await c.unpairCurrentRing();
      };
      await c.syncDeviceData();
      await pumpEventQueue();
      expect(c.pairedRing, isNull);
      expect(await PranaRingStore.load(), isNull);
    });
  });

  group('the warning', () {
    Future<List<bool?>> open(
      WidgetTester tester, {
      required int ecgs,
      Future<FileOfferResult> Function()? export,
    }) async {
      // A small phone, where the warning has to scroll.
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final answers = <bool?>[];
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: VyanaTheme.dark(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(await showDialog<bool>(
                context: context,
                builder: (_) => RingSwitchDialog(
                  label: 'PRANA NEW',
                  ecgs: ecgs,
                  export: export,
                ),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return answers;
    }

    testWidgets('says it cannot be undone, and offers the export',
        (tester) async {
      var offered = FileOfferResult.dismissed;
      final answers =
          await open(tester, ecgs: 2, export: () async => offered);
      expect(find.text('This cannot be undone.'), findsOneWidget);
      await tester.ensureVisible(find.text('Export first'));
      await tester.tap(find.text('Export first'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not exported yet'), findsOneWidget);
      offered = FileOfferResult.shared;
      await tester.tap(find.text('Export first'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Exported.'), findsOneWidget);
      // Exporting is not agreeing.
      expect(answers, isEmpty);
      await tester.ensureVisible(find.text('Switch'));
      await tester.tap(find.text('Switch'));
      await tester.pumpAndSettle();
      expect(answers, [true]);
    });

    testWidgets('has nothing to export without ECGs', (tester) async {
      final answers = await open(tester, ecgs: 0);
      expect(find.text('Export first'), findsNothing);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answers, [false]);
    });
  });

  final repo = Directory.current.path;
  test('every way of pairing asks first', () {
    final scan = File('$repo/lib/src/scan_screen.dart').readAsStringSync();
    final you = File('$repo/lib/src/screens/you_screen.dart').readAsStringSync();
    expect(you, contains('confirmRingForThisPhone(context, c, device)'));
    final detected = scan.indexOf('await widget.onConnectedDeviceDetected(');
    expect(
      scan.substring(detected - 400, detected),
      contains('_mayPair(connectedScanDevice)'),
    );
    expect(scan, contains('if (_isConnecting || !await _mayPair(device))'));
    // One place clears, and the setup screen is not it.
    final setup =
        File('$repo/lib/src/screens/ring_onboarding_screen.dart').readAsStringSync();
    expect(setup, isNot(contains('clearRingRecordedData')));
  });
}
