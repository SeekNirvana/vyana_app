part of '../../main.dart';

/// What the user intends to do about today — the one *chosen* thing on Home,
/// as opposed to everything measured above the intent row.
///
/// Pre-set from the user's own weekday history (trains most Tuesdays → Tuesday
/// opens on Perform; Sunday is a rest day → Recover) and changed with one tap.
/// A pre-set intent *is* a selected intent: chip, read copy, practice tile and
/// play button all carry the intent colour on first paint.
enum DayIntent { recover, perform, settle }

extension DayIntentX on DayIntent {
  String get label => switch (this) {
        DayIntent.recover => 'Recover',
        DayIntent.perform => 'Perform',
        DayIntent.settle => 'Settle',
      };

  String get eyebrow => label.toUpperCase();

  Color hue(VyanaColors t) => switch (this) {
        DayIntent.recover => t.intentRecover,
        DayIntent.perform => t.intentPerform,
        DayIntent.settle => t.intentSettle,
      };

  Color soft(VyanaColors t) => switch (this) {
        DayIntent.recover => t.intentRecoverSoft,
        DayIntent.perform => t.intentPerformSoft,
        DayIntent.settle => t.intentSettleSoft,
      };

  static DayIntent? fromName(String? name) {
    if (name == null) return null;
    for (final i in DayIntent.values) {
      if (i.name == name) return i;
    }
    return null;
  }
}

/// Today's intent plus whether the user confirmed it. A pre-set intent is
/// still a selected intent (full colour on first paint); [confirmed] only
/// drives the dashed-vs-solid chip border.
class DayIntentState {
  const DayIntentState(this.intent, {required this.confirmed});
  final DayIntent? intent;
  final bool confirmed;
}

class DayIntentController extends StateNotifier<DayIntentState> {
  DayIntentController(this._ref)
      : super(const DayIntentState(null, confirmed: false)) {
    unawaited(_load());
    // Item 46: a planned sport day pre-sets Perform, but the pre-set is
    // derived once at launch — so planning a run in You left the chip on
    // whatever the weekday rule had already chosen. Re-derive when the plan
    // changes; a value the user confirmed is still never overwritten.
    _ref.listen<WeeklyPlan>(
      weeklyPlanProvider,
      (_, _) => unawaited(ensureToday()),
    );
  }

  DayIntent? get intent => state.intent;

  final Ref _ref;
  String? _loadedFor;
  bool _computing = false;

  static String _keyFor(DateTime day) =>
      'vyana.intent.${day.year}-${day.month}-${day.day}';

  static String _today() => _keyFor(DateTime.now());

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = DayIntentX.fromName(prefs.getString(_today()));
    _loadedFor = _today();
    if (stored != null) {
      state = DayIntentState(stored, confirmed: true);
      return;
    }
    await _preset();
  }

  /// Re-derive the pre-set when the day rolls over or ring data arrives; a
  /// value the user chose today is never overwritten. An unconfirmed pre-set
  /// is recomputed every time because the first one often runs before the
  /// cache hydrates, with no readiness score at all.
  Future<void> ensureToday() async {
    if (_loadedFor != _today()) {
      state = const DayIntentState(null, confirmed: false);
      await _load();
      return;
    }
    if (!state.confirmed) await _preset();
  }

  Future<void> _preset() async {
    if (_computing) return;
    _computing = true;
    try {
      final sessions =
          await _ref.read(databaseProvider).recentSessions(limit: 400);
      final ring = _ref.read(ringControllerProvider);
      final wellness = ring.currentWellnessState();
      final readiness = HomeDashboard.from(ring).readinessScore;
      // Item 46: a planned sport or strength day opens on Perform — still
      // dashed until the user confirms it. Otherwise the weekday rule stands.
      final planned = plannedIntentFor(
        _ref.read(weeklyPlanProvider),
        DateTime.now(),
      );
      if (planned != null) {
        if (mounted && !state.confirmed && state.intent != planned) {
          state = DayIntentState(planned, confirmed: false);
        }
        return;
      }
      final intent = presetIntent(
        now: DateTime.now(),
        sessionStarts: [
          for (final s in sessions)
            if (s.category == 'sport') s.startedAt,
        ],
        readiness: readiness,
        tense: wellness.signals.any(
          (s) => s.label == 'Calm' && s.tone == WellnessTone.watch,
        ),
      );
      if (mounted && !state.confirmed && state.intent != intent) {
        state = DayIntentState(intent, confirmed: false);
      }
    } finally {
      _computing = false;
    }
  }

  Future<void> set(DayIntent intent) async {
    state = DayIntentState(intent, confirmed: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_today(), intent.name);
  }
}

/// Pure pre-set rule, kept testable. Looks at the same weekday over the last
/// six weeks: a training habit on that weekday opens on Perform, a consistent
/// rest day on Recover. Without a weekday habit, the body decides: a tense
/// stress signal opens on Settle, low readiness on Recover, otherwise Perform.
DayIntent presetIntent({
  required DateTime now,
  required List<DateTime> sessionStarts,
  int? readiness,
  bool tense = false,
}) {
  final today = DateTime(now.year, now.month, now.day);
  var sameWeekdays = 0;
  var trained = 0;
  for (var week = 1; week <= 6; week++) {
    final day = today.subtract(Duration(days: 7 * week));
    sameWeekdays++;
    final didTrain = sessionStarts.any((s) =>
        s.year == day.year && s.month == day.month && s.day == day.day);
    if (didTrain) trained++;
  }
  final anyHistory = sessionStarts.any(
    (s) => today.difference(s).inDays <= 42,
  );
  if (readiness != null && readiness < 50) return DayIntent.recover;
  if (tense) return DayIntent.settle;
  if (anyHistory) {
    if (trained * 2 >= sameWeekdays) return DayIntent.perform;
    return DayIntent.recover;
  }
  if (readiness != null && readiness >= 70) return DayIntent.perform;
  return DayIntent.recover;
}

final dayIntentProvider =
    StateNotifierProvider<DayIntentController, DayIntentState>(
  (ref) => DayIntentController(ref),
);

/// One sentence describing the *day* rather than the numbers; changes with the
/// selected intent so the chosen half of Home reads as a plan, not a report.
String readSentenceFor(
  DayIntent intent,
  WellnessState state,
  HomeDashboard dashboard,
) {
  final score = dashboard.readinessScore;
  // Bug 36: before last night has arrived nothing is known about today, so
  // any sentence about capacity would be a guess dressed as a read.
  if (dashboard.syncPending) {
    return 'Your ring is still handing over last night. Today\'s read '
        'settles in shortly.';
  }
  final hasData = state.hasData || score != null;
  if (!hasData) {
    return 'Sync your ring and today\'s read settles in here.';
  }
  final low = score != null && score < 50;
  final high = score != null && score >= 70;
  switch (intent) {
    case DayIntent.recover:
      if (low) {
        return 'Your body is asking for rest. Today is for giving it that, '
            'not for pushing through.';
      }
      if (high) {
        return 'Your body did the repair work overnight. Today is for '
            'protecting it, not spending it.';
      }
      return 'A little below your best. Keep the day light and let recovery '
          'catch up on its own.';
    case DayIntent.perform:
      if (high) {
        return 'You have real capacity today. A hard session will land well '
            'and you\'ll absorb it.';
      }
      if (low) {
        return 'Capacity is thin today. If you train, keep it short and '
            'easy — the hard day will keep.';
      }
      return 'There is room for a steady session today. Save the hardest '
          'effort for a better-rested morning.';
    case DayIntent.settle:
      final tense = state.signals.any(
        (s) => s.label == 'Calm' && s.tone == WellnessTone.watch,
      );
      if (tense) {
        return 'Your system is running hot. Keep the day level and it will '
            'come back down on its own.';
      }
      return 'Nothing is pulling you off balance. Keep the day even and '
          'protect the calm you already have.';
  }
}

/// Today's suggested practice for an intent — the same practice on Home and
/// Practice, from one rule.
String suggestedPracticeFor(
  DayIntent intent,
  WellnessState state,
  int? readiness,
  HomeMoment moment,
) {
  // Recover → Yoga Nidra / body scan, Perform → HRV breathing (primes a hard
  // session), Settle → breathwork. Always a short practice — the suggestion
  // is a dose of four minutes or less, not a workout.
  switch (intent) {
    case DayIntent.recover:
      return moment == HomeMoment.day && readiness != null && readiness >= 50
          ? 'bodyScan'
          : 'yogaNidra';
    case DayIntent.perform:
      return 'hrvBreathing';
    case DayIntent.settle:
      return 'breathwork';
  }
}

// ── The day's suggestion (bug 45) ─────────────────────────────────────────
// One card, in one place, choosing by HomeMoment. The morning keeps the short
// practice it always had; the afternoon suggests something the user actually
// does; the evening winds down. One rule, so Home and the Practice tab can
// never show two different "suggested today".

/// Gentle movement — what Recover suggests, and the only thing suggested at
/// all when readiness is under [kGentleOnlyReadiness].
const Set<String> kGentlePracticeIds = {
  'walk',
  'yogaFlow',
  'stretching',
  'mobility',
  'swimming',
};

/// What Settle suggests during the day.
const Set<String> kSettlePracticeIds = {'walk', 'yogaFlow', 'walkingMed'};

/// Below this, only gentle practices are suggested whatever the intent.
const int kGentleOnlyReadiness = 50;

/// The evening rotation, in order, at their catalogue lengths.
const List<String> kWindDownRotation = ['bodyScan', 'yogaNidra', 'soundBath'];

/// After this hour the wind-down may be Lucid Dreaming instead, on alternate
/// nights — it is a pre-sleep practice, so it is wrong at 18:00.
const int kLucidDreamingFromHour = 21;

/// What the suggestion card shows right now.
class HomeSuggestion {
  const HomeSuggestion({
    required this.activityId,
    required this.heading,
    required this.reason,
    this.minutes,
    this.meta,
    this.offerPin = false,
    this.canSkipToday = false,
    this.setsTarget = true,
    this.lowReadinessAlternative,
  });

  final String activityId;

  /// "Suggested practice" · "Suggested activity" · "Wind down" ·
  /// "Planned today" (item 46).
  final String heading;

  final String reason;

  /// What the card opens with. The morning slot is capped at
  /// [kSuggestedMaxMinutes]; the others use the practice's own length.
  /// Item 93: null when the app does not know a length for this practice.
  /// The card shows no minutes rather than a borrowed number.
  final int? minutes;

  /// The mono line in the card — "YOUR USUAL · 32 MIN", "PLANNED · 2 OF 3".
  final String? meta;

  /// Bug 45: shown when the suggestion came from a fallback rather than a
  /// pin, so the user can make it a pin in one tap.
  final bool offerPin;

  /// Item 94: whether this is a planned practice that can be stood down for
  /// today. Only the Planned card offers it — "Not today" on an ordinary
  /// suggestion would be refusing something nobody asked for.
  final bool canSkipToday;

  /// The day slot opens the practice with no target set.
  final bool setsTarget;

  /// Item 46: a gentler practice offered under a planned one on a low
  /// readiness day. Never swapped silently.
  final String? lowReadinessAlternative;

  Activity get activity =>
      activityById(activityId) ?? activityById('breathwork')!;
}

/// Suggested length in minutes — always four or less. A suggestion is the
/// smallest useful dose (rest 4 · prime 2 · settle 3), never the catalogue's
/// full default; the user can lengthen it on the activity screen.
///
/// Bug 45: the cap applies to the **morning slot only**. A 4-minute cap on an
/// afternoon walk or an evening Yoga Nidra would make both meaningless.
const int kSuggestedMaxMinutes = 4;

int suggestedMinutesFor(DayIntent intent, Activity activity) {
  final short = switch (intent) {
    DayIntent.recover => 4,
    DayIntent.perform => 2,
    DayIntent.settle => 3,
  };
  return math.min(math.min(short, kSuggestedMaxMinutes), activity.dur);
}

/// Whether [a] is something to suggest for [intent] right now.
bool _fitsIntent(Activity a, DayIntent intent, int? readiness) {
  // The safety rule first: a tired body gets gentle whatever the chip says.
  final gentleOnly = readiness != null && readiness < kGentleOnlyReadiness;
  if (gentleOnly) return kGentlePracticeIds.contains(a.id);
  return switch (intent) {
    DayIntent.perform => a.cat == 'sport' || a.kind == 'strength',
    DayIntent.recover => kGentlePracticeIds.contains(a.id),
    DayIntent.settle => kSettlePracticeIds.contains(a.id),
  };
}

/// The mindfulness practice each intent falls back to when the user has no
/// history to suggest from. Catalogue length, catalogue practice.
/// Item 84 (bug 45): [todaysFinished] so the last resort does not suggest
/// the practice that was just finished. The others all check; this one did
/// not, and it is the one reached when nothing else fits.
String _mindfulnessFallback(
  DayIntent intent,
  int? readiness,
  List<SessionRow> todaysFinished,
) {
  final done = {for (final s in todaysFinished) s.vyanaActivityType};
  final preferred = readiness != null && readiness < kGentleOnlyReadiness
      ? 'bodyScan'
      : switch (intent) {
          DayIntent.recover => 'bodyScan',
          DayIntent.perform => 'hrvBreathing',
          DayIntent.settle => 'walkingMed',
        };
  if (!done.contains(preferred)) return preferred;
  // Anything gentle that has not been done yet, then the preferred one
  // again — suggesting a repeat is better than suggesting nothing.
  for (final id in kGentlePracticeIds) {
    if (!done.contains(id)) return id;
  }
  return preferred;
}

/// "YOUR USUAL · 32 MIN" — the median of the user's last five sessions of
/// this practice, or the catalogue default when they have never done it.
/// How many finished sessions make a habit worth calling "your usual".
///
/// Item 93: three. Below that there is no usual, and the catalogue number
/// that used to stand in for one claimed a habit the person did not have —
/// "YOUR USUAL · 15 MIN" for a practice never done once.
const int kUsualMinutesNeedsSessions = 3;

/// The median length of the last few sessions of [activityId], or null.
///
/// Item 93: null, not a catalogue fallback. A length shown on a card reads
/// as something the app knows about you, so it has to be something the app
/// knows about you. [lengthLabelFor] is what decides what to show instead.
int? usualMinutesFor(String activityId, List<SessionRow> history) {
  final durations = <int>[
    for (final s in history)
      if (s.vyanaActivityType == activityId && s.endedAt != null)
        // Item 80: the same minutes every other screen reports, so "your
        // usual" cannot be longer than the sessions it was taken from.
        sessionMinutes(
          summaryJson: s.summaryJson,
          startedAt: s.startedAt,
          endedAt: s.endedAt,
        ),
  ].where((m) => m > 0).take(5).toList()
    ..sort();
  if (durations.length < kUsualMinutesNeedsSessions) return null;
  return durations[durations.length ~/ 2];
}

/// The length to show beside a practice, or null for none at all.
///
/// Item 93: three cases, in order.
///
/// * A timed practice — guided audio, a breath pacer, a guided sequence —
///   always shows its own length. That is a fact about the practice, not a
///   claim about the person: a fifteen-minute body scan is fifteen minutes
///   whether or not anyone has ever done it.
/// * Otherwise, the person's own usual, once there are enough sessions to
///   mean it.
/// * Otherwise nothing. No minutes is honest; a borrowed number is not.
String? lengthLabelFor(String activityId, List<SessionRow> history) {
  final activity = activityById(activityId);
  if (activity != null && activity.isTimed) {
    final fixed = activity.dur;
    if (fixed > 0) return '$fixed MIN';
  }
  final usual = usualMinutesFor(activityId, history);
  return usual == null ? null : 'YOUR USUAL · $usual MIN';
}

/// The minutes to open a practice with, or null to leave it open-ended.
int? openWithMinutesFor(String activityId, List<SessionRow> history) {
  final activity = activityById(activityId);
  if (activity != null && activity.isTimed && activity.dur > 0) {
    return activity.dur;
  }
  return usualMinutesFor(activityId, history);
}

/// The wind-down practice for [now]. Rotates day by day so the evening is not
/// the same twenty minutes for ever; after [kLucidDreamingFromHour] it is
/// Lucid Dreaming on alternate nights.
String windDownFor(DateTime now) {
  final day = int.parse(
    '${now.year}${now.month.toString().padLeft(2, '0')}'
    '${now.day.toString().padLeft(2, '0')}',
  );
  if (now.hour >= kLucidDreamingFromHour && day.isEven) {
    return kLucidDreamingId;
  }
  return kWindDownRotation[day % kWindDownRotation.length];
}

/// A gentler practice to offer beside a planned one on a low-readiness day
/// (item 46). Uses the same gentle rule as the day slot.
/// [besides] is the practice already being offered. Item 79: without it the
/// alternative could be the planned practice itself, so a planned Walk on a
/// low-readiness day came with "Try Walk instead?" underneath — which reads
/// as a mistake, because it is one.
String? _gentleAlternativeFor(
  DayIntent intent,
  List<String> pins,
  List<SessionRow> todaysFinished, {
  String? besides,
}) {
  final done = {for (final s in todaysFinished) s.vyanaActivityType};
  bool usable(String id) => id != besides && !done.contains(id);
  for (final id in pins) {
    if (kGentlePracticeIds.contains(id) && usable(id)) return id;
  }
  for (final id in kGentlePracticeIds) {
    if (usable(id)) return id;
  }
  return null;
}

/// The whole rule behind the one suggestion card (bug 45), pure so Home, the
/// Practice tab and the tests all read the same answer.
///
/// [history] is every finished session, newest first. [todaysFinished] is
/// today's, so a practice already done is not suggested again.
HomeSuggestion homeSuggestionFor({
  required DayIntent intent,
  required WellnessState state,
  required int? readiness,
  required HomeMoment moment,
  required DateTime now,
  /// Item 94: planned practices stood down for today. The plan is
  /// unchanged; these are simply not on offer.
  Set<String> skippedToday = const <String>{},
  List<String> pins = const [],
  List<SessionRow> history = const [],
  List<SessionRow> todaysFinished = const [],
  WeeklyPlan plan = WeeklyPlan.empty,
  bool tracksBody = true,
}) {
  // Item 46: a planned day replaces the day suggestion, and the morning's
  // short practice too when the user usually trains before noon. Each stays
  // until it is done or 22:00 — after that the evening wind-down takes over.
  final planned = plannedStateFor(
    plan: plan,
    now: now,
    todaysFinished: todaysFinished,
    history: history,
    skippedToday: skippedToday,
  );
  if (planned != null) {
    final gentle = readiness != null && readiness < kGentleOnlyReadiness
        ? _gentleAlternativeFor(
            intent,
            pins,
            todaysFinished,
            besides: planned.activityId,
          )
        : null;
    return HomeSuggestion(
      activityId: planned.activityId,
      heading: 'Planned today',
      reason: suggestedReasonFor(intent, readiness, tracksBody: tracksBody),
      minutes: openWithMinutesFor(planned.activityId, history),
      // Item 93: "PLANNED · 2 OF 3" on its own when there is no length to
      // give. The plan stores no length, and a number beside it read as if
      // it did.
      meta: planned.meta(lengthLabelFor(planned.activityId, history)),
      setsTarget: false,
      // Never swapped silently: the plan stands, with one line underneath.
      lowReadinessAlternative: gentle,
      canSkipToday: true,
    );
  }

  // Item 131 (decided 16 Nov): when the suggested practice is finished,
  // the card moves on rather than keeping it as the suggestion until the
  // slot changes. The finished one stays under "Done today".
  final doneToday = {
    for (final s in todaysFinished) s.vyanaActivityType,
  };

  switch (moment) {
    case HomeMoment.morning:
      // Unchanged: the short practice, four minutes or less.
      final id = suggestedPracticeFor(intent, state, readiness, moment);
      if (doneToday.contains(id)) {
        // Morning practice done: the midday suggestion, early.
        return _daySlotSuggestion(
          intent: intent,
          readiness: readiness,
          pins: pins,
          history: history,
          todaysFinished: todaysFinished,
          tracksBody: tracksBody,
        );
      }
      final activity = activityById(id) ?? activityById('breathwork')!;
      return HomeSuggestion(
        activityId: id,
        heading: 'Suggested practice',
        reason: suggestedReasonFor(intent, readiness, tracksBody: tracksBody),
        minutes: suggestedMinutesFor(intent, activity),
      );

    case HomeMoment.night:
      // Item 131: the next wind-down practice not done tonight — Yoga
      // Nidra after Body Scan — and nothing new once all are done.
      final tonight = _doneTonight(now, history, todaysFinished);
      final first = windDownFor(now);
      final rotation = [
        first,
        for (final id in kWindDownRotation)
          if (id != first) id,
      ];
      final id = rotation.where((id) => !tonight.contains(id)).firstOrNull;
      if (id == null) {
        // All done tonight. The card stays on the last one, now ticked,
        // rather than offering something new at bedtime.
        return HomeSuggestion(
          activityId: first,
          heading: 'Wind down',
          reason: 'Helps your body and mind settle before sleep',
          minutes: activityById(first)?.dur ?? 15,
        );
      }
      return HomeSuggestion(
        activityId: id,
        heading: 'Wind down',
        reason: 'Helps your body and mind settle before sleep',
        minutes: activityById(id)?.dur ?? 15,
      );

    case HomeMoment.day:
      return _daySlotSuggestion(
        intent: intent,
        readiness: readiness,
        pins: pins,
        history: history,
        todaysFinished: todaysFinished,
        tracksBody: tracksBody,
      );
  }
}

/// Item 131: what was finished this evening, which after midnight is still
/// "tonight" — anything ended since 18:00 of the evening that began it.
Set<String> _doneTonight(
  DateTime now,
  List<SessionRow> history,
  List<SessionRow> todaysFinished,
) {
  final eveningDay = now.hour < 5 ? now.subtract(const Duration(days: 1)) : now;
  final since = DateTime(eveningDay.year, eveningDay.month, eveningDay.day, 18);
  return {
    for (final s in [...history, ...todaysFinished])
      if (s.endedAt case final ended? when !ended.isBefore(since))
        s.vyanaActivityType,
  };
}

/// The day slot's rule (bug 45): a pin that fits, then something done
/// before, then a catalogue mindfulness practice — never one done today.
/// Item 131: also what the morning moves on to once its practice is done.
HomeSuggestion _daySlotSuggestion({
  required DayIntent intent,
  required int? readiness,
  required List<String> pins,
  required List<SessionRow> history,
  required List<SessionRow> todaysFinished,
  required bool tracksBody,
}) {
  final doneToday = {
    for (final s in todaysFinished) s.vyanaActivityType,
  };
  bool usable(String id) {
    final a = activityById(id);
    return a != null &&
        !doneToday.contains(id) &&
        _fitsIntent(a, intent, readiness);
  }

  HomeSuggestion day(String id, {required bool offerPin}) =>
      HomeSuggestion(
        activityId: id,
        heading: 'Suggested activity',
        reason: suggestedReasonFor(intent, readiness, tracksBody: tracksBody),
        minutes: openWithMinutesFor(id, history),
        meta: lengthLabelFor(id, history),
        offerPin: offerPin,
        // The day slot opens the practice with no target set.
        setsTarget: false,
      );

  // 1 · a pin that fits.
  for (final id in pins) {
    if (usable(id)) return day(id, offerPin: false);
  }
  // 2 · something done before, most recent first, even if not pinned.
  final seen = <String>{};
  for (final s in history) {
    final id = s.vyanaActivityType;
    if (!seen.add(id)) continue;
    if (usable(id)) return day(id, offerPin: true);
  }
  // 3 · a mindfulness practice from the catalogue, at its own length.
  //
  // Item 84 (bug 45): the catalogue one, and not called "your usual".
  // It was labelled "YOUR USUAL · 15 MIN" for a practice the person had
  // never done once — a number presented as their own history when it
  // came out of a list. And the fallback ignored what was done today,
  // so finishing a body scan could be answered by suggesting a body
  // scan.
  final id = _mindfulnessFallback(intent, readiness, todaysFinished);
  // Item 93 supersedes the 45 point in item 84: the same rule as
  // everywhere else. These are the gentle mindfulness practices, which
  // are timed, so the fallback does show its length — as a fact about
  // the practice rather than a claim about the person.
  return HomeSuggestion(
    activityId: id,
    heading: 'Suggested activity',
    reason: suggestedReasonFor(intent, readiness, tracksBody: tracksBody),
    minutes: openWithMinutesFor(id, history),
    meta: lengthLabelFor(id, history),
    offerPin: true,
    setsTarget: false,
  );
}

/// The one-line reason under the suggested-practice heading.
String suggestedReasonFor(
  DayIntent intent,
  int? readiness, {
  bool tracksBody = true,
}) {
  if (!tracksBody) {
    return switch (intent) {
      DayIntent.recover => 'An easy way to rest today',
      DayIntent.perform => 'Primes you before a hard session',
      DayIntent.settle => 'Helps a busy mind slow down',
    };
  }
  switch (intent) {
    case DayIntent.recover:
      return readiness != null && readiness < 50
          ? 'Gives your body the rest it is asking for'
          : 'Holds the recovery you already earned';
    case DayIntent.perform:
      return 'Primes you before a hard session';
    case DayIntent.settle:
      return 'Brings a climbing stress line down fastest';
  }
}
