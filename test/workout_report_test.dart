import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';

/// Item 137: the workout report counts every second, with zones from age.
void main() {
  test('a 20-minute session with a hard middle reports the hard minutes', () {
    final hrs = [
      ...List.filled(300, 110), // easy start
      ...List.filled(600, 165), // hard middle
      ...List.filled(300, 105), // easy end, the last 4 minutes and more
    ];
    final r = hrSessionStats(hrs);
    expect(r.max, 165);
    expect(r.zones[4], 600, reason: 'the hard 10 minutes are in Z5');
    expect(r.zones.reduce((a, b) => a + b), 1200);
    expect(r.avg, ((300 * 110 + 600 * 165 + 300 * 105) / 1200).round());
    expect(r.recovery, 60);
  });

  test('zones come from age when one is set', () {
    // Age 40: max 180, bands at 108/126/144/162.
    expect(hrZoneIndex(100, age: 40), 0);
    expect(hrZoneIndex(120, age: 40), 1);
    expect(hrZoneIndex(140, age: 40), 2);
    expect(hrZoneIndex(150, age: 40), 3);
    expect(hrZoneIndex(170, age: 40), 4);
    // Without an age, the fixed bands stay.
    expect(hrZoneIndex(110), 1);
    expect(hrZoneIndex(-1), -1);
  });

  test('no readings, no numbers', () {
    final r = hrSessionStats(const []);
    expect(r.max, isNull);
    expect(r.zones, [0, 0, 0, 0, 0]);
  });
}
