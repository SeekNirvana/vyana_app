/// Heart rate in a practice, for a ring that takes repeated readings rather
/// than streaming.
///
/// PRANA's last value is a live one, so a practice can save it every second.
/// Doing that with a ring that reads now and then would save one old reading
/// hundreds of times as if each were new. Here a reading counts once, at the
/// time it was taken, and stops being live after [kLiveHeartRateFor].
library;

import 'dart:math' as math;

/// How long a reading stands for "now".
const Duration kLiveHeartRateFor = Duration(seconds: 10);

typedef HeartRateReading = ({DateTime at, int bpm});

/// Whether a reading taken at [at] still says what the heart is doing.
bool isLiveReading(DateTime at, DateTime now) =>
    now.difference(at) <= kLiveHeartRateFor;

/// "40 s ago", "3 min ago", for a reading that is no longer live.
String readingAgeLabel(Duration age) {
  if (age.inSeconds < 60) return '${math.max(0, age.inSeconds)} s ago';
  if (age.inMinutes < 60) return '${age.inMinutes} min ago';
  return '${age.inHours} h ago';
}

class PracticeHeartRate {
  final List<HeartRateReading> _taken = [];
  HeartRateReading? _last;

  /// Every reading of this practice, oldest first.
  List<HeartRateReading> get taken => List.unmodifiable(_taken);

  /// The newest reading, which may be from before the practice began.
  HeartRateReading? get last => _last;

  /// Shows a reading from before the practice without counting it in it.
  void seed(HeartRateReading? before) {
    if (before != null && _last == null) _last = before;
  }

  /// Adds a reading. False when it is one already held, or older than the
  /// newest: the ring repeating itself is not a new reading.
  bool add(HeartRateReading reading) {
    final newest = _taken.isEmpty ? null : _taken.last;
    if (newest != null && !reading.at.isAfter(newest.at)) return false;
    _taken.add(reading);
    _last = reading;
    return true;
  }

  int? liveAt(DateTime now) {
    final last = _last;
    return last != null && isLiveReading(last.at, now) ? last.bpm : null;
  }

  /// How old the newest reading is, once it is no longer live.
  Duration? staleAgeAt(DateTime now) {
    final last = _last;
    if (last == null || isLiveReading(last.at, now)) return null;
    return now.difference(last.at);
  }

  void clear() {
    _taken.clear();
    _last = null;
  }
}

/// Seconds in each of five zones, counting only the time each reading was
/// live. The gaps between readings belong to no zone.
List<int> liveZoneSeconds(
  List<HeartRateReading> readings, {
  required DateTime end,
  required int Function(int bpm) zoneOf,
}) {
  final zones = List<int>.filled(5, 0);
  for (var i = 0; i < readings.length; i++) {
    final until = i + 1 < readings.length ? readings[i + 1].at : end;
    final seconds = until
        .difference(readings[i].at)
        .inSeconds
        .clamp(0, kLiveHeartRateFor.inSeconds);
    final zone = zoneOf(readings[i].bpm);
    if (zone >= 0 && zone < zones.length) zones[zone] += seconds;
  }
  return zones;
}
