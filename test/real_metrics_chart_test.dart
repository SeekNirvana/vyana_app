import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';

/// Runs the user's real cached ring history through the actual chart code,
/// rather than a reimplementation of it, so a claim about the chart being
/// empty can be checked instead of argued about.
void main() {
  late RingHistory history;
  late DateTime anchor;

  setUpAll(() {
    final raw = File('test/fixtures_real_history.json').readAsStringSync();
    final map = jsonDecode(raw) as Map<String, dynamic>;
    List<dynamic> recs(String key) =>
        (map[key] as List<dynamic>? ?? const []).toList();
    history = RingHistory(
      steps: recs('steps'),
      sleep: recs('sleep'),
      heartRate: recs('heartRate'),
      bloodPressure: recs('bloodPressure'),
      combined: recs('combined'),
      invasive: recs('invasive'),
      sport: recs('sport'),
    );
    // The fixture is a frozen snapshot of real cached history, and
    // readinessSeries() windows back from today. Measure the ranges from
    // the newest night in the snapshot instead, or this starts failing a
    // week after it was captured for reasons that say nothing about the
    // chart.
    anchor = sleepDaySummaries(history.sleep).first.day;
  });

  test('readiness series is populated at 7D / 30D / 90D', () {
    for (final days in [7, 30, 90]) {
      final series = readinessSeries(history, days, now: anchor);
      final values = series.map((e) => e.score).toList();
      final avg = values.isEmpty
          ? null
          : (values.reduce((a, b) => a + b) / values.length).round();
      // ignore: avoid_print
      print('${days}D -> ${series.length} points, avg $avg, '
          'first ${series.isEmpty ? '-' : series.first.day} '
          'last ${series.isEmpty ? '-' : series.last.day}');
      // The chart draws a line only from two points up.
      expect(series.length, greaterThanOrEqualTo(2),
          reason: '${days}D series is too short to draw');
      expect(avg, isNotNull, reason: '${days}D has no average');
    }
  });

  test('the ranges are not all identical', () {
    final week = readinessSeries(history, 7, now: anchor).length;
    final month = readinessSeries(history, 30, now: anchor).length;
    // ignore: avoid_print
    print('7D=$week  30D=$month');
    expect(week, lessThan(month),
        reason: 'the range control is not changing the data');
  });

  test('glucose from the real ring reaches the glucose chart', () {
    final points = vitalHistoryPoints(history, VitalsMetricKind.glucose);
    expect(points, isNotEmpty, reason: 'the ring reports glucose but the chart shows none');
    for (final p in points) {
      expect(p.value, inInclusiveRange(kGlucoseMin, kGlucoseMax)); // never a 0 "no contact" reading
    }
  });

  test('the average shows while today has no score', () {
    String line(MetricsRange range, {int? score, int? average}) =>
        readinessAverageLine(range, score: score, average: average);
    expect(line(MetricsRange.week, average: 74),
        'Weekly average 74 · no read for today');
    expect(line(MetricsRange.month, average: 74),
        '30-day average 74 · no read for today');
    expect(line(MetricsRange.quarter, average: 74),
        '90-day average 74 · no read for today');
    expect(line(MetricsRange.week), 'No weekly average yet');
    expect(line(MetricsRange.month, score: 70), 'No 30-day average yet');
    expect(line(MetricsRange.week, score: 76, average: 72),
        '+4 vs your weekly average');
    expect(line(MetricsRange.week, score: 70, average: 72),
        '−2 vs your weekly average');
  });
}
