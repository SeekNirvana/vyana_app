import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/ring/ring_identity.dart';
import 'package:vyana/src/ring/ring_kind.dart';

/// v1.2.0: two kinds of ring, and telling one ring from another.
void main() {
  // Exactly what v1.1.9 writes: no kind.
  const savedByV119 = '{"name":"Leena 015A","address":"08:00:00:00:01:5A",'
      '"macAddress":"08:00:00:00:01:5A",'
      '"deviceIdentifier":"08:00:00:00:01:5A","deviceId":"15",'
      '"deviceType":"Ring","rssi":-58,"batteryPower":74,'
      '"batteryStatus":"normal","firmwareVersion":"1.08",'
      '"lastSeenAt":"2026-12-20T08:12:00.000",'
      '"lastConnectedAt":"2026-12-20T08:12:00.000"}';

  group('the kind of a saved ring', () {
    test('a ring saved by v1.1.9 is a PRANA, and loses nothing', () async {
      SharedPreferences.setMockInitialValues({
        'vyana.paired_prana_ring': savedByV119,
      });
      final ring = await PranaRingStore.load();
      expect(ring!.kind, RingKind.prana);
      expect(ring.modelName, 'PRANA');
      expect(ring.displayName, 'Leena 015A');

      final again = ring.toJson();
      expect(again.remove('kind'), 'prana');
      expect(again, jsonDecode(savedByV119));
    });

    test('a SVARA stays one through a save, a copy and a refresh', () {
      final ring = SavedPranaRing.fromDevice(
        {'macAddress': '08:00:00:00:02:01'},
        kind: RingKind.svara,
      );
      final loaded = SavedPranaRing.fromJson(
        Map<String, dynamic>.from(jsonDecode(jsonEncode(ring.toJson())) as Map),
      );
      expect(loaded.kind, RingKind.svara);
      expect(loaded.displayName, 'SVARA ring');
      expect(loaded.copyWith(name: 'Mine').kind, RingKind.svara);
      expect(
        SavedPranaRing.fromDevice({'name': 'x'}, previous: loaded).kind,
        RingKind.svara,
      );
    });

    test('a kind this build does not know is read as a PRANA', () {
      expect(RingKind.fromId('later'), RingKind.prana);
      expect(RingKind.fromId(null), RingKind.prana);
    });
  });

  group('is it the same ring', () {
    RingIdentity ring({String? mac, String? handle, RingKind? kind}) =>
        RingIdentity(kind: kind ?? RingKind.prana, mac: mac, handle: handle);

    test('the MAC address decides, however it is written', () {
      final a = ring(mac: '08:00:00:00:01:5a');
      expect(a.compareTo(ring(mac: '08000000015A')), RingMatch.same);
      expect(
        a.compareTo(ring(mac: '08:00:00:00:01:5B')),
        RingMatch.different,
      );
    });

    test('an iPhone handle proves sameness, never difference', () {
      const one = '6F1D2B1C-0000-4000-8000-000000000001';
      const two = '6F1D2B1C-0000-4000-8000-000000000002';
      expect(ring(handle: one).compareTo(ring(handle: one)), RingMatch.same);
      expect(
        ring(handle: one).compareTo(ring(handle: two)),
        RingMatch.unknown,
      );
    });

    test('another kind is another ring', () {
      expect(
        ring(mac: '08:00:00:00:01:5A').compareTo(
          ring(mac: '08:00:00:00:01:5A', kind: RingKind.svara),
        ),
        RingMatch.different,
      );
    });

    test('placeholder addresses say nothing', () {
      for (final mac in ['00:00:00:00:00:00', '02:00:00:00:00:00']) {
        expect(ring(mac: mac).mac, isNull, reason: mac);
      }
    });

    test('the device number is not taken for proof', () {
      // It can be the model's number, the same on every ring of the model.
      final a = SavedPranaRing.fromJson(const {
        'deviceId': '15',
        'macAddress': '08:00:00:00:01:5A',
      });
      final b = SavedPranaRing.fromJson(const {
        'deviceId': '15',
        'macAddress': '08:00:00:00:01:5B',
      });
      expect(a.identity.compareTo(b.identity), RingMatch.different);
    });
  });
}
