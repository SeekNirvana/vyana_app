part of '../../main.dart';

/// How long SVARA's records are kept on the phone. The longest any screen or
/// pattern looks back.
const Duration kSvaraHistoryKeep = Duration(days: 90);

/// SVARA holds seven days: today and the six before it.
const int _kSvaraDaysOnRing = 7;

/// [read] as the app stores it, without what the ring recorded before [since].
///
/// The ring cannot be told to erase its history, so a ring that had another
/// owner still holds their last days.
RingHistory svaraRecordsFrom(
  RingHistory read, {
  required DateTime since,
  required DateTime now,
}) {
  final first = since.millisecondsSinceEpoch ~/ 1000;
  // A clock that was wrong before the phone set it. One such record would
  // stay the newest for good.
  final last =
      now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  final mine = read.where((record) {
    final at = timestampOf(record);
    return at != null && at >= first && at <= last;
  });
  List<dynamic> plain(List<dynamic> records) =>
      records.map(RingHistoryCacheService._recordToMap).toList();
  return RingHistory(
    steps: plain(mine.steps),
    sleep: _withoutShortSleep(plain(mine.sleep)),
    heartRate: plain(mine.heartRate),
    bloodPressure: const [],
    combined: [
      for (final record in plain(mine.combined))
        {
          for (final key in const [
            'startTimeStamp',
            'bloodOxygen',
            'hrv',
            'stress',
            'temperature',
          ])
            key: record[key],
          kPartialRecordKey: true,
        },
    ],
    invasive: const [],
    sport: const [],
  );
}

/// Less than this on its own is more often sitting still than sleep.
const Duration _kShortestSvaraSleep = Duration(hours: 1);

/// [records] without short sleep that is far from any other.
///
/// A day's sleep counts as one night, from the first record to the last, so
/// twenty still minutes in the afternoon would make the night last until then.
List<dynamic> _withoutShortSleep(List<dynamic> records) {
  final short = [
    for (final section in sleepContinuousSections(records))
      if (section.breakdown.asleepSeconds < _kShortestSvaraSleep.inSeconds)
        section,
  ];
  return [
    for (final record in records)
      if (!short.any((section) {
        final start = DateTime.fromMillisecondsSinceEpoch(
          (timestampOf(record) ?? 0) * 1000,
        );
        return !start.isBefore(section.windowStart) &&
            start.isBefore(section.windowEnd);
      }))
        record,
  ];
}

/// Marks a record made here, from a reading the ring sent as it took it.
const String _kSentLiveKey = 'sentLive';

/// When a reading taken by hand was asked for, on such a record. The ring's
/// own schedule goes on, so its records around that time are other readings.
const String _kAskedAtKey = 'askedAt';

List<dynamic> _byTime(List<dynamic> records) => records
  ..sort((a, b) => (timestampOf(a) ?? 0).compareTo(timestampOf(b) ?? 0));

/// [history] with a [reading] the ring sent as it took it, in the list its
/// kind of record belongs to. The same [history] when it has no such list.
///
/// One measurement sends several values, and the last is the settled one, so
/// a value within a minute of another takes its place. A reading taken by hand
/// takes the place of what the ring sent while it ran, and of nothing else.
RingHistory withLiveReading(RingHistory history, CapturedReading reading) {
  final field = switch (reading.kind) {
    VitalsMetricKind.heartRate => 'heartRate',
    VitalsMetricKind.spo2 => 'bloodOxygen',
    VitalsMetricKind.temperature => 'temperature',
    _ => null,
  };
  if (field == null) return history;
  final isHeart = reading.kind == VitalsMetricKind.heartRate;
  final at = reading.at.millisecondsSinceEpoch ~/ 1000;
  final from = reading.from;
  bool isSameReading(Map<dynamic, dynamic> other) {
    final time = timestampOf(other) ?? 0;
    if (from == null) {
      return other[_kAskedAtKey] == null && (time - at).abs() < 60;
    }
    return isRecordOfReading(
      DateTime.fromMillisecondsSinceEpoch(time * 1000),
      from: from,
      at: reading.at,
      until: reading.at,
    );
  }

  List<dynamic> withRecord(List<dynamic> records, dynamic record) => _byTime([
        for (final other in records)
          if (!(other is Map &&
              other[_kSentLiveKey] == true &&
              other.containsKey(field) &&
              isSameReading(other)))
            other,
        record,
      ]);
  final record = <String, dynamic>{
    'startTimeStamp': at,
    field: reading.kind == VitalsMetricKind.temperature
        ? reading.text
        : reading.value.round(),
    if (!isHeart) kPartialRecordKey: true,
    _kSentLiveKey: true,
    if (from != null) _kAskedAtKey: from.millisecondsSinceEpoch ~/ 1000,
  };
  return RingHistory(
    steps: history.steps,
    sleep: history.sleep,
    heartRate:
        isHeart ? withRecord(history.heartRate, record) : history.heartRate,
    bloodPressure: history.bloodPressure,
    combined:
        isHeart ? history.combined : withRecord(history.combined, record),
    invasive: history.invasive,
    sport: history.sport,
  );
}

/// [history] with [at]'s day at [steps], for a ring that says its total and
/// stores no amounts. The same [history] when it already has as many.
RingHistory withStepTotal(
  RingHistory history, {
  required DateTime at,
  required int steps,
  required int distanceMeters,
  required int calories,
}) {
  final day = DateTime(at.year, at.month, at.day);
  final known = stepDayForDate(history.steps, day)?.steps ?? 0;
  if (steps <= known) return history;
  return RingHistory(
    steps: [
      for (final record in history.steps)
        if (localDayFromEpochSeconds(timestampOf(record) ?? 0) != day) record,
      {
        'startTimeStamp': day.millisecondsSinceEpoch ~/ 1000,
        'endTimeStamp': at.millisecondsSinceEpoch ~/ 1000,
        'step': steps,
        'distance': distanceMeters,
        'calories': calories,
      },
    ],
    sleep: history.sleep,
    heartRate: history.heartRate,
    bloodPressure: history.bloodPressure,
    combined: history.combined,
    invasive: history.invasive,
    sport: history.sport,
  );
}

/// Adds a [read] of the ring's seven days to the days already [stored].
///
/// Each day the ring still has replaces that day here, whole: its step
/// amounts belong together, and adding two reads of one day would count it
/// twice. Days the ring no longer has stay.
RingHistory mergeSvaraHistory({
  required RingHistory stored,
  required RingHistory read,
  required DateTime now,
}) {
  final oldest = now.subtract(kSvaraHistoryKeep).millisecondsSinceEpoch ~/ 1000;
  DateTime dayOf(dynamic record) => localDayFromEpochSeconds(
        timestampOf(record) ?? 0,
      );
  bool isKept(dynamic record) => (timestampOf(record) ?? 0) >= oldest;

  // What the ring sent live it may not have stored.
  bool isOnlyHere(dynamic record, List<dynamic> after) {
    if (record is! Map || record[_kSentLiveKey] != true) return false;
    DateTime time(int? seconds) =>
        DateTime.fromMillisecondsSinceEpoch((seconds ?? 0) * 1000);
    final askedAt = readInt(record, const [_kAskedAtKey]);
    return !after.any(
      (other) => isRecordOfReading(
        time(timestampOf(other)),
        from: askedAt == null ? null : time(askedAt),
        at: time(timestampOf(record)),
        // Its records carry the clock's round times, so one that is dated
        // after the reading is the next one's.
        until: time(timestampOf(record)),
      ),
    );
  }

  List<dynamic> byDay(List<dynamic> before, List<dynamic> after) {
    final replaced = {for (final record in after) dayOf(record)};
    return _byTime([
      for (final record in before)
        if (isKept(record) &&
            (!replaced.contains(dayOf(record)) || isOnlyHere(record, after)))
          record,
      ...after,
    ]);
  }

  return RingHistory(
    steps: byDay(stored.steps, read.steps),
    sleep: _mergeSvaraSleep(
      [for (final record in stored.sleep) if (isKept(record)) record],
      read.sleep,
      firstDay: DateTime(now.year, now.month, now.day - _kSvaraDaysOnRing + 1),
    ),
    heartRate: byDay(stored.heartRate, read.heartRate),
    bloodPressure: stored.bloodPressure,
    combined: byDay(stored.combined, read.combined),
    invasive: stored.invasive,
    sport: stored.sport,
  );
}

/// Sleep by the day it is counted on, which is the day the person woke.
///
/// A sync during the night stores the part slept so far, on the evening's
/// day. The next read has the whole night on the next one, so anything a new
/// record overlaps goes too.
List<dynamic> _mergeSvaraSleep(
  List<dynamic> before,
  List<dynamic> after, {
  required DateTime firstDay,
}) {
  int start(dynamic record) => timestampOf(record) ?? 0;
  int end(dynamic record) =>
      readInt(record, const ['endTimeStamp']) ?? start(record);
  DateTime dayOf(dynamic record) => sleepDayForSection(
        DateTime.fromMillisecondsSinceEpoch(start(record) * 1000),
        DateTime.fromMillisecondsSinceEpoch(end(record) * 1000),
      );

  // The first night on the ring has lost its beginning, so the one stored
  // here is the better one.
  final hasFirst = before.any((record) => dayOf(record) == firstDay);
  final fresh = [
    for (final record in after)
      if (!hasFirst || dayOf(record) != firstDay) record,
  ];
  final replaced = {for (final record in fresh) dayOf(record)};
  return [
    for (final record in before)
      if (!replaced.contains(dayOf(record)) &&
          !fresh.any((r) => start(r) < end(record) && end(r) > start(record)))
        record,
    ...fresh,
  ];
}

/// The headline numbers of a merged SVARA [history].
RingVitals svaraVitals(
  RingHistory history,
  DeviceBasicSnapshot? basic, {
  required DateTime now,
}) {
  final vitals = RingVitals.fromHistory(history, basic);
  // Records are amounts since the one before, so the newest says little.
  final today = stepDayForDate(history.steps, now);
  return RingVitals(
    battery: vitals.battery,
    steps: today?.steps ?? 0,
    distanceMeters: today?.distanceMeters ?? 0,
    calories: today?.calories ?? 0,
  ).merge(vitals);
}
