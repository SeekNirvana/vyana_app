import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';

/// Item 142: the sauna practices run with the ring off.
void main() {
  test('the three sauna practices are ring-off; cold plunge is not', () {
    for (final id in ['sauna', 'saunaCold', 'saunaSwim']) {
      final a = activityById(id)!;
      expect(isRingOffPractice(a), isTrue, reason: id);
      expect(howStepsFor(a).first, kRingOffCard, reason: id);
      // The card says "no heart rate"; everything else must not mention it.
      final copy =
          [a.blurb, a.coaching, ...a.track, ...a.how.skip(1)].join(' ');
      expect(copy, isNot(matches(RegExp(r'heart rate|\bHR\b|timer'))),
          reason: '$id must not promise heart rate or a timer');
    }
    expect(isRingOffPractice(activityById('coldPlunge')), isFalse);
  });

  test('the start card: ring off then safety for sauna; safety for plunge',
      () {
    final sauna = activityById('sauna')!;
    final plunge = activityById('coldPlunge')!;
    expect(heatColdStartCard(sauna),
        '$kRingOffCard\n\n${heatColdSafetyFor(sauna)}');
    expect(heatColdStartCard(plunge), heatColdSafetyFor(plunge));
    expect(howStepsFor(sauna).take(2),
        [kRingOffCard, heatColdSafetyFor(sauna)]);
    expect(howStepsFor(plunge).first, heatColdSafetyFor(plunge));
    expect(heatColdStartCard(activityById('breathwork')!), isNull);
  });

  test('all four heat and cold practices carry the safety line', () {
    String safety(String id) => heatColdSafetyFor(activityById(id)!)!;
    for (final id in ['sauna', 'coldPlunge', 'saunaCold', 'saunaSwim']) {
      expect(safety(id), startsWith('Heat and cold put real strain'));
    }
    expect(safety('coldPlunge'), endsWith('Never plunge alone.'));
    expect(safety('saunaCold'), endsWith('Never plunge alone.'));
    expect(safety('saunaSwim'), endsWith('Never swim alone.'));
    expect(safety('sauna'), endsWith('stop if you feel unwell.'));
    expect(heatColdSafetyFor(activityById('breathwork')!), isNull);
  });

  test('before and after: the nearest reading on each side, within 30 min',
      () {
    final start = DateTime(2026, 12, 13, 18);
    final end = DateTime(2026, 12, 13, 18, 40);
    CapturedReading hr(int v, DateTime at) => CapturedReading(
        kind: VitalsMetricKind.heartRate, value: v.toDouble(), text: '$v', at: at);
    final (:before, :after) = readingsAround([
      hr(60, start.subtract(const Duration(minutes: 50))), // too early
      hr(64, start.subtract(const Duration(minutes: 20))),
      hr(66, start.subtract(const Duration(minutes: 5))), // nearest before
      hr(70, start.add(const Duration(minutes: 10))), // during: ignored
      hr(88, end.add(const Duration(minutes: 3))), // nearest after
      hr(80, end.add(const Duration(minutes: 20))),
    ], start: start, end: end);
    expect(before[VitalsMetricKind.heartRate]!.text, '66');
    expect(after[VitalsMetricKind.heartRate]!.text, '88');
  });
}
