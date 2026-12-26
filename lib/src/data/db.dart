import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/vyana_storage_service.dart';
import 'ring_fields.dart';

part 'db.g.dart';

/// Item 46: at most three planned practices per weekday. The limit is on
/// planning, not on doing — any number can still be done in a day.
const int kWeeklyPlanMaxPerDay = 3;

/// The local vault. An [ActivitySession] is one practice; its physiology is
/// captured as [Samples] (HR/SpO₂/HRV/…), its outdoor path as [RoutePoints],
/// and the unprocessed ring frames as [RawSdkEvents] so nothing is lost even
/// when the ring itself does not store app-started sport.

@DataClassName('SessionRow')
class ActivitySessions extends Table {
  TextColumn get id => text()();

  /// `sport` | `mind` | `wellness`
  TextColumn get category => text()();

  /// Catalog activity id, e.g. `outdoorRun`, `breathwork`.
  TextColumn get vyanaActivityType => text()();

  /// Ring SDK sport-mode code (DeviceSportType.*).
  IntColumn get ringSportType => integer()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  BoolColumn get phoneLocationEnabled =>
      boolean().withDefault(const Constant(false))();
  TextColumn get guidanceTemplateId => text().nullable()();

  /// JSON blob with computed summary (zones, recovery, calm, etc.).
  TextColumn get summaryJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SampleRow')
class Samples extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get sessionId =>
      text().references(ActivitySessions, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get timestamp => dateTime()();
  IntColumn get heartRate => integer().nullable()();
  IntColumn get spo2 => integer().nullable()();
  IntColumn get hrv => integer().nullable()();
  RealColumn get stressPressure => real().nullable()();
  RealColumn get temperature => real().nullable()();
  IntColumn get steps => integer().nullable()();
  IntColumn get ringDistance => integer().nullable()();
  IntColumn get ringCalories => integer().nullable()();
  RealColumn get gpsLat => real().nullable()();
  RealColumn get gpsLng => real().nullable()();
  RealColumn get gpsSpeed => real().nullable()();
  RealColumn get gpsPace => real().nullable()();
  RealColumn get altitude => real().nullable()();
  RealColumn get elevationGain => real().nullable()();
  IntColumn get sourceQuality => integer().nullable()();
}

@DataClassName('RoutePointRow')
class RoutePoints extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get sessionId =>
      text().references(ActivitySessions, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get timestamp => dateTime()();
  RealColumn get lat => real()();
  RealColumn get lng => real()();
  RealColumn get altitude => real().nullable()();
  RealColumn get speed => real().nullable()();
}

@DataClassName('RawSdkEventRow')
class RawSdkEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get sessionId =>
      text().references(ActivitySessions, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get timestamp => dateTime()();
  TextColumn get payload => text()();
}

// ── Antara journal (the inner vault) ────────────────────────────────────────

@DataClassName('JournalEntryRow')
class JournalEntries extends Table {
  TextColumn get id => text()();

  /// `dream` | `reflection` | `idea`
  TextColumn get type => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();

  /// Comma-joined tags.
  TextColumn get tags => text().withDefault(const Constant(''))();

  /// Whether a guide reflection has been attached.
  BoolColumn get refined => boolean().withDefault(const Constant(false))();

  /// Nova's reflection on this entry, shown inset under the body. Null until
  /// one is attached (the `refined` flag alone would waste the feature).
  TextColumn get reflection => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A finding Nova has made by joining the user's own words to their ring data
/// ("water in three of five dreams, each on a night sleep broke after 3am").
///
/// A pattern is a claim with a lifespan, not a fact: it is found, holds,
/// weakens, and ends — and the ending is often the payoff. Persisting them is
/// what lets the app say "this stopped after you acted on it" instead of
/// silently discarding the finding the moment a new one is computed.
@DataClassName('PatternRow')
class Patterns extends Table {
  TextColumn get id => text()();

  /// `journal` | `metrics` — which card surfaces it.
  TextColumn get source => text()();

  /// What the pattern is about (`dream` | `swimming` | …); the card borrows
  /// the subject's tint, never Nova's.
  TextColumn get subject => text()();

  /// One sentence. Shrinks to what is still true as the pattern weakens.
  TextColumn get claim => text()();

  /// `holding` | `weakening` | `broken`
  TextColumn get status => text()();

  /// JSON list of the record ids the claim was computed from (journal entry
  /// ids, session ids, sleep-night keys) so the claim is auditable.
  TextColumn get evidenceIdsJson => text().withDefault(const Constant('[]'))();

  /// §8 (10a): the records in the window that did *not* match. The claim's
  /// denominator has to be visible — a night that held with no water dream is
  /// the contrast that makes the claim believable.
  TextColumn get counterIdsJson =>
      text().withDefault(const Constant('[]'))();

  /// §8 (10b): the baseline the per-row deltas are measured against, so the
  /// user is not left deriving the percentage themselves.
  RealColumn get baseline => real().nullable()();

  /// How many records the claim rests on, e.g. 3 of 5 → "FROM 5 ENTRIES".
  IntColumn get evidenceCount => integer().withDefault(const Constant(0))();
  IntColumn get matchCount => integer().withDefault(const Constant(0))();

  DateTimeColumn get firstSeen => dateTime()();
  DateTimeColumn get lastConfirmed => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// §14b — one row per logged period day. Storing days rather than cycles is
/// what makes the calendar's one-tap correction work: tapping a day toggles a
/// row, and starts, ends and lengths are all derived from the set. A start is
/// simply a logged day with no logged day before it.
/// §5 "Add your own sport": a sport the user named themselves. It behaves
/// like any catalogue practice — pinnable, with its own history, and visible
/// to the pattern engine — because the only thing the catalogue really
/// decides is what gets tracked, and [kind] carries that.
@DataClassName('UserActivityRow')
class UserActivities extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// `gps` (outdoors, moving around) or `indoor` (indoors or in one place) —
  /// the one question the user is asked.
  TextColumn get kind => text()();
  TextColumn get icon => text().withDefault(const Constant('sports'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// §5 "Optional target": the goal last set for a count-up practice, so it is
/// offered pre-set next time. One row per practice — a target belongs to the
/// practice, not to a session, which is why it outlives every session and is
/// cleared only by the row's own ×.
@DataClassName('PracticeTargetRow')
class PracticeTargets extends Table {
  TextColumn get activityId => text()();

  /// `time` (minutes) or `distance` (kilometres, GPS practices only).
  TextColumn get kind => text()();

  /// Minutes for `time`, kilometres for `distance`.
  RealColumn get value => real()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {activityId};
}

@DataClassName('CycleDayRow')
class CycleDays extends Table {
  /// Local date at midnight, so a day is identified the way the user sees it.
  DateTimeColumn get day => dateTime()();

  /// Whether the user confirmed the end of the period this day belongs to.
  /// An unconfirmed run is still predicted at their average length.
  BoolColumn get endConfirmed => boolean().withDefault(const Constant(false))();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {day};
}

@DataClassName('MealRow')
class Meals extends Table {
  TextColumn get id => text()();
  TextColumn get label => text()();
  TextColumn get note => text().nullable()();

  /// Breakfast | Lunch | Dinner | Snack | Hydration
  TextColumn get mealType => text()();
  TextColumn get photoPath => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Per-persona on-device guide overrides (built-in and future custom personas).
@DataClassName('GuidePersonaPrefRow')
class GuidePersonaPrefs extends Table {
  /// Catalog persona id, e.g. `nova`, `luna`, or a future custom id.
  TextColumn get personaId => text()();

  /// When set, replaces the bundled system prompt for this persona.
  TextColumn get customSystemPrompt => text().nullable()();

  /// `short` | `balanced` | `detailed`
  TextColumn get responseLength =>
      text().withDefault(const Constant('balanced'))();

  /// When set, overrides the default inference temperature.
  RealColumn get temperatureOverride => real().nullable()();

  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {personaId};
}

/// Last successful ring history pull — hydrates dashboards before BLE sync.
@DataClassName('RingHistoryCacheRow')
class RingHistoryCaches extends Table {
  TextColumn get deviceId => text()();

  /// JSON blob: steps, sleep, heartRate, bloodPressure, combined, invasive, sport.
  TextColumn get historyJson => text()();

  TextColumn get vitalsJson => text().nullable()();
  TextColumn get basicInfoJson => text().nullable()();
  IntColumn get recordCount => integer()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {deviceId};
}

/// On-device PRANA ring purchase records (Solana USDC checkout).
@DataClassName('RingOrderRow')
class RingOrders extends Table {
  TextColumn get id => text()();

  /// paid | pending | failed
  TextColumn get status => text()();
  TextColumn get productName => text()();
  TextColumn get color => text()();
  IntColumn get size => integer()();
  RealColumn get amountUsdc => real()();
  TextColumn get referralCode => text().nullable()();
  TextColumn get treasuryAddress => text()();
  TextColumn get walletAddress => text()();
  TextColumn get txSignature => text().nullable()();
  IntColumn get shippingEtaDays => integer().withDefault(const Constant(30))();
  TextColumn get errorMessage => text().nullable()();

  /// purchase | interest
  TextColumn get orderType =>
      text().withDefault(const Constant('purchase'))();

  TextColumn get shippingCountry => text().nullable()();
  TextColumn get orderMessage => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One completed single-lead ECG recording from the ring.
///
/// The full ~15k raw + filtered samples are kept verbatim (as JSON arrays) so a
/// foundation model can later re-analyse the waveform for A-Fib / V-Fib. The
/// diagnostic fields mirror the SDK's on-device AI output; [aiAnalysisJson] is
/// reserved for a future cloud/on-device model's verdict.
@DataClassName('EcgRecordingRow')
class EcgRecordings extends Table {
  TextColumn get id => text()();
  DateTimeColumn get capturedAt => dateTime()();
  IntColumn get durationMs => integer()();
  IntColumn get sampleRateHz => integer()();
  IntColumn get sampleCount => integer()();

  /// Full-resolution sample arrays, JSON-encoded (`[12,-4,...]`).
  TextColumn get rawSamplesJson => text()();
  TextColumn get filteredSamplesJson => text()();

  IntColumn get heartRate => integer().nullable()();
  RealColumn get hrv => real().nullable()();
  IntColumn get rr => integer().nullable()();
  BoolColumn get afFlag => boolean().withDefault(const Constant(false))();

  /// MIT-BIH annotation code from the SDK (see ECGCodes.h).
  IntColumn get qrsType => integer().withDefault(const Constant(0))();
  TextColumn get interpretation => text().nullable()();

  RealColumn get heavyLoad => real().nullable()();
  RealColumn get pressure => real().nullable()();
  RealColumn get body => real().nullable()();
  RealColumn get hrvNorm => real().nullable()();
  RealColumn get sympatheticActivityIndex => real().nullable()();
  IntColumn get respiratoryRate => integer().nullable()();
  TextColumn get bloodPressure => text().nullable()();

  /// `good` | `lost` | `unknown` — contact state at completion.
  TextColumn get contactQuality => text().nullable()();
  TextColumn get endReason => text().nullable()();

  /// Reserved for a future AF/V-Fib foundation-model verdict.
  TextColumn get aiAnalysisJson => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Global guide voice preferences (TTS voice + speak-replies toggle).
@DataClassName('GuideVoicePrefRow')
class GuideVoicePrefs extends Table {
  TextColumn get id => text()();

  /// The chosen voice as JSON. Once a flutter_tts `getVoices` entry; now
  /// only ever Nova's own, since the system voices are no longer offered.
  /// An older row holding a system voice resolves to null on load.
  TextColumn get selectedVoiceJson => text().nullable()();

  BoolColumn get voiceResponsesEnabled =>
      boolean().withDefault(const Constant(true))();

  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Item 46 — "My week": up to three practices per weekday, in the user's own
/// order, chosen from the whole catalogue. Fully optional: every day starts
/// empty and with no plan nothing in the app changes.
///
/// The limit is on *planning* only — any number of practices can still be
/// done in a day. There is no plan UI on Home or Practice; it is set in You.
@DataClassName('WeeklyPlanRow')
class WeeklyPlans extends Table {
  /// 1 = Monday … 7 = Sunday, matching [DateTime.weekday].
  IntColumn get weekday => integer()();

  /// 1–3, the user's own order within the day.
  IntColumn get position => integer()();

  TextColumn get activityId => text()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {weekday, position};
}

/// One stored conversation with a guide.
///
/// Chat used to live in the chat screen's own `State`: leave the screen and
/// everything said was gone, while the model's own history quietly survived —
/// so the screen showed a fresh greeting to a model that still remembered
/// the last conversation. Storing the conversation fixes the half anyone can
/// see, and gives the model's history an explicit boundary to agree with.
@DataClassName('ChatSessionRow')
class ChatSessions extends Table {
  TextColumn get id => text()();

  /// Catalog persona id, e.g. `nova`.
  TextColumn get personaId => text()();

  /// The first thing the user asked, trimmed. Their own words, so the
  /// history list reads as the questions they came with rather than
  /// "Conversation 4".
  TextColumn get title => text()();

  /// `device` | `cloud` — where this conversation was answered. Recorded
  /// because the answer to "why does this one read differently" is usually
  /// that it was answered somewhere else.
  TextColumn get backend => text().withDefault(const Constant('device'))();

  /// The model that answered, as the picker names it.
  TextColumn get modelLabel => text().nullable()();

  DateTimeColumn get startedAt => dateTime()();

  /// Last message in either direction. The history list sorts on this.
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One turn in a stored conversation.
///
/// [body] holds what the bubble showed, not what the model was sent: the
/// prompt also carries a DATA block of the user's own numbers, which is
/// appended behind the scenes and would be stale by the time anyone read it
/// back.
@DataClassName('ChatMessageRow')
class ChatMessages extends Table {
  TextColumn get id => text()();

  TextColumn get sessionId =>
      text().references(ChatSessions, #id, onDelete: KeyAction.cascade)();

  /// Position in the conversation, from 0.
  IntColumn get ordinal => integer()();

  BoolColumn get fromUser => boolean()();

  TextColumn get body => text()();

  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// What was said into a ring that has a mic. The sound is a WAV file beside
/// the vault, found by [fileName]: the folder can move with an app update.
@DataClassName('VoiceNoteRow')
class VoiceNotes extends Table {
  TextColumn get id => text()();

  /// When it was said.
  DateTimeColumn get recordedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get durationMs => integer()();
  TextColumn get fileName => text()();

  /// `hold` for a hold of the ring's button, `ring` for a recording the ring
  /// kept.
  TextColumn get source => text()();

  /// The ring's own id for one of its recordings, so that the same one copied
  /// twice is one note.
  TextColumn get ringRecordingId => text().nullable()();
  TextColumn get transcript => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    WeeklyPlans,
    ChatSessions,
    ChatMessages,
    VoiceNotes,
    ActivitySessions,
    Samples,
    RoutePoints,
    RawSdkEvents,
    JournalEntries,
    Meals,
    GuidePersonaPrefs,
    GuideVoicePrefs,
    RingHistoryCaches,
    RingOrders,
    EcgRecordings,
    Patterns,
    CycleDays,
    UserActivities,
    PracticeTargets,
  ],
)
class VyanaDatabase extends _$VyanaDatabase {
  VyanaDatabase([QueryExecutor? executor]) : super(executor ?? _openDefaultExecutor());

  static QueryExecutor _openDefaultExecutor() {
    return driftDatabase(
      name: 'vyana_vault',
      native: DriftNativeOptions(
        databaseDirectory: () async =>
            VyanaStorageService.instance.wellnessPath,
      ),
    );
  }

  /// Whether [table] is already in this database.
  ///
  /// Item 72: asked *before* creating anything, because the answer decides
  /// whether columns from a later schema version have to be added by hand.
  /// A table drift creates is built from the current definition and already
  /// has every column, so adding them again is the "duplicate column name"
  /// that stopped the app opening.
  ///
  /// Note for anyone reading the `try/catch (_) {/* already exists */}`
  /// blocks below and reasoning from them, as this fix first did: drift's
  /// `createTable` emits `CREATE TABLE IF NOT EXISTS`, so it does not throw
  /// for a table that is already there and those catches have never caught
  /// anything. Existence has to be looked up; it cannot be inferred from a
  /// failure that never happens.
  Future<bool> _hasTable(String name) async {
    final rows = await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?1",
      variables: [Variable.withString(name)],
    ).get();
    return rows.isNotEmpty;
  }

  @override
  int get schemaVersion => 14;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          // Idempotent: bring any device forward by creating tables it is
          // missing, tolerating partial state left by earlier dev builds.
          final hadJournalEntries =
              await _hasTable(journalEntries.actualTableName);
          await m.createTable(journalEntries);
          try {
            await m.createTable(meals);
          } on Object catch (_) {/* already exists */}
          try {
            await m.createTable(guidePersonaPrefs);
          } on Object catch (_) {/* already exists */}
          try {
            await m.createTable(guideVoicePrefs);
          } on Object catch (_) {/* already exists */}
          try {
            await m.createTable(ringHistoryCaches);
          } on Object catch (_) {/* already exists */}
          // Item 72: this crashed every upgrade from schema 4 or older, and
          // crashed it in the worst place — onUpgrade throwing means the
          // database never opens, so the app is dead on launch with every
          // record still sitting there.
          //
          // createTable builds the table from the *current* definition, so
          // a device that had no ring_orders got one with orderType,
          // shippingCountry and orderMessage already in it. The unguarded
          // addColumn calls then hit "duplicate column name" and nothing
          // caught them. `from < 6` was the wrong question: what decides
          // whether those columns need adding by hand is not the version
          // the device is coming from, it is whether the table was already
          // there to be migrated.
          final hadRingOrders = await _hasTable(ringOrders.actualTableName);
          await m.createTable(ringOrders);
          if (hadRingOrders && from < 6) {
            for (final column in [
              ringOrders.orderType,
              ringOrders.shippingCountry,
              ringOrders.orderMessage,
            ]) {
              // Guarded as well as conditional. A migration that throws
              // costs someone their app, so this is one of the few places
              // worth both.
              try {
                await m.addColumn(ringOrders, column);
              } on Object catch (_) {/* already there */}
            }
          }
          try {
            await m.createTable(ecgRecordings);
          } on Object catch (_) {/* already exists */}
          final hadPatterns = await _hasTable(patterns.actualTableName);
          await m.createTable(patterns);
          if (hadPatterns && from < 10) {
            for (final column in [
              patterns.counterIdsJson,
              patterns.baseline,
            ]) {
              try {
                await m.addColumn(patterns, column);
              } on Object catch (_) {/* already exists */}
            }
          }
          if (hadJournalEntries && from < 8) {
            try {
              await m.addColumn(journalEntries, journalEntries.reflection);
            } on Object catch (_) {/* already exists */}
          }
          try {
            await m.createTable(cycleDays);
          } on Object catch (_) {/* already exists */}
          try {
            await m.createTable(userActivities);
          } on Object catch (_) {/* already exists */}
          try {
            await m.createTable(practiceTargets);
          } on Object catch (_) {/* already exists */}
          // Item 46: the weekly plan. Empty on arrival, so nothing changes
          // for anyone who never opens "My week".
          try {
            await m.createTable(weeklyPlans);
          } on Object catch (_) {/* already exists */}
          // Stored conversations. Empty on arrival: nothing said before this
          // build was written down anywhere, so there is nothing to backfill.
          try {
            await m.createTable(chatSessions);
          } on Object catch (_) {/* already exists */}
          try {
            await m.createTable(chatMessages);
          } on Object catch (_) {/* already exists */}
          // What is said into a ring with a mic. Empty on arrival.
          try {
            await m.createTable(voiceNotes);
          } on Object catch (_) {/* already exists */}
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  // ── Sessions ──────────────────────────────────────────────────────────────
  // Plain-argument wrappers keep drift's Companion/Value types (and their
  // Column/Table names, which collide with Flutter widgets) contained here.
  Future<void> startSession({
    required String id,
    required String category,
    required String vyanaActivityType,
    required int ringSportType,
    required DateTime startedAt,
    bool phoneLocationEnabled = false,
    String? guidanceTemplateId,
  }) {
    return into(activitySessions).insert(
      ActivitySessionsCompanion.insert(
        id: id,
        category: category,
        vyanaActivityType: vyanaActivityType,
        ringSportType: ringSportType,
        startedAt: startedAt,
        phoneLocationEnabled: Value(phoneLocationEnabled),
        guidanceTemplateId: Value(guidanceTemplateId),
      ),
    );
  }

  Future<void> finishSession(String id, DateTime endedAt, String? summaryJson) =>
      (update(activitySessions)..where((t) => t.id.equals(id))).write(
        ActivitySessionsCompanion(
          endedAt: Value(endedAt),
          summaryJson: Value(summaryJson),
        ),
      );

  Future<void> deleteSession(String id) =>
      (delete(activitySessions)..where((t) => t.id.equals(id))).go();

  Future<SessionRow?> getSession(String id) =>
      (select(activitySessions)..where((t) => t.id.equals(id)))
          .getSingleOrNull();

  /// Most-recent first.
  Stream<List<SessionRow>> watchSessions() =>
      (select(activitySessions)
            ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
          .watch();

  /// Bug 13(e): a session the OS killed mid-walk keeps `endedAt == null`
  /// forever, and nothing looked for it — so the walk appeared never to have
  /// happened even though its samples and route are in the vault.
  Future<SessionRow?> unfinishedSession() =>
      (select(activitySessions)
            ..where((t) => t.endedAt.isNull())
            ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
            ..limit(1))
          .getSingleOrNull();

  /// The newest sample time for a session, used to end a recovered session at
  /// the last moment actually captured rather than at "now".
  Future<DateTime?> lastSampleTime(String sessionId) async {
    final row = await (select(samples)
          ..where((t) => t.sessionId.equals(sessionId))
          ..orderBy([(t) => OrderingTerm.desc(t.timestamp)])
          ..limit(1))
        .getSingleOrNull();
    return row?.timestamp;
  }

  Future<List<SessionRow>> recentSessions({int limit = 50}) =>
      (select(activitySessions)
            ..orderBy([(t) => OrderingTerm.desc(t.startedAt)])
            ..limit(limit))
          .get();

  // ── Samples / route / raw ───────────────────────────────────────────────
  Future<void> addSample({
    required String sessionId,
    required DateTime timestamp,
    int? heartRate,
    int? spo2,
    int? hrv,
    double? stressPressure,
    double? temperature,
    int? steps,
    int? ringDistance,
    int? ringCalories,
    double? gpsLat,
    double? gpsLng,
    double? gpsSpeed,
    double? gpsPace,
    double? altitude,
    double? elevationGain,
    int? sourceQuality,
  }) {
    return into(samples).insert(
      SamplesCompanion.insert(
        sessionId: sessionId,
        timestamp: timestamp,
        heartRate: Value(heartRate),
        spo2: Value(spo2),
        hrv: Value(hrv),
        stressPressure: Value(stressPressure),
        temperature: Value(temperature),
        steps: Value(steps),
        ringDistance: Value(ringDistance),
        ringCalories: Value(ringCalories),
        gpsLat: Value(gpsLat),
        gpsLng: Value(gpsLng),
        gpsSpeed: Value(gpsSpeed),
        gpsPace: Value(gpsPace),
        altitude: Value(altitude),
        elevationGain: Value(elevationGain),
        sourceQuality: Value(sourceQuality),
      ),
    );
  }

  Future<void> addRoutePoint({
    required String sessionId,
    required DateTime timestamp,
    required double lat,
    required double lng,
    double? altitude,
    double? speed,
  }) {
    return into(routePoints).insert(
      RoutePointsCompanion.insert(
        sessionId: sessionId,
        timestamp: timestamp,
        lat: lat,
        lng: lng,
        altitude: Value(altitude),
        speed: Value(speed),
      ),
    );
  }

  Future<void> addRawEvent({
    required String sessionId,
    required DateTime timestamp,
    required String payload,
  }) {
    return into(rawSdkEvents).insert(
      RawSdkEventsCompanion.insert(
        sessionId: sessionId,
        timestamp: timestamp,
        payload: payload,
      ),
    );
  }

  Future<List<SampleRow>> samplesFor(String sessionId) =>
      (select(samples)
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
          .get();

  Future<List<RoutePointRow>> routeFor(String sessionId) =>
      (select(routePoints)
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
          .get();

  Future<int> sampleCount(String sessionId) async {
    final count = countAll();
    final row = await (selectOnly(samples)
          ..addColumns([count])
          ..where(samples.sessionId.equals(sessionId)))
        .getSingle();
    return row.read(count) ?? 0;
  }

  // ── Journal (Antara) ──────────────────────────────────────────────────────
  Future<void> addJournalEntry({
    required String id,
    required String type,
    required String title,
    required String body,
    List<String> tags = const [],
    bool refined = false,
    String? reflection,
    DateTime? createdAt,
  }) {
    return into(journalEntries).insert(
      JournalEntriesCompanion.insert(
        id: id,
        type: type,
        title: title,
        body: body,
        tags: Value(tags.join(',')),
        refined: Value(refined || (reflection != null && reflection.isNotEmpty)),
        reflection: Value(reflection),
        createdAt: createdAt ?? DateTime.now(),
      ),
    );
  }

  /// When the oldest thing the user has here was recorded.
  ///
  /// Item 53: decides whether it is fair to mention backing up at all.
  /// Telling someone on their second day that they have never backed up is
  /// nagging about an empty file, so the reminder waits until there is a
  /// week of history to lose.
  Future<DateTime?> historyStartedAt() async {
    DateTime? oldest;
    // Named per table: a session is stamped started_at, not created_at,
    // and asking every table for the same column throws on that one.
    const dated = {
      'activity_sessions': 'started_at',
      'journal_entries': 'created_at',
      'meals': 'created_at',
      'cycle_days': 'created_at',
    };
    for (final entry in dated.entries) {
      final row = await customSelect(
        'SELECT MIN(${entry.value}) AS t FROM ${entry.key}',
      ).getSingleOrNull();
      final seconds = row?.data['t'] as int?;
      if (seconds == null) continue;
      final at = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
      if (oldest == null || at.isBefore(oldest)) oldest = at;
    }
    return oldest;
  }

  /// Whether this phone holds nothing the user put here.
  ///
  /// Item 53: decides whether a restore can be offered without a warning.
  /// An empty vault means nothing can be overwritten, which is the only
  /// condition under which restoring is a free choice.
  Future<bool> isEmptyOfUserData() async {
    for (final table in const [
      'activity_sessions',
      'journal_entries',
      'meals',
      'cycle_days',
      'samples',
      'chat_sessions',
    ]) {
      final row = await customSelect(
        'SELECT COUNT(*) AS n FROM $table',
      ).getSingleOrNull();
      if ((row?.data['n'] as int? ?? 0) > 0) return false;
    }
    return true;
  }

  Future<void> deleteJournalEntry(String id) =>
      (delete(journalEntries)..where((t) => t.id.equals(id))).go();

  /// Attach (or replace) Nova's reflection on an entry and mark it refined.
  Future<void> setJournalReflection(String id, String? reflection) =>
      (update(journalEntries)..where((t) => t.id.equals(id))).write(
        JournalEntriesCompanion(
          reflection: Value(reflection),
          refined: Value(reflection != null && reflection.trim().isNotEmpty),
        ),
      );

  Future<List<JournalEntryRow>> allEntries() =>
      (select(journalEntries)
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .get();

  Stream<List<JournalEntryRow>> watchEntries() =>
      (select(journalEntries)
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  /// Bug 8: the composers only ever inserted, so a Whisper mistranscription
  /// was permanent unless the entry was deleted and re-dictated — which loses
  /// the original timestamp the pattern engine joins to that night.
  /// [createdAt] is deliberately not updatable.
  Future<void> updateJournalEntry({
    required String id,
    String? title,
    String? body,
    List<String>? tags,
    String? reflection,
    bool clearReflection = false,
  }) {
    return (update(journalEntries)..where((t) => t.id.equals(id))).write(
      JournalEntriesCompanion(
        title: title == null ? const Value.absent() : Value(title),
        body: body == null ? const Value.absent() : Value(body),
        tags: tags == null ? const Value.absent() : Value(tags.join(',')),
        reflection: clearReflection
            ? const Value(null)
            : (reflection == null ? const Value.absent() : Value(reflection)),
      ),
    );
  }

  Future<void> updateMeal({
    required String id,
    String? label,
    String? mealType,
    String? note,
    String? photoPath,
  }) {
    return (update(meals)..where((t) => t.id.equals(id))).write(
      MealsCompanion(
        label: label == null ? const Value.absent() : Value(label),
        mealType: mealType == null ? const Value.absent() : Value(mealType),
        note: note == null ? const Value.absent() : Value(note),
        photoPath:
            photoPath == null ? const Value.absent() : Value(photoPath),
      ),
    );
  }

  Future<JournalEntryRow?> journalEntry(String id) =>
      (select(journalEntries)..where((t) => t.id.equals(id)))
          .getSingleOrNull();

  Future<void> addMeal({
    required String id,
    required String label,
    required String mealType,
    String? note,
    String? photoPath,
    DateTime? createdAt,
  }) {
    return into(meals).insert(
      MealsCompanion.insert(
        id: id,
        label: label,
        mealType: mealType,
        note: Value(note),
        photoPath: Value(photoPath),
        createdAt: createdAt ?? DateTime.now(),
      ),
    );
  }

  Future<void> deleteMeal(String id) =>
      (delete(meals)..where((t) => t.id.equals(id))).go();

  Stream<List<MealRow>> watchMeals() =>
      (select(meals)..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).watch();

  // ── Guide persona / voice prefs ───────────────────────────────────────────
  Future<GuidePersonaPrefRow?> getGuidePersonaPrefs(String personaId) =>
      (select(guidePersonaPrefs)..where((t) => t.personaId.equals(personaId)))
          .getSingleOrNull();

  Stream<GuidePersonaPrefRow?> watchGuidePersonaPrefs(String personaId) =>
      (select(guidePersonaPrefs)..where((t) => t.personaId.equals(personaId)))
          .watchSingleOrNull();

  Future<void> upsertGuidePersonaPrefs({
    required String personaId,
    String? customSystemPrompt,
    required String responseLength,
    double? temperatureOverride,
  }) {
    return into(guidePersonaPrefs).insertOnConflictUpdate(
      GuidePersonaPrefsCompanion.insert(
        personaId: personaId,
        customSystemPrompt: Value(customSystemPrompt),
        responseLength: Value(responseLength),
        temperatureOverride: Value(temperatureOverride),
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> deleteGuidePersonaPrefs(String personaId) =>
      (delete(guidePersonaPrefs)..where((t) => t.personaId.equals(personaId)))
          .go();

  Future<GuideVoicePrefRow?> getGuideVoicePrefs() =>
      (select(guideVoicePrefs)..where((t) => t.id.equals('default')))
          .getSingleOrNull();

  Future<void> upsertGuideVoicePrefs({
    String? selectedVoiceJson,
    required bool voiceResponsesEnabled,
  }) {
    return into(guideVoicePrefs).insertOnConflictUpdate(
      GuideVoicePrefsCompanion.insert(
        id: 'default',
        selectedVoiceJson: Value(selectedVoiceJson),
        voiceResponsesEnabled: Value(voiceResponsesEnabled),
        updatedAt: DateTime.now(),
      ),
    );
  }

  // ── Ring history cache ────────────────────────────────────────────────────
  Future<RingHistoryCacheRow?> getRingHistoryCache(String deviceId) =>
      (select(ringHistoryCaches)..where((t) => t.deviceId.equals(deviceId)))
          .getSingleOrNull();

  Future<RingHistoryCacheRow?> getLatestRingHistoryCache() async {
    final rows = await (select(ringHistoryCaches)
          ..orderBy([(t) => OrderingTerm.desc(t.syncedAt)])
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  // Item 61: the method that wrote a row here is gone. Buying moved to
  // seeknirvana.com, so nothing in the app creates an order any more. The
  // table stays, holding the ones placed before this release, and
  // watchRingOrders reads them.

  Stream<List<RingOrderRow>> watchRingOrders() =>
      (select(ringOrders)..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  Future<bool> hasRingOrders() async {
    final count = ringOrders.id.count();
    final query = selectOnly(ringOrders)..addColumns([count]);
    final row = await query.getSingle();
    return (row.read(count) ?? 0) > 0;
  }

  Future<void> upsertRingHistoryCache({
    required String deviceId,
    required String historyJson,
    String? vitalsJson,
    String? basicInfoJson,
    required int recordCount,
    required DateTime syncedAt,
  }) {
    return into(ringHistoryCaches).insertOnConflictUpdate(
      RingHistoryCachesCompanion.insert(
        deviceId: deviceId,
        historyJson: historyJson,
        vitalsJson: Value(vitalsJson),
        basicInfoJson: Value(basicInfoJson),
        recordCount: recordCount,
        syncedAt: syncedAt,
      ),
    );
  }

  Future<int> clearRingHistoryCaches() => delete(ringHistoryCaches).go();

  /// How many rows in the vault came from a ring rather than from the user.
  ///
  /// Used when a *different* ring is paired: the vitals, ECGs and patterns in
  /// here were recorded by the ring that was replaced, and mixing them with
  /// the new one's is the kind of quiet wrongness nobody goes looking for.
  /// Deliberately counts only ring-recorded rows — journal entries, meals,
  /// practice sessions, the cycle calendar and the weekly plan are the
  /// user's own and are never part of this offer.
  Future<int> countRingRecordedRows() async {
    final counts = await Future.wait([
      _countRows(ringHistoryCaches),
      _countRows(ecgRecordings),
      _countRows(patterns),
      _countRows(rawSdkEvents),
      _countRows(voiceNotes),
    ]);
    return counts.fold<int>(0, (sum, n) => sum + n);
  }

  Future<int> _countRows(TableInfo<Table, dynamic> table) async {
    final expression = countAll();
    final row = await (selectOnly(table)..addColumns([expression]))
        .getSingleOrNull();
    return row?.read(expression) ?? 0;
  }

  /// Whether anything on this phone was recorded by a ring, readings inside
  /// practices included.
  Future<bool> hasRingRecordedData() async {
    if (await countRingRecordedRows() > 0) return true;
    final row = await (select(samples)
          ..where((t) => _hasRingReading(t))
          ..limit(1))
        .getSingleOrNull();
    if (row != null) return true;
    final summaries = await (select(activitySessions)
          ..where((t) => t.summaryJson.isNotNull()))
        .get();
    return summaries.any((s) => summaryHasRingReadings(s.summaryJson));
  }

  Expression<bool> _hasRingReading($SamplesTable t) =>
      t.heartRate.isNotNull() |
      t.spo2.isNotNull() |
      t.hrv.isNotNull() |
      t.stressPressure.isNotNull() |
      t.temperature.isNotNull() |
      t.steps.isNotNull() |
      t.ringDistance.isNotNull() |
      t.ringCalories.isNotNull();

  Future<int> countEcgRecordings() => _countRows(ecgRecordings);

  Future<int> countVoiceNotes() => _countRows(voiceNotes);

  // ── Voice notes ───────────────────────────────────────────────────────────

  Future<void> insertVoiceNote({
    required String id,
    required DateTime recordedAt,
    required int durationMs,
    required String fileName,
    required String source,
    String? ringRecordingId,
  }) =>
      into(voiceNotes).insert(
        VoiceNotesCompanion.insert(
          id: id,
          recordedAt: recordedAt,
          createdAt: DateTime.now(),
          durationMs: durationMs,
          fileName: fileName,
          source: source,
          ringRecordingId: Value(ringRecordingId),
        ),
      );

  Future<void> setVoiceNoteTranscript(String id, String transcript) =>
      (update(voiceNotes)..where((t) => t.id.equals(id)))
          .write(VoiceNotesCompanion(transcript: Value(transcript)));

  Future<void> deleteVoiceNote(String id) =>
      (delete(voiceNotes)..where((t) => t.id.equals(id))).go();

  Future<VoiceNoteRow?> voiceNote(String id) =>
      (select(voiceNotes)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Newest first.
  Future<List<VoiceNoteRow>> allVoiceNotes() => (select(voiceNotes)
        ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)]))
      .get();

  Stream<List<VoiceNoteRow>> watchVoiceNotes() => (select(voiceNotes)
        ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)]))
      .watch();

  /// Erases what the ring recorded, and nothing the user wrote.
  ///
  /// Practices stay, with their time, route and distance; only what the ring
  /// read during them goes. One transaction, so it is never half done, and
  /// running it twice does no harm.
  Future<void> clearRingRecordedData() async {
    await transaction(() async {
      await delete(ringHistoryCaches).go();
      await delete(ecgRecordings).go();
      await delete(patterns).go();
      await delete(rawSdkEvents).go();
      await delete(voiceNotes).go();
      await update(samples).write(
        const SamplesCompanion(
          heartRate: Value(null),
          spo2: Value(null),
          hrv: Value(null),
          stressPressure: Value(null),
          temperature: Value(null),
          steps: Value(null),
          ringDistance: Value(null),
          ringCalories: Value(null),
          sourceQuality: Value(null),
        ),
      );
      final sessions = await (select(activitySessions)
            ..where((t) => t.summaryJson.isNotNull()))
          .get();
      for (final session in sessions) {
        final kept = summaryWithoutRingReadings(session.summaryJson);
        if (kept == session.summaryJson) continue;
        await (update(activitySessions)..where((t) => t.id.equals(session.id)))
            .write(ActivitySessionsCompanion(summaryJson: Value(kept)));
      }
    });
  }

  // ── ECG recordings ────────────────────────────────────────────────────────
  Future<void> insertEcgRecording({
    required String id,
    required DateTime capturedAt,
    required int durationMs,
    required int sampleRateHz,
    required int sampleCount,
    required String rawSamplesJson,
    required String filteredSamplesJson,
    int? heartRate,
    double? hrv,
    int? rr,
    bool afFlag = false,
    int qrsType = 0,
    String? interpretation,
    double? heavyLoad,
    double? pressure,
    double? body,
    double? hrvNorm,
    double? sympatheticActivityIndex,
    int? respiratoryRate,
    String? bloodPressure,
    String? contactQuality,
    String? endReason,
    String? aiAnalysisJson,
    DateTime? createdAt,
  }) {
    return into(ecgRecordings).insertOnConflictUpdate(
      EcgRecordingsCompanion.insert(
        id: id,
        capturedAt: capturedAt,
        durationMs: durationMs,
        sampleRateHz: sampleRateHz,
        sampleCount: sampleCount,
        rawSamplesJson: rawSamplesJson,
        filteredSamplesJson: filteredSamplesJson,
        heartRate: Value(heartRate),
        hrv: Value(hrv),
        rr: Value(rr),
        afFlag: Value(afFlag),
        qrsType: Value(qrsType),
        interpretation: Value(interpretation),
        heavyLoad: Value(heavyLoad),
        pressure: Value(pressure),
        body: Value(body),
        hrvNorm: Value(hrvNorm),
        sympatheticActivityIndex: Value(sympatheticActivityIndex),
        respiratoryRate: Value(respiratoryRate),
        bloodPressure: Value(bloodPressure),
        contactQuality: Value(contactQuality),
        endReason: Value(endReason),
        aiAnalysisJson: Value(aiAnalysisJson),
        createdAt: createdAt ?? DateTime.now(),
      ),
    );
  }

  Future<void> setEcgAiAnalysis(String id, String? aiAnalysisJson) =>
      (update(ecgRecordings)..where((t) => t.id.equals(id)))
          .write(EcgRecordingsCompanion(aiAnalysisJson: Value(aiAnalysisJson)));

  Future<List<EcgRecordingRow>> allEcgRecordings() =>
      (select(ecgRecordings)..orderBy([(t) => OrderingTerm.desc(t.capturedAt)]))
          .get();

  Stream<List<EcgRecordingRow>> watchEcgRecordings() =>
      (select(ecgRecordings)..orderBy([(t) => OrderingTerm.desc(t.capturedAt)]))
          .watch();

  Future<EcgRecordingRow?> getEcgRecording(String id) =>
      (select(ecgRecordings)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<int> deleteEcgRecording(String id) =>
      (delete(ecgRecordings)..where((t) => t.id.equals(id))).go();

  Future<int> ecgRecordingsCount() async {
    final count = ecgRecordings.id.count();
    final row = await (selectOnly(ecgRecordings)..addColumns([count]))
        .getSingle();
    return row.read(count) ?? 0;
  }

  // ── Patterns (Nova's findings) ────────────────────────────────────────────
  // ── Cycle days (§14b) ─────────────────────────────────────────────────────

  // ── User-added sports (§5) ────────────────────────────────────────────────

  Stream<List<UserActivityRow>> watchUserActivities() =>
      (select(userActivities)..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .watch();

  Future<List<UserActivityRow>> allUserActivities() =>
      (select(userActivities)..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .get();

  Future<void> upsertUserActivity({
    required String id,
    required String name,
    required String kind,
    String icon = 'sports',
  }) {
    return into(userActivities).insertOnConflictUpdate(
      UserActivityRow(
        id: id,
        name: name,
        kind: kind,
        icon: icon,
        createdAt: DateTime.now(),
      ),
    );
  }

  /// Deleting a user sport keeps its past sessions, which are stored by
  /// activity id and still carry the name in their summary.
  Future<void> deleteUserActivity(String id) =>
      (delete(userActivities)..where((t) => t.id.equals(id))).go();

  // ── Practice targets (§5) ────────────────────────────────────────────────

  Future<PracticeTargetRow?> practiceTarget(String activityId) =>
      (select(practiceTargets)..where((t) => t.activityId.equals(activityId)))
          .getSingleOrNull();

  Future<void> setPracticeTarget({
    required String activityId,
    required String kind,
    required double value,
  }) =>
      into(practiceTargets).insertOnConflictUpdate(
        PracticeTargetRow(
          activityId: activityId,
          kind: kind,
          value: value,
          updatedAt: DateTime.now(),
        ),
      );

  Future<void> clearPracticeTarget(String activityId) =>
      (delete(practiceTargets)..where((t) => t.activityId.equals(activityId)))
          .go();

  Stream<List<CycleDayRow>> watchCycleDays() =>
      (select(cycleDays)..orderBy([(t) => OrderingTerm.desc(t.day)])).watch();

  Future<List<CycleDayRow>> allCycleDays() =>
      (select(cycleDays)..orderBy([(t) => OrderingTerm.desc(t.day)])).get();

  /// Logs [day] as a period day. Idempotent, so a double tap is harmless.
  Future<void> addCycleDay(DateTime day, {bool endConfirmed = false}) {
    final normalised = DateTime(day.year, day.month, day.day);
    return into(cycleDays).insertOnConflictUpdate(
      CycleDayRow(
        day: normalised,
        endConfirmed: endConfirmed,
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<void> removeCycleDay(DateTime day) {
    final normalised = DateTime(day.year, day.month, day.day);
    return (delete(cycleDays)..where((t) => t.day.equals(normalised))).go();
  }

  /// Marks the run that [day] belongs to as ended, so predictions stop
  /// extending it at the user's average length.
  Future<void> confirmCycleEnd(DateTime day) {
    final normalised = DateTime(day.year, day.month, day.day);
    return (update(cycleDays)..where((t) => t.day.equals(normalised)))
        .write(const CycleDaysCompanion(endConfirmed: Value(true)));
  }

  Future<void> clearCycleDays() => delete(cycleDays).go();

  // ── My week (item 46) ─────────────────────────────────────────────────

  Stream<List<WeeklyPlanRow>> watchWeeklyPlan() => (select(weeklyPlans)
        ..orderBy([
          (t) => OrderingTerm.asc(t.weekday),
          (t) => OrderingTerm.asc(t.position),
        ]))
      .watch();

  Future<List<WeeklyPlanRow>> allWeeklyPlan() => (select(weeklyPlans)
        ..orderBy([
          (t) => OrderingTerm.asc(t.weekday),
          (t) => OrderingTerm.asc(t.position),
        ]))
      .get();

  /// Replaces one weekday's plan with [activityIds], in the given order.
  /// At most [kWeeklyPlanMaxPerDay] are kept; an empty list clears the day.
  Future<void> setWeeklyPlanDay(int weekday, List<String> activityIds) async {
    final kept = activityIds.take(kWeeklyPlanMaxPerDay).toList();
    await transaction(() async {
      await (delete(weeklyPlans)..where((t) => t.weekday.equals(weekday))).go();
      for (var i = 0; i < kept.length; i++) {
        await into(weeklyPlans).insert(
          WeeklyPlanRow(
            weekday: weekday,
            position: i + 1,
            activityId: kept[i],
            createdAt: DateTime.now(),
          ),
        );
      }
    });
  }

  Future<void> clearWeeklyPlan() => delete(weeklyPlans).go();

  Stream<List<PatternRow>> watchPatterns() =>
      (select(patterns)..orderBy([(t) => OrderingTerm.desc(t.lastConfirmed)]))
          .watch();

  Future<List<PatternRow>> allPatterns() =>
      (select(patterns)..orderBy([(t) => OrderingTerm.desc(t.lastConfirmed)]))
          .get();

  Future<PatternRow?> getPattern(String id) =>
      (select(patterns)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<void> upsertPattern({
    required String id,
    required String source,
    required String subject,
    required String claim,
    required String status,
    required List<String> evidenceIds,
    required int evidenceCount,
    required int matchCount,
    required DateTime firstSeen,
    required DateTime lastConfirmed,
    DateTime? endedAt,
    List<String> counterIds = const [],
    double? baseline,
  }) {
    return into(patterns).insertOnConflictUpdate(
      PatternsCompanion.insert(
        id: id,
        source: source,
        subject: subject,
        claim: claim,
        status: status,
        evidenceIdsJson: Value(jsonEncode(evidenceIds)),
        counterIdsJson: Value(jsonEncode(counterIds)),
        baseline: Value(baseline),
        evidenceCount: Value(evidenceCount),
        matchCount: Value(matchCount),
        firstSeen: firstSeen,
        lastConfirmed: lastConfirmed,
        endedAt: Value(endedAt),
      ),
    );
  }

  Future<int> deletePattern(String id) =>
      (delete(patterns)..where((t) => t.id.equals(id))).go();

  // ── Stored conversations ──────────────────────────────────────────────────

  Future<void> insertChatSession({
    required String id,
    required String personaId,
    required String title,
    required String backend,
    String? modelLabel,
    required DateTime startedAt,
  }) {
    return into(chatSessions).insert(
      ChatSessionsCompanion.insert(
        id: id,
        personaId: personaId,
        title: title,
        backend: Value(backend),
        modelLabel: Value(modelLabel),
        startedAt: startedAt,
        updatedAt: startedAt,
      ),
    );
  }

  /// Moves a conversation to the top of the history list, and takes a title
  /// if it does not have one yet.
  Future<void> touchChatSession(
    String id, {
    String? title,
    DateTime? at,
  }) {
    return (update(chatSessions)..where((t) => t.id.equals(id))).write(
      ChatSessionsCompanion(
        updatedAt: Value(at ?? DateTime.now()),
        title: title == null ? const Value.absent() : Value(title),
      ),
    );
  }

  Future<void> insertChatMessage({
    required String id,
    required String sessionId,
    required int ordinal,
    required bool fromUser,
    required String body,
    required DateTime createdAt,
  }) {
    return into(chatMessages).insertOnConflictUpdate(
      ChatMessagesCompanion.insert(
        id: id,
        sessionId: sessionId,
        ordinal: ordinal,
        fromUser: fromUser,
        body: body,
        createdAt: createdAt,
      ),
    );
  }

  /// A reply is written once, when it has finished arriving. Writing every
  /// token would be hundreds of writes per answer for a row nobody reads
  /// until the conversation is over.
  Future<void> updateChatMessageBody(String id, String body) {
    return (update(chatMessages)..where((t) => t.id.equals(id)))
        .write(ChatMessagesCompanion(body: Value(body)));
  }

  Stream<List<ChatSessionRow>> watchChatSessions() =>
      (select(chatSessions)..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .watch();

  Future<List<ChatSessionRow>> allChatSessions() =>
      (select(chatSessions)..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .get();

  Future<ChatSessionRow?> getChatSession(String id) =>
      (select(chatSessions)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Watched rather than fetched: opening the transcript of the conversation
  /// that is still in progress should not show a snapshot of it.
  Stream<List<ChatMessageRow>> watchChatMessagesFor(String sessionId) =>
      (select(chatMessages)
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => OrderingTerm.asc(t.ordinal)]))
          .watch();

  Future<List<ChatMessageRow>> chatMessagesFor(String sessionId) =>
      (select(chatMessages)
            ..where((t) => t.sessionId.equals(sessionId))
            ..orderBy([(t) => OrderingTerm.asc(t.ordinal)]))
          .get();

  /// Messages cascade with the row; `PRAGMA foreign_keys` is on in
  /// [beforeOpen], so this does not leave orphans behind.
  Future<int> deleteChatSession(String id) =>
      (delete(chatSessions)..where((t) => t.id.equals(id))).go();

  Future<void> deleteAllChatSessions() async {
    await batch((b) {
      b.deleteAll(chatMessages);
      b.deleteAll(chatSessions);
    });
  }

  Future<int> chatSessionsCount() => _countRows(chatSessions);

  Future<int> chatMessagesCount() => _countRows(chatMessages);

  /// Roughly what the stored conversations occupy, for the footprint screen.
  /// The text itself, not the page overhead around it — close enough to tell
  /// somebody whether this is worth clearing, and honest about being a sum
  /// of what was written rather than a file size.
  Future<int> chatHistoryBytes() async {
    final length = chatMessages.body.length.sum();
    final row = await (selectOnly(chatMessages)..addColumns([length]))
        .getSingleOrNull();
    return row?.read(length)?.toInt() ?? 0;
  }
}

/// The local vault (drift). One instance app-wide.
final databaseProvider = Provider<VyanaDatabase>((ref) {
  final db = VyanaDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Parses the comma-joined tag column into a clean list.
List<String> splitTags(String raw) => raw
    .split(',')
    .map((t) => t.trim())
    .where((t) => t.isNotEmpty)
    .toList(growable: false);
