import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/services/device_capability_service.dart';
import 'package:vyana/src/services/guide_model_manager.dart';
import 'package:vyana/src/services/guide_voice_service.dart';
import 'package:vyana/src/services/on_device_models.dart';
import 'package:vyana/src/theme/app_theme.dart';

/// A phone Nova's model cannot run on.
class _OldPhone extends GuideModelManager {
  @override
  bool get runtimeAvailable => false;
}

class _NewPhone extends GuideModelManager {}

void main() {
  group('which phones run Nova themselves', () {
    test('Android 11 and newer, 64-bit ARM', () {
      bool runs(int sdk, List<String> abis) =>
          DeviceCapabilityService.runsModel(sdk: sdk, abis: abis);
      expect(runs(30, ['arm64-v8a']), isTrue);
      expect(runs(36, ['arm64-v8a']), isTrue);
      expect(runs(29, ['arm64-v8a']), isFalse);
      expect(runs(28, ['arm64-v8a']), isFalse);
      expect(runs(36, ['x86_64']), isFalse);
      expect(runs(36, const []), isFalse);
    });

    test('an older phone never counts the model as ready', () {
      expect(_OldPhone().modelReady, isFalse);
    });
  });

  group('Nova setup', () {
    late VyanaDatabase db;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = VyanaDatabase(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    Future<void> open(WidgetTester tester, GuideModelManager manager) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            guideModelManagerProvider.overrideWith((ref) => manager),
            guideVoiceServiceProvider.overrideWith(
              (ref) => GuideVoiceService(modelManager: manager, db: db),
            ),
          ],
          child: MaterialApp(
            theme: VyanaTheme.light(),
            home: const AiSetupScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('an older phone is told why, and offered no download',
        (tester) async {
      await open(tester, _OldPhone());
      expect(find.text(kModelNeedsNewerAndroid), findsOneWidget);
      expect(find.text('Needs Android 11 or newer'), findsOneWidget);
      expect(find.textContaining('Install Gemma'), findsNothing);
      expect(find.text('Your own endpoint'), findsOneWidget);
    });

    testWidgets('any other phone is offered it as before', (tester) async {
      await open(tester, _NewPhone());
      expect(find.text(kModelNeedsNewerAndroid), findsNothing);
      expect(find.textContaining('Install Gemma'), findsOneWidget);
    });
  });
}
