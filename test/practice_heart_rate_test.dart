import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/ring/practice_heart_rate.dart';
import 'package:vyana/src/ring/ring_kind.dart';
import 'package:vyana/src/theme/app_theme.dart';

/// v1.2.0: heart rate from a ring that takes repeated readings.
class _FakeRing extends RingController {
  _FakeRing(this.kind);
  final RingKind kind;
  HeartRateReading? reading;

  @override
  RingKind get ringKind => kind;
  @override
  HeartRateReading? get lastHeartRate => reading;
  @override
  RingVitals get vitals => RingVitals(heartRate: reading?.bpm);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime(2026, 12, 23, 8);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  test('a reading is live for ten seconds, then shows its age', () {
    final hr = PracticeHeartRate()..add((at: at(0), bpm: 90));
    expect(hr.liveAt(at(10)), 90);
    expect(hr.staleAgeAt(at(10)), isNull);
    expect(hr.liveAt(at(11)), isNull);
    expect(hr.staleAgeAt(at(11)), const Duration(seconds: 11));
    expect(readingAgeLabel(const Duration(seconds: 40)), '40 s ago');
    expect(readingAgeLabel(const Duration(minutes: 3)), '3 min ago');
  });

  test('the same reading again is not a new one', () {
    final hr = PracticeHeartRate();
    expect(hr.add((at: at(0), bpm: 90)), isTrue);
    expect(hr.add((at: at(0), bpm: 90)), isFalse);
    expect(hr.add((at: at(60), bpm: 90)), isTrue);
    expect(hr.taken, hasLength(2));
  });

  test('zones count only the time a reading was live', () {
    final zones = liveZoneSeconds(
      [(at: at(0), bpm: 90), (at: at(4), bpm: 130), (at: at(300), bpm: 130)],
      end: at(303),
      zoneOf: (bpm) => bpm < 100 ? 0 : 2,
    );
    // 4 s until the next, then ten of the 296, then 3 until the end.
    expect(zones, [4, 0, 13, 0, 0]);
  });

  group('in a practice', () {
    Future<(SessionController, _FakeRing, VyanaDatabase)> start(
      RingKind kind, {
      HeartRateReading? before,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final db = VyanaDatabase(NativeDatabase.memory());
      final ring = _FakeRing(kind)..reading = before;
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        ringControllerProvider.overrideWith((_) => ring),
      ]);
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final session = container.read(sessionControllerProvider);
      final error = await session.start(activityById('indoorRun') ??
          kActivities.firstWhere((a) => a.kind == 'indoor'));
      expect(error, isNull);
      return (session, ring, db);
    }

    Future<void> seconds(int n) =>
        Future<void>.delayed(Duration(milliseconds: n * 1000 + 200));

    test('SVARA: one reading is saved once, at the time it was taken',
        () async {
      final (session, ring, db) = await start(RingKind.svara);
      final taken = DateTime.now();
      ring.reading = (at: taken, bpm: 118);
      await seconds(2);
      expect(session.heartRate, 118);
      final saved = [
        for (final s in await db.samplesFor(session.sessionId!))
          if (s.heartRate != null) s,
      ];
      expect(saved, hasLength(1));
      expect(
        saved.single.timestamp.difference(taken).inSeconds.abs(),
        lessThanOrEqualTo(1),
      );
    });

    test('SVARA: a reading from before the practice is shown, not saved',
        () async {
      final (session, _, db) = await start(
        RingKind.svara,
        before: (
          at: DateTime.now().subtract(const Duration(minutes: 3)),
          bpm: 72,
        ),
      );
      await seconds(2);
      expect(session.heartRate, isNull);
      expect(session.staleHeartRate?.bpm, 72);
      final samples = await db.samplesFor(session.sessionId!);
      expect(samples, isNotEmpty);
      expect(samples.every((s) => s.heartRate == null), isTrue);
    });

    test('PRANA: the last value is saved every second, as before', () async {
      final (session, ring, db) = await start(RingKind.prana);
      ring.reading = (at: DateTime(2026), bpm: 118);
      await seconds(2);
      expect(session.heartRate, 118);
      expect(session.staleHeartRate, isNull);
      final saved = [
        for (final s in await db.samplesFor(session.sessionId!))
          if (s.heartRate == 118) s,
      ];
      expect(saved.length, greaterThanOrEqualTo(2));
    });
  });

  testWidgets('an old reading is shown with its age', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: VyanaTheme.dark(),
      home: const LiveHrReadout(
        hr: null,
        stale: (bpm: 72, age: Duration(minutes: 3)),
      ),
    ));
    expect(find.text('72'), findsOneWidget);
    expect(find.text('bpm · 3 min ago'), findsOneWidget);
  });
}
