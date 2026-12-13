import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/theme/app_theme.dart';

Widget _host({bool reduceMotion = false}) => MaterialApp(
      theme: VyanaTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: const Scaffold(
          body: SingleChildScrollView(child: PairingWalkthrough()),
        ),
      ),
    );

void main() {
  test('each step gets a third of the loop', () {
    expect(pairingStepAt(0), 0);
    expect(pairingStepAt(0.34), 1);
    expect(pairingStepAt(0.7), 2);
    expect(pairingStepAt(1), 2);
  });

  testWidgets('the walkthrough loops and lists all three steps', (tester) async {
    await tester.pumpWidget(_host());
    for (final step in kPairingSteps) {
      expect(find.text(step), findsOneWidget);
    }
    // It keeps animating: a settle would never finish.
    await tester.pump(const Duration(seconds: 4));
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion it holds still', (tester) async {
    await tester.pumpWidget(_host(reduceMotion: true));
    await tester.pumpAndSettle();
    expect(find.text('Got it'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the pairing screen offers it and shows it once', () {
    final src = File('lib/src/scan_screen.dart').readAsStringSync();
    expect(src, contains("label: 'How to pair'"));
    expect(src, contains('kPairingWalkthroughSeenKey'));
  });
}
