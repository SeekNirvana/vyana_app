import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/ring/ring_kind.dart';
import 'package:vyana_sdk/vyana_sdk.dart' hide RingKind;

import 'support/temp_folder.dart';

class _NoRing extends RingRepository {
  @override
  Future<void> initialize(
    void Function(dynamic event) onEvent, {
    SavedPranaRing? savedRing,
  }) async {}
  @override
  Future<bool> isConnected() async => false;
  @override
  Future<int?> bluetoothState() async => BluetoothState.off;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Issue 14: turning the background service off during ring setup locked its
/// switch in Ring data for good.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  runInTempFolder();

  Future<RingController> open() async {
    final c = RingController(repository: _NoRing());
    addTearDown(c.dispose);
    await c.initialize();
    return c;
  }

  Future<void> paired([Map<String, Object> saved = const {}]) async {
    SharedPreferences.setMockInitialValues(saved);
    await PranaRingStore.save(SavedPranaRing.fromDevice(
      const {'macAddress': '08:00:00:00:01:5A'},
      kind: RingKind.prana,
    ));
  }

  test('off during setup can be turned on and off afterwards', () async {
    await paired();
    final c = await open();
    await c.completeRingOnboarding(enableForegroundService: false);
    expect(c.foregroundServiceEnabled, isFalse);

    await c.setForegroundServiceEnabled(true);
    expect(c.foregroundServiceEnabled, isTrue);
    expect((await open()).foregroundServiceEnabled, isTrue);

    await c.setForegroundServiceEnabled(false);
    expect((await open()).foregroundServiceEnabled, isFalse);
  });

  test('whoever v1.2.0 locked out stays off, and can turn it on', () async {
    await paired();
    final before = await open();
    await before.completeRingOnboarding(enableForegroundService: false);
    // What v1.2.0 wrote next to it.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('foreground_service_allowed_v1', false);

    final c = await open();
    expect(c.foregroundServiceEnabled, isFalse);
    await c.setForegroundServiceEnabled(true);
    expect((await open()).foregroundServiceEnabled, isTrue);
  });
}
