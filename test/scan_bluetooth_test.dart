import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/theme/app_theme.dart';
import 'package:vyana_sdk/vyana_sdk.dart';

class _FakeRing extends RingRepository {
  int? state = BluetoothState.off;
  int scans = 0;

  @override
  Future<int?> bluetoothState() async => state;
  @override
  Future<bool> requestEnableBluetooth() async => true;
  @override
  Future<bool> isConnected() async => false;
  @override
  Future<ScanAccess> ensureScanAccess() async => const ScanAccess.granted();
  @override
  Duration get scanDelay => Duration.zero;
  @override
  Future<List<dynamic>> scanDevices({int seconds = 6}) async {
    scans++;
    return const [];
  }
}

void main() {
  testWidgets('looks for rings by itself once Bluetooth is turned on',
      (tester) async {
    SharedPreferences.setMockInitialValues({kPairingWalkthroughSeenKey: true});
    final ring = _FakeRing();
    await tester.pumpWidget(MaterialApp(
      theme: VyanaTheme.light(),
      home: DeviceScanScreen(
        repo: ring,
        selectedDevice: null,
        pairedRing: null,
        connected: false,
        basicInfo: null,
        vitals: const RingVitals(),
        onConnect: (_) async => false,
        onReconnectPaired: () async => false,
        onUnpair: (_) async => null,
        onConnectedDeviceDetected: (_) async {},
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Bluetooth is off'), findsOneWidget);
    expect(ring.scans, 0);

    ring.state = BluetoothState.on;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(ring.scans, 1);
    expect(find.text('Bluetooth is off'), findsNothing);

    // Only once: the screen does not keep scanning.
    await tester.pump(const Duration(seconds: 5));
    expect(ring.scans, 1);
  });
}
