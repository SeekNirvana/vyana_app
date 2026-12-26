import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/ring/ring_identity.dart';
import 'package:vyana/src/services/backup_payload.dart';
import 'package:vyana/src/services/backup_service.dart';

/// v1.2.0: a backup made with another ring brings back what the person
/// wrote, not what that ring recorded.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late VyanaDatabase db;
  late BackupService service;

  final ringA = RingDataOwner([RingIdentity(mac: '08:00:00:00:01:5A')]);
  final ringB = RingDataOwner([RingIdentity(mac: '08:00:00:00:01:5B')]);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = VyanaDatabase(NativeDatabase.memory());
    service = BackupService(db);
  });
  tearDown(() => db.close());

  Future<void> fill(String tag) async {
    await db.insertEcgRecording(
      id: 'ecg_$tag',
      capturedAt: DateTime(2026, 12, 1),
      durationMs: 30000,
      sampleRateHz: 250,
      sampleCount: 1,
      rawSamplesJson: '[1]',
      filteredSamplesJson: '[1]',
    );
    await db.startSession(
      id: 's_$tag',
      category: 'sport',
      vyanaActivityType: 'outdoorRun',
      ringSportType: 1,
      startedAt: DateTime(2026, 12, 1, 8),
    );
    await db.addSample(
      sessionId: 's_$tag',
      timestamp: DateTime(2026, 12, 1, 8, 1),
      heartRate: 141,
      gpsLat: 12.9,
    );
    await db.finishSession(
      's_$tag',
      DateTime(2026, 12, 1, 9),
      jsonEncode({'activity': 'outdoorRun', 'durationSec': 60, 'avgHr': 141}),
    );
    await db.addJournalEntry(id: 'j_$tag', type: 'dream', title: tag, body: '');
  }

  Future<Map<String, Object?>> backupFrom(RingDataOwner? owner) async {
    await fill('backup');
    // Through JSON, as the file does it.
    final payload = Map<String, Object?>.from(jsonDecode(jsonEncode({
      ...await buildBackupPayload(db: db, settings: const {}),
      if (owner != null) 'ring': owner.toJson(),
    })) as Map);
    await restoreBackupPayload(db: db, payload: {
      ...payload,
      'tables': {for (final t in kBackupTables) t: <Object?>[]},
    });
    return payload;
  }

  Future<void> phoneHas(RingDataOwner owner) async {
    await fill('phone');
    await RingDataOwnerStore.save(owner);
  }

  Future<List<String>> ecgIds() async => [
        for (final row
            in await db.customSelect('SELECT id FROM ecg_recordings').get())
          row.data['id'] as String,
      ];

  Future<bool?> neverAsked() async => fail('there was nothing to ask');

  Future<void> expectOwnEntriesOnly() async {
    expect((await db.allEntries()).single.title, 'backup');
    // The ring in use keeps what it recorded.
    expect(await ecgIds(), ['ecg_phone']);
    final session = (await db.recentSessions()).single;
    expect(session.id, 's_backup');
    expect(jsonDecode(session.summaryJson!),
        {'activity': 'outdoorRun', 'durationSec': 60});
    final sample = (await db.samplesFor('s_backup')).single;
    expect(sample.heartRate, isNull);
    expect(sample.gpsLat, 12.9);
  }

  test('the same ring: everything comes back', () async {
    final payload = await backupFrom(ringA);
    await phoneHas(ringA);
    final report = await service.restoreForThisRing(
        payload: payload, askSameRing: neverAsked);
    expect(await ecgIds(), ['ecg_backup']);
    expect((await db.samplesFor('s_backup')).single.heartRate, 141);
    expect(report!.leftOutRingData, isFalse);
  });

  test('another ring: only the person\'s own entries', () async {
    final payload = await backupFrom(ringB);
    await phoneHas(ringA);
    final report = await service.restoreForThisRing(
        payload: payload, askSameRing: neverAsked);
    await expectOwnEntriesOnly();
    expect(report!.summary, contains('readings were left out'));
    expect((await RingDataOwnerStore.load())!.toJson(), ringA.toJson());
  });

  group('a backup from before v1.2.0, which names no ring', () {
    test('is asked about, and "another ring" leaves the readings out',
        () async {
      final payload = await backupFrom(null);
      await phoneHas(ringA);
      await service.restoreForThisRing(
          payload: payload, askSameRing: () async => false);
      await expectOwnEntriesOnly();
    });

    test('"the ring I use now" brings them back', () async {
      final payload = await backupFrom(null);
      await phoneHas(ringA);
      await service.restoreForThisRing(
          payload: payload, askSameRing: () async => true);
      expect(await ecgIds(), ['ecg_backup']);
    });

    test('Cancel changes nothing', () async {
      final payload = await backupFrom(null);
      await phoneHas(ringA);
      final report = await service.restoreForThisRing(
          payload: payload, askSameRing: () async => null);
      expect(report, isNull);
      expect((await db.allEntries()).single.title, 'phone');
      expect(await ecgIds(), ['ecg_phone']);
    });

    test('with no readings in it, there is nothing to ask', () async {
      await db.addJournalEntry(id: 'j', type: 'dream', title: 'W', body: '');
      final payload = await buildBackupPayload(db: db, settings: const {});
      await phoneHas(ringA);
      await service.restoreForThisRing(
          payload: payload, askSameRing: neverAsked);
      expect(await db.allEntries(), hasLength(1));
    });

    test('on a new phone all of it comes back, and pairing then asks',
        () async {
      final payload = await backupFrom(null);
      await service.restoreForThisRing(
          payload: payload, askSameRing: neverAsked);
      expect(await ecgIds(), ['ecg_backup']);
      final owner = await RingDataOwnerStore.load();
      expect(owner!.compareTo(ringA.rings.single), RingMatch.unknown);
    });
  });

  test('on a new phone the backup\'s ring is remembered', () async {
    final payload = await backupFrom(ringA);
    await service.restoreForThisRing(
        payload: payload, askSameRing: neverAsked);
    final owner = await RingDataOwnerStore.load();
    expect(owner!.compareTo(ringA.rings.single), RingMatch.same);
    expect(owner.compareTo(ringB.rings.single), RingMatch.different);
  });
}
