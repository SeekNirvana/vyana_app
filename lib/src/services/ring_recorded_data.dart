part of '../../main.dart';

/// Settings that hold something a ring recorded, or that belong to one ring.
///
/// Cleared on a switch. A new key of either kind belongs in this list, or the
/// next ring inherits it.
const List<String> kRingRecordedPrefsKeys = [
  // Spot readings taken by hand.
  RingController._capturedReadingsKey,
  // What is usual for this person, as the last ring measured it.
  PersonalBaselinesController._key,
  // Corrections to the last ring's nights.
  SleepExtensionController._extendedKey,
  SleepExtensionController._declinedKey,
  // Monitoring, set up again for the new ring.
  RingController._healthMonitoringEnabledKey,
  RingController._healthMonitoringIntervalKey,
  RingController._healthMonitoringAckKey,
  // Setup is run again for whichever ring is paired next.
  RingController._ringOnboardingCompletedKey,
  RingController._onboardedRingIdsKey,
  ...kRingAlertStateKeys,
];

/// Everything on this phone that a ring recorded.
class RingRecordedData {
  const RingRecordedData(this._db);

  final VyanaDatabase _db;

  Future<bool> exists() async {
    if (await _db.hasRingRecordedData()) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(RingController._capturedReadingsKey) ||
        prefs.containsKey(PersonalBaselinesController._key);
  }

  Future<int> ecgCount() => _db.countEcgRecordings();
  Future<int> voiceNoteCount() => _db.countVoiceNotes();

  /// Clears all of it, audio files included. The journal, meals, cycle, plans,
  /// chats, profile, wallet and practices are not touched. Safe to run again
  /// if interrupted.
  Future<void> clear() async {
    await _db.clearRingRecordedData();
    await VoiceNotesService(_db).clearFiles();
    final prefs = await SharedPreferences.getInstance();
    for (final key in kRingRecordedPrefsKeys) {
      await prefs.remove(key);
    }
  }
}

/// What pairing a ring would mean for the readings on this phone.
typedef RingPairingCheck = ({
  RingMatch match,
  bool hasData,
  int ecgs,
  int voiceNotes,
});

enum RingAdmission {
  /// The readings here are this ring's, or there are none.
  same,

  /// A different ring, and the last one's readings have been cleared.
  switched,

  /// Not to be saved or synced until the person has answered.
  held,
}

/// Decides whether a connected ring may be paired and synced, and clears the
/// last ring's readings when a different one takes its place.
///
/// Every path that saves a ring comes through [admit], and no sync stores
/// anything for a ring that was not admitted. That is what puts the clearing
/// before the first sync, whichever way the ring got connected.
class RingDataKeeper {
  RingDataKeeper(this._data, {this.onCleared});

  final RingRecordedData _data;

  /// Empties what is held in memory. Runs before the new ring is saved.
  final Future<void> Function()? onCleared;

  RingIdentity? _saidSame;
  RingIdentity? _saidSwitch;
  RingIdentity? _held;

  /// Whose readings are here. Null when no ring has ever recorded on this
  /// phone.
  ///
  /// v1.1.x did not keep this, so the first look works it out: from the ring
  /// that is paired, or the rings that were ever set up here. With neither,
  /// readings that exist are nobody's, and pairing asks.
  Future<RingDataOwner?> owner() async {
    final stored = await RingDataOwnerStore.load();
    if (stored != null) return stored;

    RingDataOwner? owner;
    final paired = (await PranaRingStore.load())?.identity;
    final prefs = await SharedPreferences.getInstance();
    final setUpHere =
        prefs.getStringList(RingController._onboardedRingIdsKey) ?? const [];
    final legacy = [
      for (final id in setUpHere)
        if (RingIdentity.fromLegacyKey(id) case final ring)
          if (!ring.isEmpty) ring,
    ];
    if (paired != null && !paired.isEmpty) {
      owner = RingDataOwner([paired]);
    } else if (legacy.isNotEmpty) {
      owner = RingDataOwner(legacy);
    } else if (await _data.exists()) {
      owner = RingDataOwner.unidentified;
    }
    if (owner != null) await RingDataOwnerStore.save(owner);
    return owner;
  }

  RingIdentity _known(SavedPranaRing ring) {
    // A ring can say more about itself once connected than its scan result
    // did. What it said last time still counts when it is looked at again.
    final identity = ring.identity;
    final held = _held;
    if (held == null || held.compareTo(identity) != RingMatch.same) {
      return identity;
    }
    return held.mergedWith(identity);
  }

  Future<RingPairingCheck> check(
    SavedPranaRing ring, {
    SavedPranaRing? paired,
  }) async {
    final owner = await this.owner();
    if (owner == null) {
      return (match: RingMatch.same, hasData: false, ecgs: 0, voiceNotes: 0);
    }
    var match = owner.compareTo(_known(ring));
    // With a ring paired, only proof makes this another one: nothing else can
    // be scanned for until it is unpaired.
    if (match == RingMatch.unknown && paired != null) match = RingMatch.same;
    if (match == RingMatch.same) {
      return (match: match, hasData: true, ecgs: 0, voiceNotes: 0);
    }
    final hasData = await _data.exists();
    return (
      match: match == RingMatch.unknown && !hasData ? RingMatch.same : match,
      hasData: hasData,
      ecgs: hasData ? await _data.ecgCount() : 0,
      voiceNotes: hasData ? await _data.voiceNoteCount() : 0,
    );
  }

  /// The person says [ring] is the one these readings came from.
  void confirmSame(SavedPranaRing ring) {
    _saidSame = _known(ring);
    _saidSwitch = null;
  }

  /// The person was warned, and wants [ring] in the last one's place.
  void confirmSwitch(SavedPranaRing ring) {
    _saidSwitch = _known(ring);
    _saidSame = null;
  }

  void forgetAnswer() {
    _saidSame = null;
    _saidSwitch = null;
  }

  /// [connectedMac] asks the connected ring itself. Connecting succeeds at
  /// once if any ring is still connected, so before anything is cleared the
  /// ring is asked who it is: if it is the last one after all, nothing is.
  Future<RingAdmission> admit(
    SavedPranaRing ring, {
    SavedPranaRing? paired,
    Future<String?> Function()? connectedMac,
  }) async {
    var (:match, :hasData, ecgs: _, voiceNotes: _) = await check(ring, paired: paired);
    if (match != RingMatch.same) {
      final connected = RingIdentity(
        kind: ring.kind,
        mac: await connectedMac?.call(),
      );
      if (connected.mac != null) {
        if (ring.identity.mac == null) {
          ring = ring.copyWith(macAddress: connected.mac);
          (:match, :hasData, ecgs: _, voiceNotes: _) = await check(ring, paired: paired);
        } else if (connected.mac != ring.identity.mac &&
            (await owner())?.compareTo(connected) == RingMatch.same) {
          _held = null;
          return RingAdmission.held;
        }
      }
    }
    final identity = _known(ring);

    if (match == RingMatch.same ||
        match == RingMatch.unknown && _answers(_saidSame, identity)) {
      // A connected ring can report less than was known when it was paired.
      await _rememberOwner(
        paired == null ? identity : paired.identity.mergedWith(identity),
        saidSame: _answers(_saidSame, identity),
      );
      _held = null;
      forgetAnswer();
      return RingAdmission.same;
    }

    // An answer given about the ring as it was then holds for the same ring
    // now. "Same" is not taken over proof that it is another ring.
    if (match == RingMatch.different && !hasData ||
        _answers(_saidSwitch, identity)) {
      await switchTo(ring);
      _held = null;
      forgetAnswer();
      return RingAdmission.switched;
    }

    _held = identity;
    return RingAdmission.held;
  }

  bool _answers(RingIdentity? answer, RingIdentity ring) =>
      answer != null && answer.compareTo(ring) == RingMatch.same;

  Future<void> _rememberOwner(
    RingIdentity ring, {
    required bool saidSame,
  }) async {
    if (ring.isEmpty) return;
    final before = await owner();
    var merged = ring;
    var isKnown = saidSame;
    for (final known in before?.rings ?? const <RingIdentity>[]) {
      if (known.compareTo(ring) == RingMatch.same) {
        merged = known.mergedWith(ring);
        isKnown = true;
      }
    }
    final since = (isKnown ? before?.since : null) ?? DateTime.now();
    final after = RingDataOwner([merged], since: since);
    if (before != null &&
        !before.includesUnknown &&
        before.rings.length == 1 &&
        before.rings.single == merged) {
      return;
    }
    await RingDataOwnerStore.save(after);
  }

  /// The time from which the paired ring's records are this person's.
  ///
  /// Only for a ring that keeps its history through a change of hands. An
  /// owner that does not say counts from now, so nobody else's records are
  /// taken in.
  Future<DateTime> recordsFrom() async {
    final owner = await this.owner();
    final since = owner?.since;
    if (since != null) return since;
    final now = DateTime.now();
    if (owner != null) await RingDataOwnerStore.save(owner.withSince(now));
    return now;
  }

  /// Clears the last ring's readings and puts [ring] in its place.
  ///
  /// The marker is written first and removed last, so if the app is closed
  /// anywhere in between, [finishInterrupted] runs all of it again before
  /// anything is synced.
  Future<void> switchTo(SavedPranaRing ring) async {
    await RingSwitchMarker.save(ring.toJson());
    await _data.clear();
    await onCleared?.call();
    if (ring.identity.isEmpty) {
      await RingDataOwnerStore.remove();
      await PranaRingStore.clear();
    } else {
      await RingDataOwnerStore.save(
        RingDataOwner([ring.identity], since: DateTime.now()),
      );
      await PranaRingStore.save(ring);
    }
    await RingSwitchMarker.remove();
  }

  /// Finishes a switch the app was closed in the middle of. True if there was
  /// one.
  Future<bool> finishInterrupted() async {
    final ring = await RingSwitchMarker.load();
    if (ring == null) return false;
    await switchTo(SavedPranaRing.fromJson(ring));
    return true;
  }
}
