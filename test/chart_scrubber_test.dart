import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana_sdk/vyana_sdk.dart' show SleepType;
import 'package:vyana/src/services/nova_budget.dart';
import 'package:vyana/src/theme/app_theme.dart';

Widget _chart(List<int> values, {ValueChanged<int>? onAsk}) => MaterialApp(
      theme: VyanaTheme.light(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.only(top: 140),
          child: Column(children: [
            SizedBox(
              width: 300,
              height: 90,
              child: ChartScrubber(
                count: values.length,
                color: Colors.green,
                pointAt: (i, size) => Offset(i * size.width / 3, 45),
                labelFor: (i) => ('Day ${i + 1}', 'Readiness ${values[i]}'),
                onAsk: onAsk,
                child: const ColoredBox(color: Colors.white),
              ),
            ),
            const SizedBox(height: 200, child: Text('elsewhere')),
          ]),
        ),
      ),
    );

void main() {
  group('Ask Nova from a chart', () {
    final now = DateTime(2026, 12, 15, 18); // a Tuesday

    test('the question carries the number and a day her lookup finds', () {
      expect(
        novaChartQuestion(what: 'Readiness', value: '52', at: DateTime(2026, 12, 15), now: now),
        'My readiness is 52 today. What might explain it?',
      );
      expect(
        novaChartQuestion(
          what: 'Heart rate',
          value: '52 bpm',
          at: DateTime(2026, 12, 14, 2, 30),
          withTime: true,
          now: now,
        ),
        'My heart rate was 52 bpm at 02:30 yesterday. What might explain it?',
      );
    });

    // The bug this guards: a weekday in the question made her lookup pick
    // the latest such weekday, a week off for anything older.
    test("Nova's lookup lands on the chart's own day, however old", () {
      for (final back in [1, 2, 6, 7, 9, 13, 20]) {
        final day = DateTime(2026, 12, 15).subtract(Duration(days: back));
        for (final what in ['Readiness', 'Stress', 'Heart rate', 'SpO2']) {
          final q = novaChartQuestion(
              what: what, value: '72 (stressed)', at: day, withTime: true, now: now);
          final range = novaLookupRangeFor(q, now: now);
          expect(range?.from, day, reason: q);
          expect(range?.to, day, reason: q);
        }
      }
    });

    test('today needs no lookup: the DATA block already has it', () {
      final q = novaChartQuestion(
          what: 'Stress', value: '30 (calm)', at: DateTime(2026, 12, 15, 9), withTime: true, now: now);
      expect(novaLookupRangeFor(q, now: now), isNull);
    });
  });

  testWidgets('letting go keeps the label up with Ask Nova', (tester) async {
    int? asked;
    await tester.pumpWidget(_chart([40, 55, 70, 62], onAsk: (i) => asked = i));
    final chart = tester.getTopLeft(find.byType(ChartScrubber));
    final gesture = await tester.startGesture(chart + const Offset(200, 45));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(find.text('Ask Nova'), findsNothing, reason: 'not while dragging');
    await gesture.up();
    await tester.pump();
    expect(find.text('Readiness 70'), findsOneWidget);

    await tester.tap(find.text('Ask Nova'));
    await tester.pump();
    expect(asked, 2);
    expect(find.textContaining('Readiness'), findsNothing);
  });

  testWidgets('a tap elsewhere puts the pinned label away', (tester) async {
    await tester.pumpWidget(_chart([40, 55, 70, 62], onAsk: (_) {}));
    final chart = tester.getTopLeft(find.byType(ChartScrubber));
    final gesture = await tester.startGesture(chart + const Offset(5, 45));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pump();
    expect(find.text('Ask Nova'), findsOneWidget);
    await tester.tap(find.text('elsewhere'));
    await tester.pump();
    expect(find.text('Ask Nova'), findsNothing);
  });

  test('a finger picks the nearest point', () {
    expect(nearestScrubIndex([0, 100, 200], 40), 0);
    expect(nearestScrubIndex([0, 100, 200], 60), 1);
    expect(nearestScrubIndex([0, 100, 200], 999), 2);
  });

  test('dates read as a weekday, day and month, with time when asked', () {
    final d = DateTime(2026, 12, 15, 7, 5); // a Tuesday
    expect(scrubDateLabel(d), 'Tue 15 Dec');
    expect(scrubDateLabel(d, withTime: true), 'Tue 15 Dec · 07:05');
  });

  testWidgets('hold and drag shows each point; letting go hides it',
      (tester) async {
    final values = [40, 55, 70, 62];
    await tester.pumpWidget(MaterialApp(
      theme: VyanaTheme.light(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.only(top: 120),
          child: SizedBox(
            width: 300,
            height: 90,
            child: ChartScrubber(
              count: values.length,
              color: Colors.green,
              pointAt: (i, size) => Offset(i * size.width / 3, 45),
              labelFor: (i) => ('Day ${i + 1}', 'Readiness ${values[i]}'),
              child: const ColoredBox(color: Colors.white),
            ),
          ),
        ),
      ),
    ));
    expect(find.textContaining('Readiness'), findsNothing);

    final chart = tester.getTopLeft(find.byType(ChartScrubber));
    final gesture = await tester.startGesture(chart + const Offset(5, 45));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(find.text('Readiness 40'), findsOneWidget);

    await gesture.moveTo(chart + const Offset(200, 45));
    await tester.pump();
    expect(find.text('Readiness 70'), findsOneWidget);
    expect(find.text('Day 3'), findsOneWidget);

    await gesture.up();
    await tester.pump();
    expect(find.textContaining('Readiness'), findsNothing);
  });

  testWidgets('the night sleep chart reads the stage under your finger',
      (tester) async {
    final start = DateTime(2026, 6, 2);
    int at(int hours) =>
        start.add(Duration(hours: hours)).millisecondsSinceEpoch ~/ 1000;
    final day = SleepDaySummary(
      day: start,
      windowStart: start,
      windowEnd: start.add(const Duration(hours: 8)),
      sections: const [],
      sessions: const [],
      breakdown: const SleepStageBreakdown(
        deepSeconds: 7200,
        lightSeconds: 21600,
        remSeconds: 0,
        awakeSeconds: 0,
        segmentCount: 2,
      ),
      waveform: [
        SleepWaveSegment(
          startTimeStamp: at(0),
          endTimeStamp: at(2),
          sleepType: SleepType.deepSleep,
          approximate: false,
        ),
        SleepWaveSegment(
          startTimeStamp: at(2),
          endTimeStamp: at(8),
          sleepType: SleepType.lightSleep,
          approximate: false,
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 356, child: SleepWaveform(day: day, height: 184)),
        ),
      ),
    ));

    final chart = tester.getTopLeft(find.byType(ChartScrubber));
    // Deep fills the first quarter of the plot, Light the rest.
    final gesture = await tester.startGesture(chart + const Offset(80, 60));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    expect(find.text('Deep · 2h 0m'), findsOneWidget);

    await gesture.moveTo(chart + const Offset(240, 60));
    await tester.pump();
    expect(find.text('Light · 6h 0m'), findsOneWidget);

    await gesture.up();
    await tester.pump();
    expect(find.text('Ask Nova'), findsOneWidget);
  });

  testWidgets('a sideways drag reads the chart without holding first',
      (tester) async {
    final values = [40, 55, 70, 62];
    await tester.pumpWidget(MaterialApp(
      theme: VyanaTheme.light(),
      home: Scaffold(
        body: ListView(
          children: [
            const SizedBox(height: 120),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
              width: 300,
              height: 90,
              child: ChartScrubber(
                count: values.length,
                color: Colors.green,
                pointAt: (i, size) => Offset(i * size.width / 3, 45),
                labelFor: (i) => ('Day ${i + 1}', 'Readiness ${values[i]}'),
                child: const ColoredBox(color: Colors.white),
              ),
            ),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    ));
    final chart = tester.getTopLeft(find.byType(ChartScrubber));
    final gesture = await tester.startGesture(chart + const Offset(5, 45));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveTo(chart + const Offset(200, 45));
    await tester.pump();
    expect(find.text('Readiness 70'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(find.textContaining('Readiness'), findsNothing);

    // An up-and-down swipe on the chart still scrolls the page.
    await tester.drag(find.byType(ChartScrubber), const Offset(0, -100));
    await tester.pump();
    expect(tester.getTopLeft(find.byType(ChartScrubber)).dy, lessThan(chart.dy));
    expect(find.textContaining('Readiness'), findsNothing);
  });
}
