part of '../main.dart';

/// Plausibility gates for ring vitals, so loose-contact garbage (all-zero
/// records) and sensor artefacts (e.g. HRV pinned at 175–179 ms) never reach
/// the user as a spooky reading, a polluted chart, or a skewed average.
///
/// Ranges are grounded in real PRANA ring data pulled from the device:
///   HR 48–139, SpO2 95–98 (0 = no contact), HRV normal 21–90 with a bogus
///   saturation cluster at 175–179, temp 35.5–37.0 (0.15 = no contact),
///   glucose 4.1–8.5 (0 = no contact), respiration always 0 (not supported).

// Inclusive plausible bounds per metric.
const int kHeartRateMin = 30;
const int kHeartRateMax = 220;
const int kSpo2Min = 70;
const int kSpo2Max = 100;
const int kHrvMin = 10;
const int kHrvMax = 150;
const double kGlucoseMin = 2.0;
const double kGlucoseMax = 35.0;
const int kRespirationMin = 4;
const int kRespirationMax = 45;
const int kUricAcidMin = 80;
const int kUricAcidMax = 900;
const double kCholesterolMin = 1.5;
const double kCholesterolMax = 15.0;
const int kSystolicMin = 60;
const int kSystolicMax = 260;
const int kDiastolicMin = 40;
const int kDiastolicMax = 160;

int? _inIntRange(int? v, int min, int max) =>
    (v == null || v < min || v > max) ? null : v;
double? _inDoubleRange(double? v, double min, double max) =>
    (v == null || v < min || v > max) ? null : v;

int? plausibleHeartRate(int? v) => _inIntRange(v, kHeartRateMin, kHeartRateMax);
int? plausibleSpo2(int? v) => _inIntRange(v, kSpo2Min, kSpo2Max);
int? plausibleHrv(int? v) => _inIntRange(v, kHrvMin, kHrvMax);
int? plausibleRespiration(int? v) =>
    _inIntRange(v, kRespirationMin, kRespirationMax);
int? plausibleUricAcid(int? v) => _inIntRange(v, kUricAcidMin, kUricAcidMax);
double? plausibleGlucose(double? v) =>
    _inDoubleRange(v, kGlucoseMin, kGlucoseMax);
double? plausibleCholesterol(double? v) =>
    _inDoubleRange(v, kCholesterolMin, kCholesterolMax);

/// Chart-filter form (operates on the `double?` a series reads from a record).
double? validHeartRateValue(double? v) =>
    _inDoubleRange(v, kHeartRateMin.toDouble(), kHeartRateMax.toDouble());
double? validSpo2Value(double? v) =>
    _inDoubleRange(v, kSpo2Min.toDouble(), kSpo2Max.toDouble());
double? validHrvValue(double? v) =>
    _inDoubleRange(v, kHrvMin.toDouble(), kHrvMax.toDouble());
double? validGlucoseValue(double? v) =>
    _inDoubleRange(v, kGlucoseMin, kGlucoseMax);
double? validUricAcidValue(double? v) =>
    _inDoubleRange(v, kUricAcidMin.toDouble(), kUricAcidMax.toDouble());
double? validCholesterolValue(double? v) =>
    _inDoubleRange(v, kCholesterolMin, kCholesterolMax);
double? validSystolicValue(double? v) =>
    _inDoubleRange(v, kSystolicMin.toDouble(), kSystolicMax.toDouble());
double? validTemperatureValue(double? v) => validTemperature(v);

/// Per-field validators keyed by the record field name, used to physically
/// scrub implausible values out of stored records (see [RingHistory.sanitized]).
const Map<String, double? Function(double?)> _fieldValidators = {
  'heartRate': validHeartRateValue,
  'bloodOxygen': validSpo2Value,
  'hrv': validHrvValue,
  'temperature': validTemperatureValue,
  'bloodGlucose': validGlucoseValue,
  'uricAcid': validUricAcidValue,
  'totalCholesterol': validCholesterolValue,
};

/// Returns a copy of [record] with any implausible numeric fields removed, so a
/// bogus HRV of 179 (in an otherwise-good record) never persists. Non-map
/// records or records with nothing to scrub are returned unchanged.
dynamic scrubRecordFields(dynamic record) {
  if (record is! Map) return record;
  Map<dynamic, dynamic>? copy;
  _fieldValidators.forEach((field, validate) {
    if (!record.containsKey(field)) return;
    final raw = readDouble(record, [field]);
    if (raw == null) return;
    if (validate(raw) == null) {
      copy ??= Map<dynamic, dynamic>.from(record);
      copy!.remove(field);
    }
  });
  return copy ?? record;
}

/// Validated "SYS/DIA" text, or null if either bound is implausible.
String? plausibleBloodPressure(String? text) {
  if (text == null) return null;
  final parts = text.split('/');
  if (parts.length != 2) return null;
  final sys = int.tryParse(parts[0].trim());
  final dia = int.tryParse(parts[1].trim());
  if (_inIntRange(sys, kSystolicMin, kSystolicMax) == null) return null;
  if (_inIntRange(dia, kDiastolicMin, kDiastolicMax) == null) return null;
  return text;
}

/// Marks a stored record from a ring that writes only what it measured.
const String kPartialRecordKey = 'partial';

/// A combined-vitals record where the sensor clearly had no skin contact:
/// heart rate, SpO2 and HRV all read zero, or the temperature is impossibly
/// low. Such records must be dropped whole — every field in them is garbage.
bool isNoContactRecord(dynamic record) {
  // SVARA stores its metrics on separate schedules, so one of its records can
  // hold a temperature alone. It has already left out what it did not measure.
  if (record is Map && record[kPartialRecordKey] == true) return false;
  final hr = readInt(record, const ['heartRate']) ?? 0;
  final spo2 = readInt(record, const ['bloodOxygen']) ?? 0;
  final hrv = readInt(record, const ['hrv']) ?? 0;
  if (hr == 0 && spo2 == 0 && hrv == 0) return true;
  final temp = readDouble(record, const ['temperature']);
  if (temp != null && temp > 0 && temp < 30) return true;
  return false;
}

/// Newest plausible value for [fields] across [records], skipping no-contact
/// records and out-of-range values. Used to build the "current vitals" so a
/// single bad reading never becomes the headline number.
double? latestPlausibleValue(
  List<dynamic> records,
  List<String> fields,
  double? Function(double?) validate, {
  bool skipNoContact = true,
}) {
  final sorted = [...records]
    ..sort((a, b) => (timestampOf(b) ?? 0).compareTo(timestampOf(a) ?? 0));
  for (final record in sorted) {
    if (skipNoContact && isNoContactRecord(record)) continue;
    final value = validate(readDouble(record, fields));
    if (value != null) return value;
  }
  return null;
}

int? latestPlausibleInt(
  List<dynamic> records,
  List<String> fields,
  double? Function(double?) validate,
) =>
    latestPlausibleValue(records, fields, validate)?.round();

/// Newest plausible "SYS/DIA" reading across [records].
String? latestPlausibleBloodPressure(List<dynamic> records) {
  final sorted = [...records]
    ..sort((a, b) => (timestampOf(b) ?? 0).compareTo(timestampOf(a) ?? 0));
  for (final record in sorted) {
    final text = plausibleBloodPressure(pressureText(record));
    if (text != null) return text;
  }
  return null;
}

// ── Stress ────────────────────────────────────────────────────────────────
// PRANA does not store a stress/"pressure" series, so we express stress the
// way these rings compute it internally — inversely from HRV. This gives a
// series that populates and refreshes whenever HRV syncs. SVARA stores its own
// figure with each reading, and that one is used as it is.

enum StressZone { calm, activated, stressed }

/// 0.0 (deeply calm) → 1.0 (highly stressed), from an HRV value in ms.
///
/// Bug 7: the fixed `(90 − hrv) / 70` scale is the same for everyone, so
/// anyone whose normal HRV sits low — common with age, or a naturally higher
/// resting HR — read as permanently Activated however calm they felt. Pass
/// [personalRange] (the user's own HRV spread) to score the deviation from
/// their own normal instead; without one the population scale still applies,
/// which is correct until a baseline exists.
double stressLevelForHrv(double hrv, {VitalReferenceRange? personalRange}) {
  final range = personalRange;
  if (range != null && range.high > range.low) {
    // Their own range maps to the same 0–1 scale, inverted: at or above the
    // top of their normal band is calm, at or below the bottom is stressed.
    return ((range.high - hrv) / (range.high - range.low)).clamp(0.0, 1.0);
  }
  return ((90 - hrv) / 70).clamp(0.0, 1.0);
}

/// The user's own HRV range from their history, as the 10th–90th percentile —
/// the spread §14 adopts for colour once they confirm it is their normal.
/// Null until there are enough days to be meaningful.
VitalReferenceRange? personalHrvRange(
  List<double> dailyValues, {
  int minDays = kBaselineLearningDays,
}) {
  if (dailyValues.length < minDays) return null;
  final sorted = [...dailyValues]..sort();
  double percentile(double p) {
    final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }

  final low = percentile(0.1);
  final high = percentile(0.9);
  if (high <= low) return null;
  return VitalReferenceRange(
    low: low,
    high: high,
    caption: 'YOUR RANGE ${low.round()}–${high.round()} MS',
  );
}

StressZone stressZoneForLevel(double level) => level < 0.34
    ? StressZone.calm
    : level < 0.67
        ? StressZone.activated
        : StressZone.stressed;

StressZone stressZoneForHrv(double hrv, {VitalReferenceRange? personalRange}) =>
    stressZoneForLevel(
      stressLevelForHrv(hrv, personalRange: personalRange),
    );

/// The stress index (0–100) of one stored [record], or null without one.
///
/// A SVARA record has the ring's own figure or none. Its HRV is on another
/// scale than PRANA's, so nothing is worked out from it.
double? stressOfRecord(dynamic record) {
  if (record is Map && record[kPartialRecordKey] == true) {
    final own = readDouble(record, const ['stress']);
    return own == null || own < 1 || own > 100 ? null : own;
  }
  final hrv = validHrvValue(readDouble(record, const ['hrv']));
  return hrv == null ? null : stressLevelForHrv(hrv) * 100;
}

/// Current stress index (0–100): the newest one in [records], or null when
/// none has one.
double? latestStress(List<dynamic> records) {
  final sorted = [...records]
    ..sort((a, b) => (timestampOf(b) ?? 0).compareTo(timestampOf(a) ?? 0));
  for (final record in sorted) {
    if (isNoContactRecord(record)) continue;
    final stress = stressOfRecord(record);
    if (stress != null) return stress;
  }
  return null;
}

String stressZoneLabel(StressZone zone) {
  switch (zone) {
    case StressZone.calm:
      return 'Calm';
    case StressZone.activated:
      return 'Activated';
    case StressZone.stressed:
      return 'Stressed';
  }
}

// ── Reference ranges ──────────────────────────────────────────────────────
// Each vital row on Metrics states its reference window in words (`TYPICAL
// 21–90 MS`) beside the user's own baseline. Four windows are the documented
// real-ring ranges above; sleep and resting HR are published norms added here
// because they are headline metrics and cannot be judged only against the
// user's own history. These live here, not in the view layer.

/// A named reference window for one vital, plus the caption that states it.
/// Which side of a reference range is actually a problem (bug 23).
///
/// Treating a range as a box — inside good, outside poor — marked 9h 30m of
/// sleep, an HRV of 95 and an athlete's resting 48 as bad news. A range is
/// not a box; most vitals are only wrong in one direction.
enum RangeDirection {
  /// Wrong either way: temperature, blood pressure, glucose.
  both,

  /// Above the top is fine or better: HRV, SpO₂.
  higherIsFine,

  /// Below the bottom is fine: stress.
  lowerIsFine,

  /// Below the bottom is not a verdict either way — resting HR, where
  /// trained people simply sit under the band.
  lowerIsNeutral,
}

class VitalReferenceRange {
  const VitalReferenceRange({
    required this.low,
    required this.high,
    required this.caption,
    this.direction = RangeDirection.both,
  });

  final double low;
  final double high;

  /// Mono caption shown under the row, e.g. `TYPICAL 21–90 MS`.
  final String caption;

  final RangeDirection direction;

  bool contains(double value) => value >= low && value <= high;
}

/// What a reading means against its range: the quality key the row colours
/// itself with, the caption suffix, and a plain-language note where the
/// reading needs one.
///
/// `good` · `poor` · `watch` (amber — a safety floor, never personalised
/// away) · `level` (grey — no verdict, because none is warranted).
typedef VitalVerdict = ({String quality, String? captionSuffix, String? note});

/// Resting heart rate this low is normal for some trained people, so it is
/// amber and explained rather than red — but it is never adopted as someone's
/// personal normal (§14 safety floor).
const double kRestingHrFloor = 40;

/// Sleep beyond this is "Long" and grey: oversleeping is information, not a
/// failing, and rose would read as a verdict on a lie-in.
const double kLongSleepHours = 10;

/// Below this many hours a night's sleep shows red: 7, or the person's own
/// adopted target when that is shorter (§14), so a night they called normal
/// is never red.
double sleepRedBelowHours() {
  final target = sleepScoreDurationTarget.inSeconds / 3600;
  return target < kSleepHoursMin ? target : kSleepHoursMin;
}

VitalVerdict vitalVerdict({
  required VitalsMetricKind kind,
  required VitalReferenceRange range,
  required double value,
}) {
  // Safety floors come first: these hold whatever range is in force, so a
  // personal base can never explain away a reading that needs attention.
  if (kind == VitalsMetricKind.heartRate && value < kRestingHrFloor) {
    return (
      quality: 'watch',
      captionSuffix: 'VERY LOW',
      note: 'Normal for some trained athletes. If you feel dizzy, faint or '
          'short of breath, talk to a doctor.',
    );
  }
  if (kind == VitalsMetricKind.spo2 && value < 90) {
    return (quality: 'poor', captionSuffix: 'BELOW', note: null);
  }
  if (kind == VitalsMetricKind.temperature && value > 38) {
    return (quality: 'poor', captionSuffix: 'ABOVE', note: null);
  }

  // Bug 39: a ring glucose reading is an estimate, not a blood test, so it
  // earns no verdict either way — grey in range and grey out of it. Green
  // would claim a clinical result; rose would raise an alarm on one.
  if (kind == VitalsMetricKind.glucose) {
    return (quality: 'level', captionSuffix: null, note: null);
  }

  // Item 138: red only under 7 h, which matches the "Recommended 7–9 h"
  // caption; the sleep score still aims for the (8 h or personal) target.
  if (kind == VitalsMetricKind.sleep) {
    if (value < sleepRedBelowHours()) {
      return (quality: 'poor', captionSuffix: 'BELOW', note: null);
    }
    if (value > kLongSleepHours) {
      return (quality: 'level', captionSuffix: 'LONG', note: null);
    }
    return (quality: 'good', captionSuffix: null, note: null);
  }

  final below = value < range.low;
  final above = value > range.high;
  if (!below && !above) return (quality: 'good', captionSuffix: null, note: null);

  return switch (range.direction) {
    RangeDirection.higherIsFine => above
        ? (quality: 'good', captionSuffix: null, note: null)
        : (quality: 'poor', captionSuffix: 'BELOW', note: null),
    RangeDirection.lowerIsFine => below
        ? (quality: 'good', captionSuffix: null, note: null)
        : (quality: 'poor', captionSuffix: 'ABOVE', note: null),
    RangeDirection.lowerIsNeutral => below
        ? (quality: 'level', captionSuffix: null, note: null)
        : (quality: 'poor', captionSuffix: 'ABOVE', note: null),
    RangeDirection.both => above
        ? (quality: 'poor', captionSuffix: 'ABOVE', note: null)
        : (quality: 'poor', captionSuffix: 'BELOW', note: null),
  };
}

/// Adult sleep recommendation (AASM / Sleep Foundation), in hours.
const double kSleepHoursMin = 7;
const double kSleepHoursMax = 9;

/// HRV normal band, in ms (real-ring range documented above).
const double kHrvTypicalMin = 21;
const double kHrvTypicalMax = 90;

/// SpO₂ typical band, in percent.
const double kSpo2TypicalMin = 95;
const double kSpo2TypicalMax = 98;

/// Body temperature typical band, in °C.
const double kTemperatureTypicalMin = 35.5;
const double kTemperatureTypicalMax = 37.0;

/// Stress index calm zone (0–100), from [stressZoneForLevel]'s calm cutoff.
const double kStressCalmMax = 34;

/// Glucose across a normal day, in mmol/L — fasting at the low end, after
/// meals at the top. Not the fasting range (bug 39).
const double kGlucoseTypicalMin = 4.0;
const double kGlucoseTypicalMax = 7.8;

/// How often the user trains — asked as behaviour, never as identity. Maps to
/// a personal resting-HR band; unanswered falls back to the clinical range,
/// which errs in the harmless direction.
enum TrainingFrequency { mostDays, fewTimesAWeek, rarely }

extension TrainingFrequencyX on TrainingFrequency {
  String get label => switch (this) {
        TrainingFrequency.mostDays => 'Most days',
        TrainingFrequency.fewTimesAWeek => 'A few times a week',
        TrainingFrequency.rarely => 'Rarely, or just starting',
      };

  /// Short form for a trailing mono label.
  String get shortLabel => switch (this) {
        TrainingFrequency.mostDays => 'MOST DAYS',
        TrainingFrequency.fewTimesAWeek => 'FEW TIMES',
        TrainingFrequency.rarely => 'RARELY',
      };

  String get bandLabel => switch (this) {
        TrainingFrequency.mostDays => '40–60',
        TrainingFrequency.fewTimesAWeek => '50–70',
        TrainingFrequency.rarely => '60–100',
      };

  static TrainingFrequency? fromName(String? name) {
    if (name == null) return null;
    for (final f in TrainingFrequency.values) {
      if (f.name == name) return f;
    }
    return null;
  }
}

/// Resting-HR band for a training frequency. `null` (unanswered) is the
/// clinical 60–100.
VitalReferenceRange restingHrBand(TrainingFrequency? frequency) {
  final (low, high) = switch (frequency) {
    TrainingFrequency.mostDays => (40.0, 60.0),
    TrainingFrequency.fewTimesAWeek => (50.0, 70.0),
    TrainingFrequency.rarely || null => (60.0, 100.0),
  };
  final caption = frequency == null
      ? 'TYPICAL ${low.round()}–${high.round()} BPM'
      : 'YOUR BAND ${low.round()}–${high.round()} BPM';
  return VitalReferenceRange(
    low: low,
    high: high,
    caption: caption,
    direction: RangeDirection.lowerIsNeutral,
  );
}

const VitalReferenceRange kHrvRange = VitalReferenceRange(
  low: kHrvTypicalMin,
  high: kHrvTypicalMax,
  caption: 'TYPICAL 21–90 MS',
  direction: RangeDirection.higherIsFine,
);
const VitalReferenceRange kSleepRange = VitalReferenceRange(
  low: kSleepHoursMin,
  high: kSleepHoursMax,
  caption: 'RECOMMENDED 7–9 H',
  direction: RangeDirection.higherIsFine,
);
const VitalReferenceRange kSpo2Range = VitalReferenceRange(
  low: kSpo2TypicalMin,
  high: kSpo2TypicalMax,
  caption: 'TYPICAL 95–98%',
  direction: RangeDirection.higherIsFine,
);
const VitalReferenceRange kTemperatureRange = VitalReferenceRange(
  low: kTemperatureTypicalMin,
  high: kTemperatureTypicalMax,
  caption: 'TYPICAL 35.5–37 °C',
);
const VitalReferenceRange kStressRange = VitalReferenceRange(
  low: 0,
  high: kStressCalmMax,
  caption: 'CALM ZONE 0–34',
  direction: RangeDirection.lowerIsFine,
);
const VitalReferenceRange kSystolicRange = VitalReferenceRange(
  low: 90,
  high: 120,
  caption: 'NORMAL <120/80',
);
/// Bug 39: this was the clinical *fasting* range, 4–5.6, printed under a
/// reading the ring takes whenever it likes. A ring reading is not a fasting
/// test, so that range never applied to it, and "FASTING" means nothing to
/// most people. The typical span across a normal day is what applies:
/// fasting at the low end, after meals at the top.
const VitalReferenceRange kGlucoseRange = VitalReferenceRange(
  low: kGlucoseTypicalMin,
  high: kGlucoseTypicalMax,
  caption: 'TYPICAL 4–7.8 MMOL/L · RING ESTIMATE',
);

/// Reference window for a metric, or null for metrics with no published
/// window (they show a grey delta). Resting HR needs the user's band.
VitalReferenceRange? referenceRangeFor(
  VitalsMetricKind kind, {
  TrainingFrequency? trainingFrequency,
}) => switch (kind) {
      VitalsMetricKind.hrv => kHrvRange,
      VitalsMetricKind.sleep => kSleepRange,
      VitalsMetricKind.heartRate => restingHrBand(trainingFrequency),
      VitalsMetricKind.stress => kStressRange,
      VitalsMetricKind.spo2 => kSpo2Range,
      VitalsMetricKind.temperature => kTemperatureRange,
      VitalsMetricKind.bloodPressure => kSystolicRange,
      VitalsMetricKind.glucose => kGlucoseRange,
      _ => null,
    };

/// `7-DAY HIGH` / `30-DAY LOW` when [today] tops or bottoms its own history in
/// the selected window; computed from the series, so on most days none will.
String? peakBadgeFor({
  required double today,
  required List<double> window,
  required int windowDays,
}) {
  // Needs a week of prior days to mean anything; [window] excludes today.
  if (window.length < 5) return null;
  final max = window.reduce(math.max);
  final min = window.reduce(math.min);
  if (max == min) return null;
  if (today >= max) return '$windowDays-DAY HIGH';
  if (today <= min) return '$windowDays-DAY LOW';
  return null;
}

// ── Day-scoped vitals: one value per day, from the right window ───────────
// Bugs 11 and 16: Home and readiness used the newest spot reading, so a run,
// a coffee or a "Take a new reading" tap rewrote this morning's recovery
// numbers. A daily metric must come from a fixed window, not from whatever
// the ring reported last. Spot readings stay visible in the detail lists.

/// A session's length as the user would say it (bug 32). Under a minute is
/// shown in seconds: rounding a 40-second try down to "0m" reads as though
/// nothing was recorded, when in fact everything was.
///
/// Item 114: "under 1m" like every other screen, not "40s".
String sessionLengthLabel(Duration d) => sessionLengthText(d.inSeconds);

/// Width of the sustained-average bucket used for resting HR. Five minutes is
/// the wearable convention: short enough to catch a genuine trough, long
/// enough that one stray sample cannot create one.
const Duration kSustainedWindow = Duration(minutes: 5);

/// Mean of every point inside [start]–[end] (inclusive), or null when none.
double? _meanInWindow(
  List<VitalHistoryPoint> points,
  DateTime start,
  DateTime end,
) {
  var sum = 0.0;
  var count = 0;
  for (final p in points) {
    if (p.time.isBefore(start) || p.time.isAfter(end)) continue;
    sum += p.value;
    count++;
  }
  return count == 0 ? null : sum / count;
}

/// Lowest [kSustainedWindow] average across [points], ignoring buckets that
/// hold a single sample when a richer bucket exists — a lone low sample is an
/// artefact, a sustained trough is resting physiology.
double? _lowestSustainedAverage(List<VitalHistoryPoint> points) {
  if (points.isEmpty) return null;
  final sorted = [...points]..sort((a, b) => a.time.compareTo(b.time));
  final buckets = <int, List<double>>{};
  final epoch = sorted.first.time;
  for (final p in sorted) {
    final slot = p.time.difference(epoch).inSeconds ~/ kSustainedWindow.inSeconds;
    buckets.putIfAbsent(slot, () => []).add(p.value);
  }
  final means = <double>[];
  final richMeans = <double>[];
  for (final samples in buckets.values) {
    final mean = samples.reduce((a, b) => a + b) / samples.length;
    means.add(mean);
    if (samples.length > 1) richMeans.add(mean);
  }
  final pool = richMeans.isNotEmpty ? richMeans : means;
  return pool.reduce(math.min);
}

/// True while [time] falls inside a session window, or the 30 minutes after
/// one — heart rate is still elevated then, so it is not resting.
bool _inSessionShadow(DateTime time, List<DateTimeRange> sessions) {
  for (final s in sessions) {
    if (!time.isBefore(s.start) &&
        !time.isAfter(s.end.add(const Duration(minutes: 30)))) {
      return true;
    }
  }
  return false;
}

/// Resting heart rate for [day] — one value per day, the wearable standard.
///
/// Preferred source is the lowest sustained HR inside that night's sleep
/// window. With no sleep record, the lowest sustained daytime average,
/// excluding every session window plus 30 minutes after it. Null when neither
/// yields a usable trough.
int? restingHrForDay({
  required List<VitalHistoryPoint> hrPoints,
  required DateTime day,
  SleepDaySummary? night,
  List<DateTimeRange> sessions = const [],
}) {
  if (night != null) {
    final inWindow = hrPoints
        .where((p) =>
            !p.time.isBefore(night.windowStart) &&
            !p.time.isAfter(night.windowEnd))
        .toList();
    final sustained = _lowestSustainedAverage(inWindow);
    if (sustained != null) return sustained.round();
  }
  final target = DateTime(day.year, day.month, day.day);
  final dayPoints = hrPoints
      .where((p) =>
          DateTime(p.time.year, p.time.month, p.time.day) == target &&
          !_inSessionShadow(p.time, sessions))
      .toList();
  final sustained = _lowestSustainedAverage(dayPoints);
  return sustained?.round();
}

/// Overnight HRV for [day] — the mean of the HRV samples inside that night's
/// sleep window, which is the value recovery is actually read from. Null
/// without a night or without samples in it; callers must not silently fall
/// back to a spot reading.
int? hrvForDay({
  required List<VitalHistoryPoint> hrvPoints,
  SleepDaySummary? night,
  DateTime? day,
}) {
  if (night != null) {
    final mean = _meanInWindow(hrvPoints, night.windowStart, night.windowEnd);
    if (mean != null) return mean.round();
  }
  // No sleep record does not mean no overnight HRV: the ring still sampled
  // through the night. Fall back to the clock window so readiness and the
  // HRV card agree, instead of one showing a score the other cannot explain.
  if (day == null) return null;
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(hours: kOvernightWindowEndHour));
  // Bug 22 (2): just after midnight this window holds a handful of samples,
  // and one high reading became a readiness of 100. A night's HRV has to
  // come from something that looks like a night.
  final inWindow = [
    for (final p in hrvPoints)
      if (!p.time.isBefore(start) && !p.time.isAfter(end)) p,
  ];
  if (inWindow.length < 2) return null;
  inWindow.sort((a, b) => a.time.compareTo(b.time));
  final span = inWindow.last.time.difference(inWindow.first.time);
  if (span < kMinOvernightHrvSpan) return null;
  final mean = _meanInWindow(hrvPoints, start, end);
  return mean?.round();
}

/// Shortest stretch of samples that can stand in for a night's HRV (bug 22).
const Duration kMinOvernightHrvSpan = Duration(hours: 2);

/// Default bedtime and wake hours, used until the ring has enough nights to
/// say otherwise. Deliberately wide: skipping a sleep sync costs nothing but
/// a slightly later night, while making the request too early costs the night.
const int kDefaultBedtimeHour = 22;
const int kDefaultWakeHour = 9;

/// Whether [now] falls in the stretch where the user is probably asleep,
/// from their own last 14 nights (bug 19).
///
/// Used to decide whether a periodic sync may ask the ring for sleep data.
/// The ring appears to close its open sleep record when asked mid-night, so
/// the cheapest fix is not to ask until the night is over.
bool isLikelyAsleep(DateTime now, List<SleepDaySummary> nights) {
  var bedtime = kDefaultBedtimeHour;
  var wake = kDefaultWakeHour;
  final recent = nights.take(14).toList();
  if (recent.length >= 3) {
    bedtime = _medianHour([for (final n in recent) n.windowStart], bedtime);
    wake = _medianHour([for (final n in recent) n.windowEnd], wake);
  }
  // The window wraps midnight, which is the whole point of it.
  final hour = now.hour;
  return bedtime <= wake ? (hour >= bedtime && hour < wake)
      : (hour >= bedtime || hour < wake);
}

int _medianHour(List<DateTime> times, int fallback) {
  if (times.isEmpty) return fallback;
  final hours = [for (final t in times) t.hour]..sort();
  return hours[hours.length ~/ 2];
}

/// The HRV range readiness is scored against. Pushed here by the
/// personal-baselines controller exactly as [sleepScoreDurationTarget] is, so
/// Home's score, the Metrics chart and the HRV row cannot disagree about the
/// same night. Falls back to the typical band until a personal one is adopted.
VitalReferenceRange readinessHrvRange = kHrvRange;

/// HRV's share of readiness, 0–100, measured against the range that applies
/// to this person (§14's base, or the typical band until one exists).
///
/// Bug 22 (3): a fixed `clamp(20, 90) / 90` scale meant a naturally low-HRV
/// body could not reach a good readiness however well it had slept, while
/// the same reading sat comfortably mid-range for someone else. Stress was
/// fixed this way in bug 7; readiness was left on the old scale.
double _hrvComponent(int hrv, VitalReferenceRange? base) {
  final range = base ?? readinessHrvRange;
  if (range.high <= range.low) return 50;
  // The band's own width is the scale: at the bottom of your range 0, at the
  // top 100, with room above and below for a genuinely unusual night.
  final position = (hrv - range.low) / (range.high - range.low);
  return (position * 100).clamp(0.0, 100.0);
}

/// End of the clock-based overnight window, used only when a night was not
/// recorded. Deliberately generous: a late riser's recovery HRV still lands
/// inside it.
const int kOvernightWindowEndHour = 9;

// ── Sleep night completeness ──────────────────────────────────────────────
// Bug 14: a missing night was shown as today's, and a night that stopped
// early (flat battery, ring off) was scored as a real short night and then
// averaged into every baseline.

enum SleepNightStatus {
  /// A real night: enough sleep recorded, or a short one the ring kept
  /// measuring through.
  complete,

  /// The recording was cut off — too little sleep *and* nothing measured
  /// afterwards, which is what a flat battery or a removed ring looks like.
  incomplete,

  /// Nothing recorded for today.
  missing,
}

/// Below this, a night is too short to stand on its own and we look for
/// corroboration before trusting it.
const Duration kInadequateSleep = Duration(hours: 3);

/// Deprecated alias kept so older call sites keep compiling.
const Duration kImplausiblyShortNight = kInadequateSleep;

/// How long after the night we look for any further reading from the ring.
/// A ring that kept measuring was on the finger and alive, so the night ended
/// because the wearer got up — not because the recording died.
const Duration kPostSleepEvidenceWindow = Duration(hours: 6);

/// True when the ring reported anything at all in the hours after [after].
bool ringMeasuredAfter(RingHistory history, DateTime after) {
  final until = after.add(kPostSleepEvidenceWindow);
  final cutoff = after.millisecondsSinceEpoch ~/ 1000;
  final limit = until.millisecondsSinceEpoch ~/ 1000;
  for (final records in [history.combined, history.heartRate, history.steps]) {
    for (final record in records) {
      final ts = timestampOf(record);
      if (ts != null && ts > cutoff && ts <= limit) return true;
    }
  }
  return false;
}

/// Shortest stretch after the ring's end that is worth asking about: under
/// this it is just a lie-in, not a lost hour of sleep.
const Duration kSleptOnMinimum = Duration(minutes: 45);

/// How far above the night's own sleeping average still counts as asleep.
const int kSleptOnHrMargin = 10;

/// Bug 14(d): when the ring ended the night at a brief waking and recorded
/// nothing afterwards, the stretch the user actually slept on for.
///
/// Returns the end of that stretch, or null when there is nothing to ask
/// about. The evidence is the ring's own: heart rate still inside the
/// night's sleeping range, with no steps, for at least [kSleptOnMinimum].
/// The app merges records up to 90 minutes apart already, so this only fires
/// where the ring genuinely stopped recording.
DateTime? sleptOnAfter(
  SleepDaySummary night,
  RingHistory history, {
  DateTime? now,
}) {
  final hrPoints = vitalHistoryPoints(history, VitalsMetricKind.heartRate);
  final sleepingHr = _meanInWindow(
    hrPoints,
    night.windowStart,
    night.windowEnd,
  );
  if (sleepingHr == null) return null;
  final ceiling = sleepingHr + kSleptOnHrMargin;

  final after = [
    for (final p in hrPoints)
      if (p.time.isAfter(night.windowEnd) &&
          p.time.isBefore(night.windowEnd.add(kPostSleepEvidenceWindow)))
        p,
  ]..sort((a, b) => a.time.compareTo(b.time));
  if (after.isEmpty) return null;

  // The first reading above the ceiling is the real waking.
  var end = night.windowEnd;
  for (final p in after) {
    if (p.value > ceiling) break;
    end = p.time;
  }
  if (end.difference(night.windowEnd) < kSleptOnMinimum) return null;

  // Steps in that stretch mean they were up and about, whatever the HR says.
  if (_stepsBetween(history, night.windowEnd, end) > 0) return null;
  // Never propose a stretch that runs past now.
  final limit = now ?? DateTime.now();
  return end.isAfter(limit) ? null : end;
}

int _stepsBetween(RingHistory history, DateTime from, DateTime to) {
  var total = 0;
  for (final record in history.steps) {
    final ts = timestampOf(record);
    if (ts == null) continue;
    final time = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    if (time.isBefore(from) || time.isAfter(to)) continue;
    total += readInt(record, const ['steps', 'stepValue', 'value']) ?? 0;
  }
  return total;
}

/// Classifies [night] as last night's sleep relative to [now].
///
/// Only a night whose sleep day is today counts; an older night is
/// [SleepNightStatus.missing], never silently shown as today's.
///
/// A night is *incomplete* only when both things are true: too little sleep
/// was recorded, and the ring reported nothing afterwards. An earlier version
/// of this rule also demanded that the night end on an explicit `awake`
/// stage — but the ring emits one on barely a fifth of nights (it simply
/// stops recording when you get up), so ample, perfectly good nights were
/// being written off as incomplete.
SleepNightStatus sleepNightStatus(
  SleepDaySummary? night, {
  DateTime? now,
  RingHistory? history,
}) {
  final today = now ?? DateTime.now();
  if (night == null) return SleepNightStatus.missing;
  // Bug 22: between midnight and wake, last night's night is still the one
  // that describes today — see [isNightForDay].
  if (!isNightForDay(night.day, today)) return SleepNightStatus.missing;

  // Enough sleep on the record is enough, full stop.
  if (night.breakdown.asleepSeconds >= kInadequateSleep.inSeconds) {
    return SleepNightStatus.complete;
  }
  // Short. If the ring went on measuring afterwards it was working and worn,
  // so this was a genuinely short night rather than a truncated recording.
  if (history != null && ringMeasuredAfter(history, night.windowEnd)) {
    return SleepNightStatus.complete;
  }
  return SleepNightStatus.incomplete;
}

// ── Why a night is missing (bug 36) ───────────────────────────────────────

/// Why last night is missing or partial. Recorded rather than inferred at the
/// point of display, because Nova is asked about it directly (item 51) and
/// "I can't see a night" is a useless answer on its own.
enum MissingNightReason {
  /// A real night is on the record.
  recorded,

  /// Before noon with a paired ring: the night may still be handed over.
  pending,

  /// No ring has ever handed any history to this phone.
  neverSynced,

  /// The ring has not synced since before this morning, so the night may be
  /// sitting on the ring.
  notSynced,

  /// The ring was out of charge across the night.
  batteryDied,

  /// Nothing at all was measured overnight — the ring was off the finger.
  notWorn,

  /// A night is on the record but the recording stopped early.
  stoppedEarly,

  /// The ring measured across the night but produced no sleep record.
  ///
  /// Item 84 (bug 36): this used to be reported as "ring not worn", which
  /// is contradicted by the readings sitting in the history. Telling
  /// someone they did not wear a ring they did wear sends them to fix the
  /// wrong thing, and makes every other reason harder to believe.
  noSleepDetected,
}

extension MissingNightReasonCopy on MissingNightReason {
  /// Short phrase for Nova's data block (item 51) and the diagnostics log.
  /// Lower case, no full stop — it is appended to a line, not read alone.
  String get phrase => switch (this) {
    MissingNightReason.recorded => 'recorded',
    MissingNightReason.pending => 'still syncing',
    MissingNightReason.neverSynced => 'ring never synced',
    MissingNightReason.notSynced => 'not synced since last night',
    MissingNightReason.batteryDied => 'ring battery died',
    MissingNightReason.notWorn => 'ring not worn',
    MissingNightReason.stoppedEarly => 'recording stopped early',
    MissingNightReason.noSleepDetected => 'no sleep detected overnight',
  };

  /// What the user can check, for the "name what to check" rule in item 51.
  String? get remedy => switch (this) {
    MissingNightReason.recorded || MissingNightReason.pending => null,
    MissingNightReason.neverSynced ||
    MissingNightReason.notSynced => 'keep the ring close and sync',
    MissingNightReason.batteryDied => 'charge the ring before bed',
    MissingNightReason.notWorn ||
    MissingNightReason.stoppedEarly => 'wear the ring overnight',
    // It was worn and it was reading. Snugness is the thing that stops a
    // ring finding sleep in readings it did take.
    MissingNightReason.noSleepDetected => 'wear the ring a little snugger',
  };
}

/// The clock window last night occupied when no night was recorded, so there
/// is no [SleepDaySummary] to read one from: yesterday's default bedtime to
/// this morning's [kOvernightWindowEndHour].
DateTimeRange overnightWindowFor(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return DateTimeRange(
    start: today
        .subtract(const Duration(days: 1))
        .add(const Duration(hours: kDefaultBedtimeHour)),
    end: today.add(const Duration(hours: kOvernightWindowEndHour)),
  );
}

/// Whether the ring measured anything at all between [from] and [to] — the
/// test for "was it even on the finger".
///
/// Item 122: a reading within [kRingSampleTolerance] either side counts. The
/// gap check walks the night in five-minute steps, and a ring sampling
/// heart rate every ten or thirty minutes left most steps with no reading
/// in them, so worn time showed as "Not recorded". The cost is that a
/// charger gap under about half an hour reads as sleep, which is the
/// smaller error.
///
/// The record timestamps are collected and sorted once per history, then
/// searched, rather than every record scanned for every step.
bool ringMeasuredBetween(RingHistory history, DateTime from, DateTime to) {
  final start =
      from.subtract(kRingSampleTolerance).millisecondsSinceEpoch ~/ 1000;
  final end = to.add(kRingSampleTolerance).millisecondsSinceEpoch ~/ 1000;
  final stamps = _measuredStamps(history);
  // First stamp at or after start.
  var lo = 0;
  var hi = stamps.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (stamps[mid] < start) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo < stamps.length && stamps[lo] <= end;
}

/// Item 122: how far from a stretch a reading may be and still show the
/// ring was being worn through it.
const Duration kRingSampleTolerance = Duration(minutes: 15);

final Expando<List<int>> _measuredStampsCache = Expando('measuredStamps');

List<int> _measuredStamps(RingHistory history) =>
    _measuredStampsCache[history] ??= [
      for (final records in [
        history.combined,
        history.heartRate,
        history.steps,
      ])
        for (final record in records)
          if (timestampOf(record) case final ts?) ts,
    ]..sort();

/// Battery at or under this counts as flat for the purpose of explaining a
/// lost night: the ring stops recording before it reports 0.
const int kFlatBatteryPercent = 5;

/// Why [status] is not [SleepNightStatus.complete]. Never guesses: each
/// branch rests on something the app can see (history, last sync, battery).
MissingNightReason missingNightReasonFor({
  required SleepNightStatus status,
  required RingHistory history,
  required bool pending,
  DateTime? lastSyncedAt,
  int? batteryPercent,
  DateTime? now,
}) {
  if (status == SleepNightStatus.complete) return MissingNightReason.recorded;
  if (pending) return MissingNightReason.pending;

  final today = now ?? DateTime.now();
  final window = overnightWindowFor(today);
  final flat = batteryPercent != null && batteryPercent <= kFlatBatteryPercent;

  if (status == SleepNightStatus.incomplete) {
    // A night that stops dead with a flat battery explains itself.
    return flat
        ? MissingNightReason.batteryDied
        : MissingNightReason.stoppedEarly;
  }

  if (history.totalRecords == 0 || lastSyncedAt == null) {
    return MissingNightReason.neverSynced;
  }
  // The night can only be on this phone if a sync ran after it ended.
  if (lastSyncedAt.isBefore(window.end)) return MissingNightReason.notSynced;
  if (!ringMeasuredBetween(history, window.start, window.end)) {
    return flat ? MissingNightReason.batteryDied : MissingNightReason.notWorn;
  }
  // Item 84 (bug 36): the ring *did* measure across the night, so "not
  // worn" is contradicted by the app's own history. It was on the finger
  // and reading; it simply did not produce a night.
  return MissingNightReason.noSleepDetected;
}

/// The single readiness computation, so Home's score and the Metrics chart
/// can never disagree about the same day.
///
/// 65% last night's sleep score, 35% that night's HRV. Readiness is
/// deliberately about *today* — sleep debt is not accumulated into it — but
/// both callers must reach it the same way, which they previously did not:
/// the chart averaged a whole day's HRV readings (including daytime spot
/// measurements) while Home used the overnight window.
int? readinessScoreFrom({
  int? sleepScore,
  int? hrv,
  VitalReferenceRange? hrvBase,
}) {
  if (sleepScore == null && hrv == null) return null;
  final hrvComponent = hrv == null ? 50.0 : _hrvComponent(hrv, hrvBase);
  if (sleepScore == null) {
    // No usable night: HRV alone carries it, and the caller says so.
    return hrvComponent.round().clamp(0, 100);
  }
  return (sleepScore * 0.65 + hrvComponent * 0.35).round().clamp(0, 100);
}

/// When the day finally turns over for someone whose ring recorded no new
/// night. By noon, a night that was coming has come — bug 17's retries all
/// run well before it — so holding yesterday's any longer would be stale.
const int kDayTurnoverHour = 12;

/// Whether [night] is the one to show as "last night" at [now].
///
/// Bug 22: every daily value was keyed to the calendar date, so at 00:00
/// last night's sleep became yesterday's and the new day had no night yet.
/// Sleep read "Not recorded" and readiness fell back to HRV — while the user
/// was still asleep. The day turns over at wake, not at midnight: until a
/// new night is recorded (or noon passes), last night's night is still the
/// one that describes you.
bool isNightForDay(DateTime nightDay, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(nightDay.year, nightDay.month, nightDay.day);
  if (day == today) return true;
  return now.hour < kDayTurnoverHour &&
      day == today.subtract(const Duration(days: 1));
}

/// The night to show as "last night", or null when there is none to show.
SleepDaySummary? sleepNightForToday(
  List<SleepDaySummary> nights, {
  DateTime? now,
}) {
  if (nights.isEmpty) return null;
  final today = now ?? DateTime.now();
  final todayDay = DateTime(today.year, today.month, today.day);
  // A night recorded for today always wins over last night's held-over one.
  for (final n in nights) {
    if (DateTime(n.day.year, n.day.month, n.day.day) == todayDay) return n;
  }
  for (final n in nights) {
    if (isNightForDay(n.day, today)) return n;
  }
  return null;
}

/// Nights safe to average: complete, and excluding today's in-progress one.
/// Bases, peak badges, patterns and the §14 questions all read this, so a
/// partial night can never pull a baseline down.
List<SleepDaySummary> averageableNights(
  List<SleepDaySummary> nights, {
  DateTime? now,
  RingHistory? history,
}) {
  final today = now ?? DateTime.now();
  return [
    for (final n in nights)
      if (sleepNightStatus(n, now: n.day, history: history) !=
              SleepNightStatus.incomplete &&
          DateTime(n.day.year, n.day.month, n.day.day) !=
              DateTime(today.year, today.month, today.day))
        n,
  ];
}

// ── A reading taken by hand (item 133) ───────────────────────────────────

/// One reading the ring sent during a measurement the person started.
///
/// Item 133: "New reading" used to count as a success whenever the app
/// already held *any* value for the vital, and printed that value, or for
/// blood pressure a placeholder `1` as "1.0 mmHg". This is only ever built
/// from the event the ring sent during this measurement.
@immutable
class CapturedReading {
  const CapturedReading({
    required this.kind,
    required this.value,
    required this.text,
    required this.at,
    this.from,
    this.until,
  });

  final VitalsMetricKind kind;

  /// The number the list and the chart plot (systolic for blood pressure).
  final double value;

  /// As the top of the screen writes it: `118/78`, `72`, `36.4`.
  final String text;
  final DateTime at;

  /// When it was asked for, on a reading taken by hand.
  final DateTime? from;

  /// The latest time a ring's own record of it can have.
  final DateTime? until;

  CapturedReading takenBetween(DateTime? from, DateTime until) =>
      CapturedReading(
        kind: kind,
        value: value,
        text: text,
        at: at,
        from: from,
        until: until,
      );

  Map<String, Object> toJson() => {
        'kind': kind.name,
        'value': value,
        'text': text,
        'at': at.millisecondsSinceEpoch,
        'from': ?from?.millisecondsSinceEpoch,
        'until': ?until?.millisecondsSinceEpoch,
      };

  static CapturedReading? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = VitalsMetricKind.values
        .where((k) => k.name == raw['kind'])
        .firstOrNull;
    final value = raw['value'];
    final text = raw['text'];
    final at = raw['at'];
    final from = raw['from'];
    final until = raw['until'];
    if (kind == null || value is! num || text is! String || at is! int) {
      return null;
    }
    return CapturedReading(
      kind: kind,
      value: value.toDouble(),
      text: text,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      from: from is int ? DateTime.fromMillisecondsSinceEpoch(from) : null,
      until: until is int ? DateTime.fromMillisecondsSinceEpoch(until) : null,
    );
  }
}

/// The vital that a measurement of [type] is about.
VitalsMetricKind? metricMeasuredBy(
  DeviceAppControlMeasureHealthDataType type,
) =>
    switch (type) {
      DeviceAppControlMeasureHealthDataType.heartRate =>
        VitalsMetricKind.heartRate,
      DeviceAppControlMeasureHealthDataType.bloodOxygen => VitalsMetricKind.spo2,
      DeviceAppControlMeasureHealthDataType.bloodPressure =>
        VitalsMetricKind.bloodPressure,
      DeviceAppControlMeasureHealthDataType.bodyTemperature =>
        VitalsMetricKind.temperature,
      DeviceAppControlMeasureHealthDataType.hrv => VitalsMetricKind.hrv,
      DeviceAppControlMeasureHealthDataType.bloodGlucose =>
        VitalsMetricKind.glucose,
      _ => null,
    };

/// The reading in a measurement event from the ring, if it carries one
/// that passes the same plausibility gates the screens use. Null when the
/// ring sent nothing for [type] (a loose ring sends zeros).
CapturedReading? capturedReadingFrom(
  Map<dynamic, dynamic> map,
  DeviceAppControlMeasureHealthDataType type, {
  DateTime? at,
}) {
  final when = at ?? readingTakenAt(map) ?? DateTime.now();
  CapturedReading whole(VitalsMetricKind kind, int v) => CapturedReading(
        kind: kind,
        value: v.toDouble(),
        text: '$v',
        at: when,
      );
  switch (type) {
    case DeviceAppControlMeasureHealthDataType.heartRate:
      final v = plausibleHeartRate(
        liveInt(map['deviceRealHeartRate'], const ['heartRate', 'value']) ??
            readInt(map['deviceRealSport'], const ['heartRate']),
      );
      return v == null ? null : whole(VitalsMetricKind.heartRate, v);
    case DeviceAppControlMeasureHealthDataType.bloodOxygen:
      final v = plausibleSpo2(
        liveInt(map['deviceRealBloodOxygen'], const ['bloodOxygen', 'value']),
      );
      return v == null ? null : whole(VitalsMetricKind.spo2, v);
    case DeviceAppControlMeasureHealthDataType.hrv:
      final v = plausibleHrv(
        liveInt(map['deviceRealHRV'], const ['hrv', 'value']) ??
            liveInt(map['deviceRealECGAlgorithmHRV'], const ['hrv', 'value']),
      );
      return v == null ? null : whole(VitalsMetricKind.hrv, v);
    case DeviceAppControlMeasureHealthDataType.bodyTemperature:
      final v = validTemperature(
        liveDouble(map['deviceRealTemperature'], const ['temperature', 'value']),
      );
      return v == null
          ? null
          : CapturedReading(
              kind: VitalsMetricKind.temperature,
              value: v,
              text: v.toStringAsFixed(1),
              at: when,
            );
    case DeviceAppControlMeasureHealthDataType.bloodPressure:
      final text =
          plausibleBloodPressure(pressureText(map['deviceRealBloodPressure']));
      final systolic = int.tryParse(text?.split('/').first ?? '');
      return text == null || systolic == null
          ? null
          : CapturedReading(
              kind: VitalsMetricKind.bloodPressure,
              value: systolic.toDouble(),
              text: text,
              at: when,
            );
    case DeviceAppControlMeasureHealthDataType.bloodGlucose:
      final v = plausibleGlucose(
        liveDouble(map['deviceRealBloodGlucose'], const ['bloodGlucose', 'value']),
      );
      return v == null
          ? null
          : CapturedReading(
              kind: VitalsMetricKind.glucose,
              value: v,
              text: v.toStringAsFixed(1),
              at: when,
            );
    default:
      return null;
  }
}

/// How long after a reading a PRANA's record of it can be dated.
const Duration kSavedAfterReading = Duration(minutes: 1);

/// Whether a record from [time] is the ring's own of a reading taken by hand
/// at [at], asked for at [from] and over by [until]. One the ring took by
/// itself shortly before or after is another reading. Without [from], from an
/// older version, two minutes either way have to do.
bool isRecordOfReading(
  DateTime time, {
  required DateTime? from,
  required DateTime at,
  required DateTime? until,
}) =>
    from == null
        ? time.difference(at).inSeconds.abs() <= 120
        : !time.isBefore(from.subtract(const Duration(seconds: 5))) &&
            !time.isAfter(until ?? at.add(kSavedAfterReading));

/// Item 151 (2): what the ring saved for a reading taken by hand, if it did.
CapturedReading? savedReading(
  RingHistory history,
  VitalsMetricKind kind, {
  required DateTime? from,
  required DateTime at,
  required DateTime? until,
}) {
  int distance(VitalHistoryPoint p) => p.time.difference(at).inSeconds.abs();
  final saved = [
    for (final point in vitalHistoryPoints(history, kind))
      if (isRecordOfReading(point.time, from: from, at: at, until: until)) point,
  ];
  if (saved.isEmpty) return null;
  final nearest = saved.reduce((a, b) => distance(b) <= distance(a) ? b : a);
  return CapturedReading(
    kind: kind,
    value: nearest.value,
    // As the list writes it, without the unit.
    text: nearest.label.split(' ').first,
    at: nearest.time,
    from: from,
    until: until,
  );
}

/// The ring's stored points with the readings taken by hand added, for the
/// list on a vital's screen. A hand reading the ring also stored is not shown
/// twice. Newest last, like the ring's points.
List<VitalHistoryPoint> withCapturedReadings(
  List<VitalHistoryPoint> points,
  Iterable<CapturedReading> readings, {
  required String unit,
}) {
  final extra = <VitalHistoryPoint>[
    for (final r in readings)
      if (!points.any(
        (p) =>
            isRecordOfReading(p.time, from: r.from, at: r.at, until: r.until),
      ))
        VitalHistoryPoint(
          time: r.at,
          value: r.value,
          label: unit.isEmpty ? r.text : '${r.text} $unit',
        ),
  ];
  if (extra.isEmpty) return points;
  return [...points, ...extra]..sort((a, b) => a.time.compareTo(b.time));
}

/// Item 142: per metric, the last reading taken in the half hour before
/// [start] and the first in the half hour after [end]. A sauna practice runs
/// with the ring off, so these are its only numbers.
({
  Map<VitalsMetricKind, CapturedReading> before,
  Map<VitalsMetricKind, CapturedReading> after,
}) readingsAround(
  Iterable<CapturedReading> all, {
  required DateTime start,
  required DateTime end,
  Duration window = const Duration(minutes: 30),
}) {
  final before = <VitalsMetricKind, CapturedReading>{};
  final after = <VitalsMetricKind, CapturedReading>{};
  for (final r in all) {
    if (!r.at.isAfter(start) && start.difference(r.at) <= window) {
      final seen = before[r.kind];
      if (seen == null || r.at.isAfter(seen.at)) before[r.kind] = r;
    } else if (!r.at.isBefore(end) && r.at.difference(end) <= window) {
      final seen = after[r.kind];
      if (seen == null || r.at.isBefore(seen.at)) after[r.kind] = r;
    }
  }
  return (before: before, after: after);
}
