import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/theme/app_theme.dart';

void main() {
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
}
