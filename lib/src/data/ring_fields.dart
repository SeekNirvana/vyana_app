/// Which parts of a practice came from the ring.
///
/// A practice belongs to the person: its time, route and distance stay when
/// the ring that measured it is replaced. What the ring read during it does
/// not. Clearing a ring's data and restoring another ring's backup both use
/// this, so they cannot disagree about which is which.
library;

import 'dart:convert';

/// `samples` columns the ring filled. The others are the phone's GPS and the
/// time, which stay: an unfinished practice is closed at its last sample.
const List<String> kRingSampleColumns = [
  'heart_rate',
  'spo2',
  'hrv',
  'stress_pressure',
  'temperature',
  'steps',
  'ring_distance',
  'ring_calories',
  'source_quality',
];

/// Keys of a practice's summary that came from the ring.
const List<String> kRingSummaryKeys = [
  'avgHr',
  'maxHr',
  'minHr',
  'zones',
  'recovery',
  'steps',
  'samples',
];

/// [summaryJson] without the ring's readings. One that cannot be read goes
/// entirely: nothing can use it, and it cannot be shown to hold none.
String? summaryWithoutRingReadings(String? summaryJson) {
  if (summaryJson == null || summaryJson.isEmpty) return summaryJson;
  try {
    final decoded = jsonDecode(summaryJson);
    if (decoded is! Map) return null;
    final kept = Map<String, dynamic>.from(decoded)
      ..removeWhere((key, _) => kRingSummaryKeys.contains(key));
    return jsonEncode(kept);
  } on Object {
    return null;
  }
}

/// Whether [summaryJson] holds anything the ring read.
bool summaryHasRingReadings(String? summaryJson) {
  if (summaryJson == null || summaryJson.isEmpty) return false;
  try {
    final decoded = jsonDecode(summaryJson);
    return decoded is Map &&
        const ['avgHr', 'steps'].any((key) => decoded[key] != null);
  } on Object {
    return false;
  }
}
