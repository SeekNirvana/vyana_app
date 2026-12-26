/// Whose readings are on this phone.
///
/// Vyana holds one ring's readings at a time. When a ring connects, it has to
/// know whether that is the ring the stored readings came from, because a
/// different ring means they are cleared before the first sync.
///
/// Getting it wrong costs something either way: "different" about the same
/// ring deletes a history, "same" about another ring mixes two. So each of
/// those needs proof, and anything else is [RingMatch.unknown], which is
/// asked rather than guessed.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:shared_preferences/shared_preferences.dart';

import 'ring_kind.dart';

/// Where the paired ring is saved. Named for the only ring there was then;
/// renaming it would unpair everyone.
const String kPairedRingKey = 'vyana.paired_prana_ring';

enum RingMatch { same, different, unknown }

/// What tells one ring from another.
@immutable
class RingIdentity {
  const RingIdentity._({required this.kind, this.mac, this.handle});

  factory RingIdentity({
    RingKind kind = RingKind.prana,
    String? mac,
    String? handle,
  }) {
    final cleanMac = _clean(mac);
    final cleanHandle = _clean(handle);
    // Android gives the MAC as the handle too, and older saves kept a MAC
    // only in the address field.
    final realMac = _asMac(cleanMac) ?? _asMac(cleanHandle);
    return RingIdentity._(
      kind: kind,
      mac: realMac,
      handle: cleanHandle == realMac ? null : cleanHandle,
    );
  }

  /// From [SavedPranaRing.identityKey], all that v1.1.x kept about a ring
  /// once it was unpaired. Always a PRANA.
  factory RingIdentity.fromLegacyKey(String key) => RingIdentity(handle: key);

  final RingKind kind;

  /// Twelve hex digits, upper case. The same on every phone. iPhones are not
  /// always given it.
  final String? mac;

  /// The phone's own name for the ring. On iPhone it differs from phone to
  /// phone, so a mismatch proves nothing.
  final String? handle;

  bool get isEmpty => mac == null && handle == null;

  /// The device number in the ring's basic info is not used: it can be the
  /// model's number, shared by every ring of that model.
  RingMatch compareTo(RingIdentity other) {
    if (kind != other.kind) return RingMatch.different;
    if (handle != null && handle == other.handle) return RingMatch.same;
    if (mac != null && other.mac != null) {
      return mac == other.mac ? RingMatch.same : RingMatch.different;
    }
    return RingMatch.unknown;
  }

  /// The same ring, with whatever [newer] knows that this did not.
  RingIdentity mergedWith(RingIdentity newer) => RingIdentity._(
        kind: newer.kind,
        mac: newer.mac ?? mac,
        handle: newer.handle ?? handle,
      );

  Map<String, Object?> toJson() => {
        'kind': kind.id,
        if (mac != null) 'mac': mac,
        if (handle != null) 'handle': handle,
      };

  static RingIdentity? fromJson(Object? json) {
    if (json is! Map) return null;
    final mac = json['mac'];
    final handle = json['handle'];
    return RingIdentity(
      kind: RingKind.fromId(json['kind']),
      mac: mac is String ? mac : null,
      handle: handle is String ? handle : null,
    );
  }

  static String? _clean(String? raw) {
    if (raw == null) return null;
    final clean = raw.toUpperCase().replaceAll(RegExp('[^0-9A-Z]'), '');
    return clean.isEmpty ? null : clean;
  }

  static String? _asMac(String? clean) {
    if (clean == null || !RegExp(r'^[0-9A-F]{12}$').hasMatch(clean)) {
      return null;
    }
    // What a platform reports when it will not say.
    const placeholders = {'000000000000', '020000000000', 'FFFFFFFFFFFF'};
    return placeholders.contains(clean) ? null : clean;
  }

  @override
  bool operator ==(Object other) =>
      other is RingIdentity &&
      other.kind == kind &&
      other.mac == mac &&
      other.handle == handle;

  @override
  int get hashCode => Object.hash(kind, mac, handle);

  @override
  String toString() => 'RingIdentity(${kind.id})';
}

/// The ring, or rings, the readings on this phone came from.
@immutable
class RingDataOwner {
  const RingDataOwner(this.rings, {this.includesUnknown = false, this.since});

  /// Readings from a backup that does not say which ring made them.
  static const unidentified = RingDataOwner([], includesUnknown: true);

  /// One, except on a phone updated from v1.1.x with no ring paired, where
  /// all that is known is which rings were ever set up on it.
  final List<RingIdentity> rings;

  final bool includesUnknown;

  /// When this ring was first paired here. A ring that cannot erase its
  /// history may still hold what it recorded for someone else before then.
  /// Kept when the ring is unpaired and paired again.
  final DateTime? since;

  RingDataOwner withSince(DateTime? since) => RingDataOwner(
        rings,
        includesUnknown: includesUnknown,
        since: since,
      );

  RingMatch compareTo(RingIdentity ring) {
    final matches = [for (final r in rings) r.compareTo(ring)];
    if (matches.contains(RingMatch.same)) return RingMatch.same;
    if (includesUnknown ||
        matches.isEmpty ||
        matches.contains(RingMatch.unknown)) {
      return RingMatch.unknown;
    }
    return RingMatch.different;
  }

  /// Compares two owners, for a backup against this phone.
  RingMatch compareToOwner(RingDataOwner other) {
    if (rings.isEmpty || other.rings.isEmpty) return RingMatch.unknown;
    final matches = [for (final r in other.rings) compareTo(r)];
    if (matches.contains(RingMatch.same)) return RingMatch.same;
    if (other.includesUnknown || matches.contains(RingMatch.unknown)) {
      return RingMatch.unknown;
    }
    return RingMatch.different;
  }

  Map<String, Object?> toJson() => {
        'rings': [for (final r in rings) r.toJson()],
        if (includesUnknown) 'includesUnknown': true,
        if (since != null) 'since': since!.toUtc().toIso8601String(),
      };

  static RingDataOwner? fromJson(Object? json) {
    if (json is! Map) return null;
    final raw = json['rings'];
    return RingDataOwner(
      [
        if (raw is List)
          for (final item in raw)
            if (RingIdentity.fromJson(item) case final ring?)
              if (!ring.isEmpty) ring,
      ],
      includesUnknown: json['includesUnknown'] == true,
      since: switch (json['since']) {
        final String text => DateTime.tryParse(text)?.toLocal(),
        _ => null,
      },
    );
  }
}

/// Where the owner is kept. Unpairing leaves it alone: that is how the same
/// ring is recognised when it comes back.
class RingDataOwnerStore {
  static const key = 'vyana.ring.data_owner_v1';

  static Future<RingDataOwner?> load() async {
    final prefs = await SharedPreferences.getInstance();
    return _decode(prefs.getString(key));
  }

  static Future<void> save(RingDataOwner owner) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(owner.toJson()));
  }

  static Future<void> remove() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }

  static RingDataOwner? _decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return RingDataOwner.fromJson(jsonDecode(raw));
    } on Object {
      return null;
    }
  }
}

/// A switch that has begun clearing. Written before the first deletion and
/// removed after the last, so one the app was closed in the middle of is
/// finished on the next launch.
class RingSwitchMarker {
  static const key = 'vyana.ring.switch_clearing_v1';

  /// The new ring, as [SavedPranaRing.toJson] writes it.
  static Future<Map<String, dynamic>?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on Object {
      // Fall through: the marker itself says a clear was under way.
    }
    return const {};
  }

  static Future<void> save(Map<String, dynamic> newRing) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(newRing));
  }

  static Future<void> remove() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
