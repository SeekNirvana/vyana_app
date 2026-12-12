import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';

/// Item 138: sleep is red only under 7 h, matching "Recommended 7–9 h".
void main() {
  tearDown(() => sleepScoreDurationTarget = const Duration(hours: 8));

  VitalVerdict sleep(double hours) => vitalVerdict(
        kind: VitalsMetricKind.sleep,
        range: kSleepRange,
        value: hours,
      );

  test('7 h 40 m is green, 6 h 30 m is red', () {
    expect(sleep(7 + 40 / 60).quality, 'good');
    expect(sleep(6.5).quality, 'poor');
    expect(sleepRedBelowHours(), 7);
  });

  test('a shorter personal target lowers the line, never raises it', () {
    sleepScoreDurationTarget = const Duration(hours: 6, minutes: 30);
    expect(sleepRedBelowHours(), 6.5);
    expect(sleep(6.75).quality, 'good');
    sleepScoreDurationTarget = const Duration(hours: 9);
    expect(sleepRedBelowHours(), 7);
  });
}
