import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';

/// Item 141: the sitting-still nudge's rules.
void main() {
  final now = DateTime(2026, 12, 13, 15);
  bool due({
    DateTime? at,
    int steps = 40,
    bool lastNight = true,
    bool todayRead = true,
    bool practice = false,
    DateTime? practiceEnded,
    bool charging = false,
    DateTime? lastHr,
    List<DateTime> shown = const [],
    DateTime? quietFrom,
    DateTime? syncedAt,
  }) {
    final t = at ?? now;
    return sitStillNudgeDue(
      now: t,
      syncedAt: syncedAt ?? t.subtract(const Duration(minutes: 1)),
      stepsLastTwoHours: steps,
      lastNightSynced: lastNight,
      todayReadExists: todayRead,
      practiceActive: practice,
      practiceEndedAt: practiceEnded,
      charging: charging,
      lastHrAt: lastHr ?? t.subtract(const Duration(minutes: 10)),
      shown: shown,
      quietFrom: quietFrom,
    );
  }

  test('fewer than 100 steps in two hours, up and wearing the ring', () {
    expect(due(), isTrue);
    expect(due(steps: 100), isFalse);
  });

  test('only when the person is up, and only until 21:00', () {
    expect(due(lastNight: false), isFalse);
    expect(due(todayRead: false), isFalse);
    expect(due(at: DateTime(2026, 12, 13, 21)), isFalse);
    expect(due(at: DateTime(2026, 12, 13, 20, 59)), isTrue);
  });

  test('never in or just after a practice, on the charger, or ring off', () {
    expect(due(practice: true), isFalse);
    expect(due(practiceEnded: now.subtract(const Duration(minutes: 20))),
        isFalse);
    expect(due(practiceEnded: now.subtract(const Duration(minutes: 31))),
        isTrue);
    expect(due(charging: true), isFalse);
    expect(due(lastHr: now.subtract(const Duration(hours: 2))), isFalse);
  });

  test('at most twice a day, quiet for two hours after an answer', () {
    final yesterday = now.subtract(const Duration(days: 1));
    expect(due(shown: [yesterday, yesterday]), isTrue);
    expect(due(shown: [now.subtract(const Duration(hours: 5)),
        now.subtract(const Duration(hours: 3))]), isFalse);
    expect(due(quietFrom: now.subtract(const Duration(minutes: 90))), isFalse);
    expect(due(quietFrom: now.subtract(const Duration(hours: 2))), isTrue);
  });

  test('stale step data decides nothing', () {
    expect(due(syncedAt: now.subtract(const Duration(hours: 1))), isFalse);
  });

  test('steps count each re-sent interval once', () {
    int ts(int minAgo) =>
        now.subtract(Duration(minutes: minAgo)).millisecondsSinceEpoch ~/ 1000;
    final records = [
      {'startTimeStamp': ts(30), 'step': 40},
      {'startTimeStamp': ts(30), 'step': 40}, // the same interval, re-sent
      {'startTimeStamp': ts(90), 'step': 30},
      {'startTimeStamp': ts(180), 'step': 900}, // outside the window
    ];
    expect(
      stepsInWindow(records, now.subtract(const Duration(hours: 2)), now),
      70,
    );
  });
}
