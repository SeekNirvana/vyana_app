import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/theme/app_theme.dart';
import 'package:vyana_sdk/vyana_sdk.dart';

class _FakeRing extends RingRepository {
  int? state = BluetoothState.off;
  int scans = 0;
  List<dynamic> nearby = const [];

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
  Future<RingSyncResult> sync({bool includeSleep = true}) async =>
      throw StateError('nothing to sync');
  @override
  Future<List<dynamic>> scanDevices({int seconds = 6}) async {
    scans++;
    return nearby;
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

  for (final leaves in [true, false]) {
    testWidgets(
        leaves
            ? 'going back during the first sync still leads to setup'
            : 'staying until the first sync is done leads to setup once',
        (tester) async {
      SharedPreferences.setMockInitialValues(
          {kPairingWalkthroughSeenKey: true});
      final ring = _FakeRing()
        ..state = BluetoothState.on
        ..nearby = const [
          {'name': 'Test ring', 'macAddress': '08:00:00:00:01:5A'},
        ];
      final connecting = Completer<bool>();
      final navigator = GlobalKey<NavigatorState>();
      var setups = 0;
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        theme: VyanaTheme.light(),
        home: const Text('Home'),
      ));
      unawaited(navigator.currentState!.push<void>(MaterialPageRoute(
        builder: (_) => DeviceScanScreen(
          repo: ring,
          selectedDevice: null,
          pairedRing: null,
          connected: false,
          basicInfo: null,
          vitals: const RingVitals(),
          onConnect: (_) => connecting.future,
          onReconnectPaired: () async => false,
          onUnpair: (_) async => null,
          onConnectedDeviceDetected: (_) async {},
          onFirstConnected: () => setups++,
        ),
      )));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.tap(find.textContaining('Test ring').first);
      await tester.pump();
      if (leaves) {
        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Home'), findsOneWidget);
      }
      expect(setups, 0);
      connecting.complete(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(setups, 1);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
