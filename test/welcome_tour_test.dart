import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/theme/app_theme.dart';

/// Item 143: the welcome tour's first three screens.
void main() {
  Future<void> open(WidgetTester tester, {bool replay = false}) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: VyanaTheme.light(),
      home: WelcomeTourScreen(replay: replay),
    ));
    await tester.pump();
  }

  testWidgets('three screens in order, then it hands over to the profile',
      (tester) async {
    await open(tester);
    expect(find.text('1 OF 5'), findsOneWidget);
    expect(find.text('Welcome to Vyana'), findsOneWidget);
    expect(find.textContaining('I have a backup'), findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Wear it snug, day and night'), findsOneWidget);
    expect(find.text('2 OF 5'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Five tabs and a guide'), findsOneWidget);
  });

  testWidgets('the replay counts three and offers no restore', (tester) async {
    await open(tester, replay: true);
    expect(find.text('1 OF 3'), findsOneWidget);
    expect(find.textContaining('I have a backup'), findsNothing);
  });

  const chargerNote = 'Keep your ring on its charger until setup is done.';

  testWidgets('first-open setup says to keep the ring on its charger',
      (tester) async {
    firstSetupActive.value = true;
    addTearDown(() => firstSetupActive.value = false);
    await open(tester);
    expect(find.text(chargerNote), findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text(chargerNote), findsOneWidget);

    // Reaching Home ends setup, and the note goes with it.
    firstSetupActive.value = false;
    await tester.pump();
    expect(find.text(chargerNote), findsNothing);
  });

  testWidgets('the replay from You has no charger note', (tester) async {
    await open(tester, replay: true);
    expect(find.text(chargerNote), findsNothing);
  });

  test('Help opens the website guide', () {
    expect(kHelpUrl, 'https://seeknirvana.com/help?utm_source=vyana_app');
  });
}
