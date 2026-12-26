import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';

/// Item 62 — telling a real change from a two-second poll.
///
/// The connection poll runs every two seconds and reached the foreground
/// service every time: check notification permission, request it if
/// denied, read whether the service is running, reset the repeat interval.
/// Four platform calls for a state that had almost never changed — and a
/// twenty-minute heartbeat whose timer was restarted before it could fire.
void main() {
  group('nothing changed means nothing to do', () {
    test('two identical intents are equal', () {
      const a = ForegroundServiceIntent(shouldRun: true, intervalMinutes: 20);
      const b = ForegroundServiceIntent(shouldRun: true, intervalMinutes: 20);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('turning the service off is a change', () {
      expect(
        const ForegroundServiceIntent(shouldRun: true, intervalMinutes: 20),
        isNot(const ForegroundServiceIntent(
            shouldRun: false, intervalMinutes: 20)),
      );
    });

    test('a new sync interval is a change', () {
      // The one case that must still reach the platform: the heartbeat
      // cadence someone chose has to be applied.
      expect(
        const ForegroundServiceIntent(shouldRun: true, intervalMinutes: 20),
        isNot(const ForegroundServiceIntent(
            shouldRun: true, intervalMinutes: 60)),
      );
    });

    test('it can be held in a set, so repeats collapse', () {
      // Built from a list so the duplicate is the thing under test
      // rather than something the analyser can object to in a literal.
      const polls = <ForegroundServiceIntent>[
        ForegroundServiceIntent(shouldRun: true, intervalMinutes: 20),
        ForegroundServiceIntent(shouldRun: true, intervalMinutes: 20),
        ForegroundServiceIntent(shouldRun: true, intervalMinutes: 60),
      ];
      expect(polls.toSet(), hasLength(2));
    });
  });

  group('unpairing stops the service', () {
    // As the plugin does it: every order starts the service again, which then
    // reads the newest one.
    late String newest;
    late bool running;
    late int asked;

    setUp(() {
      newest = 'start';
      running = true;
      asked = 0;
    });

    void deliver() {
      if (newest == 'stop') running = false;
    }

    Future<void> stop({void Function()? overtakenBy, Duration? settle}) =>
        RingForegroundService.stopUntilStopped(
          settle: settle ?? Duration.zero,
          isRunning: () async => running,
          askToStop: () async {
            asked++;
            newest = 'stop';
            overtakenBy?.call();
            deliver();
          },
        );

    test('once is enough when nothing gets in between', () async {
      await stop();
      expect(running, isFalse);
      expect(asked, 1);
    });

    test('it is told again when an update took the place of the order',
        () async {
      await stop(overtakenBy: () {
        if (asked == 1) newest = 'update';
      });
      expect(running, isFalse);
      expect(asked, 2);
    });

    test('an update on its way lands before the order to stop', () async {
      Future<void>.delayed(const Duration(milliseconds: 5), () {
        newest = 'update';
      });
      await stop(settle: const Duration(milliseconds: 40));
      expect(running, isFalse);
      expect(newest, 'stop');
      expect(asked, 1);
    });

    test('it gives up after three, and leaves a stopped one alone', () async {
      await stop(overtakenBy: () => newest = 'update');
      expect(asked, 3);
      running = false;
      await stop();
      expect(asked, 3);
    });
  });
}
