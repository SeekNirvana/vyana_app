import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana_sdk/vyana_sdk.dart' show SleepType;

/// SVARA holds seven days, cannot be told to erase them, and reports steps as
/// amounts. Counted wrong, a day doubles; kept wrong, a stranger's week is
/// yours.
void main() {
  final now = DateTime(2026, 12, 20, 15);
  int sec(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

  Map<String, dynamic> steps(DateTime at, int count) => {
        'startTimeStamp': sec(at),
        'endTimeStamp': sec(at) + 1800,
        'step': count,
        'distance': count,
        'calories': 1,
      };
  Map<String, dynamic> hr(DateTime at, int bpm) =>
      {'startTimeStamp': sec(at), 'heartRate': bpm};
  Map<String, dynamic> night(DateTime from, DateTime to, {int? type}) => {
        'startTimeStamp': sec(from),
        'endTimeStamp': sec(to),
        'isNewSleepProtocol': true,
        'deepSleepSeconds': 0,
        'lightSleepSeconds': type == null ? sec(to) - sec(from) : 0,
        'remSleepSeconds': 0,
        'list': [
          {
            'startTimeStamp': sec(from),
            'duration': sec(to) - sec(from),
            'sleepType': type ?? SleepType.lightSleep,
          },
        ],
      };
  RingHistory history({
    List<dynamic> steps = const [],
    List<dynamic> sleep = const [],
    List<dynamic> heartRate = const [],
    List<dynamic> combined = const [],
  }) =>
      RingHistory(
        steps: steps,
        sleep: sleep,
        heartRate: heartRate,
        bloodPressure: const [],
        combined: combined,
        invasive: const [],
        sport: const [],
      );

  test('records from before the ring was paired are left out', () {
    final paired = DateTime(2026, 12, 18, 12);
    final read = svaraRecordsFrom(
      history(
        steps: [steps(DateTime(2026, 12, 18, 10), 900), steps(paired, 100)],
        heartRate: [hr(DateTime(2026, 12, 14, 9), 90), hr(now, 60)],
        sleep: [
          night(DateTime(2026, 12, 17, 23), DateTime(2026, 12, 18, 7)),
        ],
      ),
      since: paired,
      now: now,
    );
    expect(read.steps, hasLength(1));
    expect(read.heartRate, hasLength(1));
    expect(read.sleep, isEmpty);
  });

  test('a record from the future is left out', () {
    final read = svaraRecordsFrom(
      history(heartRate: [hr(DateTime(2027, 3), 70), hr(now, 60)]),
      since: DateTime(2026, 12),
      now: now,
    );
    expect(read.heartRate, hasLength(1));
  });

  test('two syncs of one day do not add up', () {
    final morning = steps(DateTime(2026, 12, 20, 9), 400);
    final noon = steps(DateTime(2026, 12, 20, 12), 600);
    final first = mergeSvaraHistory(
      stored: RingHistory.empty(),
      read: history(steps: [morning]),
      now: now,
    );
    final second = mergeSvaraHistory(
      stored: first,
      read: history(steps: [morning, noon]),
      now: now,
    );
    expect(second.steps, hasLength(2));
    expect(svaraVitals(second, null, now: now).steps, 1000);
  });

  test('days the ring no longer holds stay, and very old ones go', () {
    final merged = mergeSvaraHistory(
      stored: history(steps: [
        steps(DateTime(2026, 8, 1, 9), 1),
        steps(DateTime(2026, 12, 1, 9), 500),
      ]),
      read: history(steps: [steps(DateTime(2026, 12, 20, 9), 400)]),
      now: now,
    );
    expect([for (final r in merged.steps) (r as Map)['step']], [500, 400]);
  });

  test('a day with no steps yet reads as zero, not as yesterday', () {
    final merged = history(steps: [steps(DateTime(2026, 12, 19, 9), 700)]);
    expect(svaraVitals(merged, null, now: now).steps, 0);
  });

  test('a night synced halfway is replaced by the whole one', () {
    final from = DateTime(2026, 12, 19, 22);
    final half = mergeSvaraHistory(
      stored: RingHistory.empty(),
      read: history(sleep: [night(from, DateTime(2026, 12, 19, 23, 30))]),
      now: DateTime(2026, 12, 19, 23, 40),
    );
    expect(half.sleep, hasLength(1));
    final whole = mergeSvaraHistory(
      stored: half,
      read: history(sleep: [night(from, DateTime(2026, 12, 20, 6))]),
      now: now,
    );
    expect(whole.sleep, hasLength(1));
    expect(
      (whole.sleep.single as Map)['endTimeStamp'],
      sec(DateTime(2026, 12, 20, 6)),
    );
  });

  test('the cut-off first night on the ring does not replace the stored one',
      () {
    final stored = night(DateTime(2026, 12, 13, 22), DateTime(2026, 12, 14, 6));
    final merged = mergeSvaraHistory(
      stored: history(sleep: [stored]),
      read: history(
        sleep: [night(DateTime(2026, 12, 14, 0), DateTime(2026, 12, 14, 6))],
      ),
      now: now,
    );
    expect(merged.sleep, [stored]);
  });

  group('short sleep by itself', () {
    // Worn all day, with a reading every five minutes.
    final readings = [
      for (var at = DateTime(2026, 12, 19, 22);
          at.isBefore(now);
          at = at.add(const Duration(minutes: 5)))
        hr(at, 60),
    ];
    final slept = night(DateTime(2026, 12, 20, 0, 55), DateTime(2026, 12, 20, 9));
    RingHistory read(List<dynamic> sleep) => svaraRecordsFrom(
          history(sleep: sleep, heartRate: readings),
          since: DateTime(2026, 12),
          now: now,
        );

    test('in the afternoon does not make the night last until then', () {
      final day = read([
        slept,
        night(DateTime(2026, 12, 20, 14, 25), DateTime(2026, 12, 20, 14, 45)),
      ]).sleepNights.single;
      expect(day.windowEnd, DateTime(2026, 12, 20, 9));
      expect(day.breakdown.asleepSeconds, 485 * 60);
    });

    test('does not either when it lasts just under an hour', () {
      final day = read([
        slept,
        night(DateTime(2026, 12, 20, 13), DateTime(2026, 12, 20, 13, 55)),
      ]).sleepNights.single;
      expect(day.windowEnd, DateTime(2026, 12, 20, 9));
    });

    test('is no night of its own', () {
      final only = night(
        DateTime(2026, 12, 19, 22, 30),
        DateTime(2026, 12, 19, 22, 50),
      );
      expect(read([only]).sleepNights, isEmpty);
    });

    test('stays when it is part of a night', () {
      final start = night(
        DateTime(2026, 12, 19, 23, 30),
        DateTime(2026, 12, 19, 23, 50),
      );
      final day = read([start, slept]).sleepNights.single;
      expect(day.windowStart, DateTime(2026, 12, 19, 23, 30));
    });
  });

  test('a reading taken by hand stays beside the ring\'s own of that time', () {
    DateTime at(int minute, int second) =>
        DateTime(2026, 12, 20, 12, minute, second);
    List<String> labels(RingHistory kept) => [
          for (final p in vitalHistoryPoints(kept, VitalsMetricKind.heartRate))
            p.label,
        ];
    RingHistory synced(RingHistory stored, List<Object> records) =>
        mergeSvaraHistory(
          stored: stored,
          read: history(heartRate: records),
          now: now,
        );
    CapturedReading reading(int bpm, DateTime time, {DateTime? from}) =>
        CapturedReading(
          kind: VitalsMetricKind.heartRate,
          value: bpm.toDouble(),
          text: '$bpm',
          at: time,
          from: from,
        );

    final taken = withLiveReading(
      history(heartRate: [hr(at(45, 0), 80)]),
      reading(79, at(46, 7), from: at(45, 30)),
    );
    expect(labels(taken), ['80 bpm', '79 bpm']);
    // It went missing here: the ring's own is less than two minutes away.
    expect(labels(synced(taken, [hr(at(45, 0), 80)])), ['80 bpm', '79 bpm']);
    // Saved by the ring while it ran, it is one row.
    expect(
      labels(synced(taken, [hr(at(45, 0), 80), hr(at(46, 0), 78)])),
      ['80 bpm', '78 bpm'],
    );
    // Dated a few seconds after it, that is the ring's next reading.
    expect(
      labels(synced(taken, [hr(at(45, 0), 80), hr(at(46, 13), 61)])),
      ['80 bpm', '79 bpm', '61 bpm'],
    );
    // What the ring sent by itself gives way to its record, as before.
    final sent = withLiveReading(history(), reading(81, at(44, 44)));
    expect(labels(synced(sent, [hr(at(45, 0), 80)])), ['80 bpm']);
  });

  test('a temperature on its own is a reading, not a ring taken off', () {
    final read = svaraRecordsFrom(
      history(combined: [
        {
          'startTimeStamp': sec(now),
          'bloodOxygen': 0,
          'hrv': 0,
          'temperature': 36.4,
          'heartRate': 0,
        },
      ]),
      since: DateTime(2026, 12),
      now: now,
    );
    expect(read.sanitized().combined, hasLength(1));
    // The same record from a PRANA is a ring on the table.
    expect(
      isNoContactRecord({'heartRate': 0, 'bloodOxygen': 0, 'hrv': 0}),
      isTrue,
    );
  });

  test('sleep without a stage is not counted or drawn as light sleep', () {
    final session = SleepSessionSummary.fromDynamic(
      night(DateTime(2026, 12, 19, 23), DateTime(2026, 12, 20, 1), type: 0),
    );
    expect(session.breakdown.lightSeconds, 0);
    final day = sleepDaySummaries([
      night(DateTime(2026, 12, 19, 23), DateTime(2026, 12, 20, 1)),
      night(DateTime(2026, 12, 20, 1), DateTime(2026, 12, 20, 2), type: 0),
      night(DateTime(2026, 12, 20, 2), DateTime(2026, 12, 20, 5)),
    ]).single;
    expect(day.breakdown.lightSeconds, 5 * 3600);
    expect(
      day.waveform.every((s) => s.sleepType == SleepType.lightSleep),
      isTrue,
    );
  });

  test('stress is the figure the ring gave, never worked out from its HRV', () {
    Map<String, dynamic> vitals(int minute, {int? hrv, int? stress}) => {
          'startTimeStamp': sec(DateTime(2026, 12, 20, 9, minute)),
          'bloodOxygen': 97,
          'hrv': hrv,
          'stress': stress,
        };
    final kept = svaraRecordsFrom(
      history(combined: [
        vitals(0, hrv: 80, stress: 71),
        // On PRANA's scale an HRV of 22 is as stressed as it gets.
        vitals(5, hrv: 22, stress: 19),
        vitals(10, hrv: 24),
        vitals(15, hrv: 24, stress: 0),
        vitals(20, hrv: 24, stress: 255),
      ]),
      since: DateTime(2026, 12),
      now: now,
    );
    final points = vitalHistoryPoints(kept, VitalsMetricKind.stress);
    expect(points.map((p) => p.value), [71, 19]);
    expect(points.map((p) => p.label), ['Stressed', 'Calm']);
    expect(RingVitals.fromHistory(kept, null).pressure, 19);
  });

  test('a PRANA record still has its stress worked out from HRV', () {
    final read = history(combined: [
      {'startTimeStamp': 1000, 'heartRate': 60, 'bloodOxygen': 98, 'hrv': 55},
      {'startTimeStamp': 2000, 'heartRate': 60, 'bloodOxygen': 98, 'hrv': 90},
      {'startTimeStamp': 3000, 'heartRate': 60, 'bloodOxygen': 98, 'hrv': 179},
    ]);
    final points = vitalHistoryPoints(read, VitalsMetricKind.stress);
    expect(points.map((p) => p.value), [50, 0]);
    expect(RingVitals.fromHistory(read, null).pressure, 0);
  });
}
