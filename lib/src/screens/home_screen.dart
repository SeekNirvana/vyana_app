part of '../../main.dart';

/// Home answers "how am I today" — one read, three metrics, one suggested
/// action. Not a catalogue and not a dashboard.
///
/// There is a split here that matters more than any layout decision:
/// everything above the intent row is *measured* (what your body did, which
/// you did not choose) and everything below is *chosen* (what you intend to
/// do about it). Intent colour never touches the score.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(dayIntentProvider.notifier).ensureToday());
      // Bug 13(e): look for a session the OS killed, so a lost walk can be
      // resumed or closed instead of staying open forever.
      unawaited(
        ref.read(sessionControllerProvider).findRecoverableSession(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(ringControllerProvider);
    final dashboard = HomeDashboard.from(controller);
    final state = controller.currentWellnessState();
    final hasRing = controller.hasRingContext;
    final moment = homeMomentAt(DateTime.now());
    final intentState = ref.watch(dayIntentProvider);
    final intent = intentState.intent ?? DayIntent.recover;
    final stale =
        ringUiStateOf(controller) == RingUiState.stale ||
        ringUiStateOf(controller) == RingUiState.disconnected;

    // Re-derive the pre-set once ring data lands (the first build may run
    // before the cache hydrates). The controller is one ChangeNotifier
    // instance, so listen to the derived score, not the object.
    ref.listen<int?>(
      ringControllerProvider.select(
        (c) => HomeDashboard.from(c).readinessScore,
      ),
      (prev, next) {
        if (prev != next) {
          unawaited(ref.read(dayIntentProvider.notifier).ensureToday());
        }
      },
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 176),
      children: [
        const RecoveredSessionLine(),
        const BatterySettingsLine(),
        _HomeHeader(controller: controller),
        if (!hasRing) ...[
          const SizedBox(height: 6),
          _DiscoverRingPanel(controller: controller),
          const SizedBox(height: 18),
        ],
        // ── Measured ───────────────────────────────────────────────────────
        // "Check vitals" runs the hands-off Monitor-all-vitals pass (the
        // eyebrow shows progress); Metrics is one tap away on the nav.
        // Every ring that takes readings has this same block. What fills it
        // depends on what the ring measures.
        if (controller.tracksBody || controller.takesReadings) ...[
          QuietHeading(
            "Today's read",
            action: !hasRing
                ? null
                : !controller.allVitalsRunning
                ? 'Check vitals'
                : controller.canCancelReading
                ? 'Cancel'
                : 'Checking…',
            onAction: !controller.allVitalsRunning
                ? () => unawaited(controller.runAllVitals())
                : controller.canCancelReading
                ? () => unawaited(controller.cancelReading())
                : null,
          ),
          const SizedBox(height: 14),
          if (controller.tracksBody)
            _ReadinessRead(
              controller: controller,
              dashboard: dashboard,
              state: state,
              intent: intent,
              stale: stale,
              hasRing: hasRing,
            )
          else
            _CheckedRead(controller: controller),
          const SizedBox(height: 16),
          _MetricCards(
            controller: controller,
            dashboard: dashboard,
            stale: stale,
            hasRing: hasRing,
          ),
          // Bug 14(d): the one correction the app offers for a night the ring
          // ended at a brief waking. Sits under the Sleep card it concerns.
          _SleptOnPrompt(controller: controller),
        ],
        // Item 108: once, after the first sync, the one sentence about
        // where history lives, with the answer to it.
        _FirstSyncBackupCard(hasSynced: controller.lastSyncedAt != null),
        // ── Chosen ─────────────────────────────────────────────────────────
        const SizedBox(height: 22),
        const IntentRow(),
        const SizedBox(height: 22),
        _SuggestedPractice(
          intent: intent,
          state: state,
          readiness: dashboard.readinessScore,
          moment: moment,
        ),
        if (controller.canHoldToTalk) ...[
          const SizedBox(height: 22),
          const _HoldToTalkCard(),
        ],
      ],
    );
  }
}

enum HomeMoment { morning, day, night }

HomeMoment homeMomentAt(DateTime time) {
  if (time.hour >= 5 && time.hour < 12) return HomeMoment.morning;
  if (time.hour >= 18 || time.hour < 5) return HomeMoment.night;
  return HomeMoment.day;
}

// ── Header ──────────────────────────────────────────────────────────────────

class _HomeHeader extends ConsumerWidget {
  const _HomeHeader({required this.controller});
  final RingController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final c = controller;
    final greeting = ref
        .watch(userProfileProvider)
        .maybeWhen(data: (p) => p.homeGreeting, orElse: () => 'Welcome');
    var eyebrow = ringEyebrowFor(c, t);
    if (c.allVitalsRunning) {
      final total = c.allVitalsTotal;
      final done = c.allVitalsDone;
      final label = c.allVitalsCurrentLabel;
      eyebrow = (
        text: total == 0
            ? 'READING YOUR VITALS'
            : 'READING${label == null ? '' : ' $label'} · $done OF $total',
        color: t.gold,
        pulse: true,
      );
    }
    final battery = c.batteryPercent;
    final uiState = ringUiStateOf(c);

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 20),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => openScanner(context, c),
            child: const Seal(size: 34),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    RingStatusDot(color: eyebrow.color, pulse: eyebrow.pulse),
                    const SizedBox(width: 7),
                    Flexible(
                      child: MonoEyebrow(
                        eyebrow.text,
                        color: eyebrow.color,
                        size: 12,
                        // "ON THE CHARGER · 28%" and "LAST SYNC 14 HOURS
                        // AGO" end in the number, so on a narrow screen or
                        // at a large text scale this line shrinks rather
                        // than ellipsizing its tail away.
                        shrinkToFit: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  greeting,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyanaType.label.copyWith(
                    color: t.text,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (c.hasRingContext)
            _RingPill(
              state: uiState,
              battery: battery,
              live: c.isConnected,
              onTap: () => switch (uiState) {
                RingUiState.disconnected => unawaited(
                  reconnectWithFeedback(context, c),
                ),
                RingUiState.stale => unawaited(
                  syncRingWithFeedback(context, c),
                ),
                // Bug 48: taps are ignored while an attempt runs, rather
                // than opening the ring screen on top of it.
                RingUiState.connecting => null,
                _ => openScanner(context, c),
              },
            ),
        ],
      ),
    );
  }
}

/// Battery pill with a live status dot; becomes SYNC / CONNECT when the ring
/// needs it, so the fix lives in the header too.
class _RingPill extends StatelessWidget {
  const _RingPill({
    required this.state,
    required this.battery,
    required this.live,
    required this.onTap,
  });

  final RingUiState state;
  final int? battery;

  /// Connected right now — the dot is green and pulsing only then; a
  /// last-known battery while out of reach shows with a grey dot.
  final bool live;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final (label, tone, filled, icon) = switch (state) {
      RingUiState.stale => ('SYNC', t.gold, true, 'refresh'),
      RingUiState.disconnected => ('CONNECT', t.qPoor, true, 'bluetooth'),
      RingUiState.syncing => (
        battery == null ? 'SYNCING' : '$battery%',
        t.gold,
        false,
        'refresh',
      ),
      // Bug 48: the tap is answered on the pill itself — gold, because
      // reaching the ring is a ring-sync state, with the icon turning.
      RingUiState.connecting => ('CONNECTING…', t.gold, true, 'refresh'),
      // Bug 43: charging is neither a sync state nor a verdict, so it is
      // grey — never the gold of a sync or the green of a good reading.
      RingUiState.charging => (
        battery == null ? 'CHARGING' : '$battery%',
        t.textSec,
        false,
        'batteryCharging',
      ),
      _ => (
        battery == null ? 'RING' : '$battery%',
        live ? t.textSec : t.mutedInk,
        false,
        null,
      ),
    };
    // The charging pill keeps its own hairline rather than the shared border,
    // so the mock's rgba(143,163,155,.4) is exactly what is drawn.
    final borderTone = state == RingUiState.charging
        ? t.mutedInk.withValues(alpha: 0.4)
        : (filled ? tone : t.border);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(100),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
          decoration: BoxDecoration(
            color: filled ? tone.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: borderTone),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                if (state == RingUiState.connecting)
                  SpinningIcon(icon: icon, size: 13, color: tone)
                else
                  VyanaIcon(icon, size: 13, color: tone),
                const SizedBox(width: 5),
              ] else ...[
                RingStatusDot(color: live ? t.qGood : t.mutedInk, pulse: live),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: VyanaType.mono,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tone,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today's read for a ring that measures only when asked, in the place where
/// readiness is for the others. It has no score, so the circle has no number:
/// one there would pass for readiness.
class _CheckedRead extends StatelessWidget {
  const _CheckedRead({required this.controller});

  final RingController controller;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final checks = _checksToday(controller);
    final read = [
      for (final check in checks) ?check.last,
    ];
    final running = controller.allVitalsRunning;
    final failed = controller.allVitalsPhase == AllVitalsPhase.failed;
    final none = scoreLook(null, t);
    final color = read.isEmpty && !running ? none.hue : t.green;
    final newest = read.isEmpty
        ? null
        : read.map((p) => p.time).reduce((a, b) => a.isAfter(b) ? a : b);
    // Or a check that read nothing looks like one that went well, because the
    // earlier reading is still here. A later reading settles it.
    final finished = controller.allVitalsFinishedAt;
    final missed = controller.allVitalsMissedSome &&
        finished != null &&
        DateUtils.isSameDay(finished, DateTime.now()) &&
        !(newest?.isAfter(finished) ?? false);
    final message =
        running || failed || missed ? controller.allVitalsMessage : null;
    int? valueOf(VitalsMetricKind kind) => checks
        .where((check) => check.kind == kind)
        .firstOrNull
        ?.last
        ?.value
        .round();
    final total = running ? controller.allVitalsTotal : checks.length;
    final done = running ? controller.allVitalsDone : read.length;
    return _ReadFrame(
      progress: total == 0 ? 0 : 100 * done / total,
      color: color,
      center: read.isEmpty && !running
          ? null
          : VyanaIcon('heart', size: 34, color: color),
      word: running
          ? 'Checking'
          : newest == null
          ? none.state
          : 'Checked',
      note: running
          ? '$done OF $total'
          : newest == null
          ? 'NO READING YET'
          : 'TODAY AT ${_clockOrDate(newest)}',
      noteColor: none.soft,
      sentence: message ??
          (newest == null
              ? 'Wear your ring snugly, rest your hand and tap Check vitals. '
                  'It takes about two minutes.'
              : wellnessResultSentence(
                  WellnessState.fromCheck(
                    heartRate: valueOf(VitalsMetricKind.heartRate),
                    bloodOxygen: valueOf(VitalsMetricKind.spo2),
                  ),
                )),
    );
  }
}

/// What Check vitals reads on a ring that measures only when asked, with
/// today's last reading of each.
List<({VitalsMetricKind kind, VitalHistoryPoint? last})> _checksToday(
  RingController controller,
) {
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  final features = controller.features;
  return [
    for (final (kind, key) in const [
      (VitalsMetricKind.heartRate, 'isSupportHeartRate'),
      (VitalsMetricKind.spo2, 'isSupportBloodOxygen'),
    ])
      if (features?.supports(key) ?? true)
        (
          kind: kind,
          last: _readingToday(vitalHistoryPoints(controller.history, kind), day),
        ),
  ];
}

/// The cards of a ring that measures only when asked: today's last reading of
/// each, and the day's steps. No arrows, because there is no base to compare
/// with.
List<HomeMetricCardData> checkedMetricCards(
  RingController c,
  HomeDashboard dashboard,
  VyanaColors t,
) {
  HomeMetricCardData card({
    required VitalsMetricKind kind,
    required String label,
    required String icon,
    required Color ink,
    required String unit,
    required int? value,
    required String word,
    String quality = 'level',
  }) =>
      HomeMetricCardData(
        kind: kind,
        label: label,
        icon: icon,
        ink: ink,
        unit: unit,
        value: value == null ? null : _thousands(value),
        verdict: value == null ? 'No reading' : word,
        quality: value == null ? 'none' : quality,
        direction: null,
      );
  return [
    for (final (:kind, :last) in _checksToday(c))
      if (kind == VitalsMetricKind.heartRate)
        card(
          kind: kind,
          label: 'HEART',
          icon: 'heart',
          ink: t.idRestHr,
          unit: ' bpm',
          value: last?.value.round(),
          word: WellnessState.fromCheck(heartRate: last?.value.round())
              .signals
              .map((signal) => signal.reading)
              .join(),
        )
      else
        card(
          kind: kind,
          label: 'OXYGEN',
          icon: 'drop',
          ink: t.idOther,
          unit: ' %',
          value: last?.value.round(),
          word: WellnessState.fromCheck(bloodOxygen: last?.value.round())
              .signals
              .map((signal) => signal.reading)
              .join(),
        ),
    if (c.countsSteps)
      card(
        kind: VitalsMetricKind.steps,
        label: 'STEPS',
        icon: 'walk',
        ink: t.idOther,
        unit: '',
        value: dashboard.todaySteps,
        word: 'Today',
      ),
  ];
}

/// Speaking to the phone by holding the ring, for a ring that tracks no
/// nights and days.
class _HoldToTalkCard extends ConsumerWidget {
  const _HoldToTalkCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final usesPhoneMic =
        ref.watch(ringVoiceProvider.select((v) => v.usesPhoneMic));
    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      onTap: () => openVoiceNotes(context),
      child: Row(
        children: [
          VyanaIcon('mic', size: 20, color: t.green),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hold your ring and speak',
                  style: VyanaType.label.copyWith(color: t.text, fontSize: 16.5),
                ),
                const SizedBox(height: 4),
                Text(
                  '${usesPhoneMic ? 'Your phone listens while you hold it, '
                      'with Vyana open. ' : ''}'
                  'Nova answers if she is set up. Otherwise it is kept with '
                  'your voice notes.',
                  style:
                      VyanaType.bodySm.copyWith(color: t.textSec, height: 1.45),
                ),
              ],
            ),
          ),
          VyanaIcon('chevR', size: 18, color: t.textMuted),
        ],
      ),
    );
  }
}

// ── Readiness ───────────────────────────────────────────────────────────────

/// 104px arc around a 38px score, state word beside it, then one sentence
/// describing the day. Unboxed — nothing competes with it.
class _ReadinessRead extends StatelessWidget {
  const _ReadinessRead({
    required this.controller,
    required this.dashboard,
    required this.state,
    required this.intent,
    required this.stale,
    required this.hasRing,
  });

  final RingController controller;
  final HomeDashboard dashboard;
  final WellnessState state;
  final DayIntent intent;
  final bool stale;
  final bool hasRing;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final score = dashboard.readinessScore;
    final pending = dashboard.syncPending;
    final look = scoreLook(score, t, hrvOnly: dashboard.readinessIsHrvOnly);
    final series = readinessSeries(controller.history, 30);
    final avg = series.isEmpty
        ? null
        : (series.map((e) => e.score).reduce((a, b) => a + b) / series.length)
              .round();
    final String note;
    final Color noteColor;
    // Bug 14/17: when readiness came from HRV alone, the score line has to
    // say so — otherwise a number built on no sleep data reads as a full one.
    final sourceNote = dashboard.readinessSourceNote;
    // Bug 36: pending comes before stale. In the first minutes of a morning
    // the ring is often both — and "reading last night" is the true one.
    if (pending) {
      note = 'READING LAST NIGHT…';
      noteColor = t.gold;
    } else if (stale) {
      note = 'LAST READING';
      noteColor = t.textMuted;
    } else if (sourceNote != null && score != null) {
      note = sourceNote.toUpperCase();
      noteColor = t.mutedInk;
    } else if (score != null && avg != null) {
      final d = score - avg;
      note = d == 0
          ? 'ON YOUR AVERAGE'
          : '${d > 0 ? '+' : '−'}${d.abs()} ON YOUR AVERAGE';
      noteColor = look.soft;
    } else {
      note = look.word == '—' ? 'NO READING YET' : look.word;
      noteColor = look.soft;
    }
    final sentence = hasRing
        ? readSentenceFor(intent, state, dashboard)
        : 'Explore breath, movement and rest. Add a ring when you are ready '
              'for sleep, HRV and daily readiness.';

    return _ReadFrame(
      progress: (score ?? 0).toDouble(),
      color: look.hue,
      number: score,
      // Bug 36: no score, so no word. A verdict here would be about a night
      // the ring has not handed over yet.
      word: pending ? null : look.state,
      note: note,
      noteColor: noteColor,
      sentence: sentence,
    );
  }
}

/// The circle, the word beside it, and one sentence. Home looks the same with
/// every ring because each fills this one.
class _ReadFrame extends StatelessWidget {
  const _ReadFrame({
    required this.progress,
    required this.color,
    required this.word,
    required this.note,
    required this.noteColor,
    required this.sentence,
    this.number,
    this.center,
  });

  /// 0 to 100.
  final double progress;
  final Color color;
  final int? number;

  /// In the circle instead of [number].
  final Widget? center;
  final String? word;
  final String note;
  final Color noteColor;
  final String sentence;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProgressRing(
              value: progress,
              size: 100,
              stroke: 6,
              color: color,
              track: t.mutedInk.withValues(alpha: 0.16),
              child: center ??
                  SizedBox(
                    width: 64,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        number == null ? '—' : '$number',
                        style: TextStyle(
                          fontFamily: VyanaType.sans,
                          fontSize: 38,
                          height: 1,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1,
                          color: color,
                        ),
                      ),
                    ),
                  ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (word case final word?) ...[
                    Text(
                      word,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: VyanaType.serif,
                        fontSize: 31,
                        fontWeight: FontWeight.w600,
                        height: 1,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  MonoEyebrow(note, size: 9.5, spacing: 0.8, color: noteColor),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          sentence,
          style: VyanaType.caption.copyWith(
            color: t.textSec,
            fontSize: 15,
            height: 1.55,
          ),
        ),
      ],
    );
  }
}

// ── Metric cards ────────────────────────────────────────────────────────────

class HomeMetricCardData {
  const HomeMetricCardData({
    required this.kind,
    required this.label,
    required this.icon,
    required this.ink,
    required this.value,
    required this.unit,
    required this.verdict,
    required this.quality,
    required this.direction,
  });

  final VitalsMetricKind kind;
  final String label;
  final String icon;
  final Color ink;
  final String? value;
  final String unit;
  final String verdict;

  /// `good` · `level` · `poor` · `none`
  final String quality;

  /// `up` · `down` · `flat` · null (no data)
  final String? direction;
}

String _dirFor(double? today, double? base) {
  if (today == null || base == null) return 'flat';
  final d = today - base;
  if (d.abs() < base * 0.03) return 'flat';
  return d > 0 ? 'up' : 'down';
}

/// Three fixed slots — HRV, Sleep, Resting HR — that always render, with an
/// explicit no-data state per slot rather than a vital silently sliding in
/// to replace a missing one.
List<HomeMetricCardData> homeMetricCards(
  RingController c,
  HomeDashboard dashboard,
  VyanaColors t, {
  PersonalBaselinesState baselines = const PersonalBaselinesState(),
  TrainingFrequency? trainingFrequency,
}) {
  final history = c.history;

  /// Verdict and colour from the same comparison as the arrow and the delta
  /// (bug 16): §14's base — typical adult while learning, the person's own
  /// average after that. The fixed cut-offs are gone, so the word and the
  /// arrow can no longer disagree.
  (String, String) verdictFor({
    required double? value,
    required VitalBase base,
    required (String, String, String) words,
    bool higherIsBetter = true,
    String noneWord = 'No reading',
  }) {
    if (value == null) return (noneWord, 'none');
    final width = (base.range.high - base.range.low).abs();
    // A tenth of the reference width is the "about the same" band: narrower
    // and the word would flicker between days that feel identical.
    final tolerance = width <= 0 ? 0.0 : width * 0.1;
    final delta = value - base.value;
    final signed = higherIsBetter ? delta : -delta;
    if (signed > tolerance) return (words.$1, 'good');
    if (signed < -tolerance) return (words.$3, 'poor');
    return (words.$2, 'level');
  }

  // ── HRV: overnight, not the latest spot reading (bug 16) ────────────────
  final hrvPoints = vitalHistoryPoints(history, VitalsMetricKind.hrv);
  final hrv = dashboard.overnightHrv?.toDouble();
  final hrvBase = vitalBaseFor(
    vital: BaselineVital.hrv,
    typical: kHrvRange,
    baselines: baselines,
    personalAverage: _baseline(hrvPoints, kBaselineWindowDays),
  );
  // Item 89: "Steady", not "Balanced". Balanced is readiness's middle word,
  // and the HRV chip sits right beside the readiness ring — so a depleted
  // morning could read "Depleted" in the ring and "Balanced" underneath it,
  // about the same body, with nothing to say which was meant.
  final (hrvVerdict, hrvQ) = verdictFor(
    value: hrv,
    base: hrvBase,
    words: ('Recovered', 'Steady', 'Take it easy'),
  );

  // ── Sleep: only last night, and only when it is real (bug 14) ───────────
  final nights = history.sleepNights;
  final night = sleepNightForToday(nights, now: DateTime.now());
  final usable = dashboard.sleepStatus == SleepNightStatus.complete;
  final sleepHours =
      night == null ? null : night.breakdown.asleepSeconds / 3600;
  final priorNights = averageableNights(nights, history: history);
  final sleepBase = priorNights.isEmpty
      ? null
      : priorNights
              .take(kBaselineWindowDays)
              .map((n) => n.breakdown.asleepSeconds / 3600)
              .reduce((a, b) => a + b) /
          math.min(kBaselineWindowDays, priorNights.length);
  final sleepScore = usable ? night?.score : null;
  final String sleepVerdict;
  final String sleepQ;
  if (dashboard.syncPending) {
    // Bug 17 (1): mid-sync with nothing for today — say it is coming rather
    // than showing yesterday's night as today's.
    sleepVerdict = 'Getting last night…';
    sleepQ = 'none';
  } else {
    switch (dashboard.sleepStatus) {
      case SleepNightStatus.missing:
        // Never "no sleep", which reads as a sleepless night.
        sleepVerdict = 'Not recorded';
        sleepQ = 'none';
        break;
      case SleepNightStatus.incomplete:
        sleepVerdict = 'Incomplete';
        sleepQ = 'none';
        break;
      case SleepNightStatus.complete:
        sleepVerdict = sleepScore == null
            ? 'Not recorded'
            : sleepScore >= 80
                ? 'Good'
                : sleepScore >= 65
                    ? 'Fair'
                    : 'Poor';
        sleepQ = sleepScore == null
            ? 'none'
            : sleepScore >= 80
                ? 'good'
                : sleepScore >= 65
                    ? 'level'
                    : 'poor';
        break;
    }
  }

  // ── Resting HR: the day's value, not the newest live HR (bug 11) ────────
  final hrPoints = vitalHistoryPoints(history, VitalsMetricKind.heartRate);
  final hr = dashboard.restingHr?.toDouble();
  final hrBase = vitalBaseFor(
    vital: BaselineVital.restingHr,
    typical: restingHrBand(trainingFrequency),
    baselines: baselines,
    personalAverage: _baseline(hrPoints, kBaselineWindowDays),
  );
  final (hrVerdict, hrQ) = verdictFor(
    value: hr,
    base: hrBase,
    words: ('Resting', 'Typical', 'Elevated'),
    higherIsBetter: false,
  );

  return [
    HomeMetricCardData(
      kind: VitalsMetricKind.hrv,
      label: 'HRV',
      icon: 'pulse',
      ink: t.idHrv,
      value: hrv == null ? null : '${hrv.round()}',
      unit: ' ms',
      verdict: hrvVerdict,
      quality: hrvQ,
      direction: hrv == null ? null : _dirFor(hrv, hrvBase.value),
    ),
    HomeMetricCardData(
      kind: VitalsMetricKind.sleep,
      label: 'SLEEP',
      icon: 'moon',
      ink: t.idSleep,
      value: usable && sleepHours != null ? _fmtHours(sleepHours) : null,
      unit: '',
      verdict: sleepVerdict,
      quality: sleepQ,
      direction: usable && sleepHours != null
          ? _dirFor(sleepHours, sleepBase)
          : null,
    ),
    HomeMetricCardData(
      kind: VitalsMetricKind.heartRate,
      label: 'REST HR',
      icon: 'heart',
      ink: t.idRestHr,
      value: hr == null ? null : '${hr.round()}',
      unit: ' bpm',
      verdict: hrVerdict,
      quality: hrQ,
      direction: hr == null ? null : _dirFor(hr, hrBase.value),
    ),
  ];
}

class _MetricCards extends ConsumerWidget {
  const _MetricCards({
    required this.controller,
    required this.dashboard,
    required this.stale,
    required this.hasRing,
  });

  final RingController controller;
  final HomeDashboard dashboard;
  final bool stale;
  final bool hasRing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final cards = !controller.tracksBody
        ? checkedMetricCards(controller, dashboard, t)
        : homeMetricCards(
            controller,
            dashboard,
            t,
            baselines: ref.watch(personalBaselinesProvider),
            trainingFrequency:
                TrainingFrequencyX.fromName(profile?.trainingFrequency),
          );
    Widget card(int i) => _MetricCard(
      data: cards[i],
      stale: stale,
      onTap: hasRing
          ? () => openVitalDetail(context, controller, cards[i].kind)
          : null,
    );
    // Three across while a column can still hold a word like "Recovered";
    // at large text or on a narrow screen the cards stack instead.
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth < 330 * scale) {
          return Column(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                card(i),
              ],
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: card(i)),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Decides whether last night has a question to ask, and asks it once.
/// Item 108: whether the one-time backup card is still to be answered.
final _firstSyncBackupCardAnsweredProvider =
    FutureProvider<({bool answered, DateTime? lastBackup})>((ref) async {
  ref.watch(backupRowSubtitleProvider);
  final prefs = await SharedPreferences.getInstance();
  return (
    answered: prefs.getBool(kFirstSyncBackupCardKey) ?? false,
    lastBackup: await ref.read(backupServiceProvider).lastBackupAt(),
  );
});

/// Item 108: the card shown once after the first sync. Back up now or Not
/// now both answer it; it never comes back.
class _FirstSyncBackupCard extends ConsumerWidget {
  const _FirstSyncBackupCard({required this.hasSynced});

  final bool hasSynced;

  Future<void> _answer(WidgetRef ref) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kFirstSyncBackupCardKey, true);
    ref.invalidate(_firstSyncBackupCardAnsweredProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(_firstSyncBackupCardAnsweredProvider).valueOrNull;
    if (state == null ||
        !firstSyncBackupCardDue(
          hasSynced: hasSynced,
          lastBackup: state.lastBackup,
          answered: state.answered,
        )) {
      return const SizedBox.shrink();
    }
    final t = context.vyana;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: HairlineCard(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Your history lives only on this phone.',
              style: VyanaType.label.copyWith(color: t.text),
            ),
            const SizedBox(height: 4),
            Text(
              'Deleting Vyana deletes it. A backup is a file you keep '
              'wherever you like, locked with your passphrase.',
              style: VyanaType.bodySm.copyWith(color: t.textSec, height: 1.45),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => _answer(ref),
                  child: Text(
                    'Not now',
                    style: VyanaType.label.copyWith(color: t.textSec),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final attempt = await runBackupFlow(context, ref);
                    if (attempt == null) return;
                    await _answer(ref);
                    if (context.mounted) showBackupOutcome(context, attempt);
                  },
                  child: Text(
                    'Back up now',
                    style: VyanaType.label.copyWith(color: t.green),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SleptOnPrompt extends ConsumerWidget {
  const _SleptOnPrompt({required this.controller});

  final RingController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answered = ref.watch(sleepExtensionProvider);
    final history = controller.history;
    final night = sleepNightForToday(history.sleepNights);
    if (night == null) return const SizedBox.shrink();
    if (answered.isAnswered(night.day)) return const SizedBox.shrink();
    final until = sleptOnAfter(night, history);
    if (until == null) return const SizedBox.shrink();
    return SleptOnCard(night: night, sleptOnUntil: until);
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.data,
    required this.stale,
    required this.onTap,
  });

  final HomeMetricCardData data;
  final bool stale;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final q = switch (data.quality) {
      'good' => t.qGoodSoft,
      'poor' => t.qPoorSoft,
      'level' => t.qLevelSoft,
      _ => t.mutedInk,
    };
    final arrow = switch (data.direction) {
      'up' => 'arrowUp',
      'down' => 'arrowDown',
      'flat' => 'minus',
      _ => null,
    };
    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
      opacity: stale ? 0.5 : 1,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              VyanaIcon(data.icon, size: 14, color: data.ink),
              const SizedBox(width: 5),
              Flexible(
                child: MonoEyebrow(data.label, size: 10.5, spacing: 0.8),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              text: data.value ?? '—',
              children: [
                if (data.value != null && data.unit.isNotEmpty)
                  TextSpan(
                    text: data.unit,
                    style: VyanaType.caption.copyWith(
                      color: t.textSec,
                      fontSize: 12.5,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VyanaType.label.copyWith(
              color: t.text,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 6),
          Builder(
            builder: (context) {
              final verdict =
                  stale && data.value != null ? 'Last reading' : data.verdict;
              final style = VyanaType.caption.copyWith(
                color: stale ? t.mutedInk : q,
                fontSize: 13.5,
                height: 1.25,
                fontWeight: FontWeight.w600,
              );
              // At normal text sizes a verdict is one word ("Recovered") and
              // stays on one line, shrinking slightly on narrow phones rather
              // than breaking. With large text on, it may wrap to two lines.
              final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.25;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (arrow != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: VyanaIcon(arrow, size: 13, color: q),
                    ),
                    const SizedBox(width: 3),
                  ],
                  Flexible(
                    child: largeText
                        ? Text(
                            verdict,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: style,
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(verdict, maxLines: 1, style: style),
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// ── Suggested practice ──────────────────────────────────────────────────────

/// Shared by Home and Practice: heading + one-line reason, then the card with
/// the identity tile, name, duration and the filled play button — the only
/// filled control on the screen. Intent colour on tile and play only.
class SuggestedPracticeBlock extends StatelessWidget {
  const SuggestedPracticeBlock({
    super.key,
    required this.intent,
    required this.activity,
    required this.reason,
    this.compact = false,
    this.doneToday = false,
    this.heading = 'Suggested practice',
    this.minutes,
    this.meta,
    this.offerPin = false,
    this.setsTarget = true,
    this.footnote,
    this.onPin,
    this.onSkipToday,
  });

  final DayIntent intent;
  final Activity activity;
  final String reason;

  /// Bug 45: the heading changes through the day — "Suggested practice" in
  /// the morning, "Suggested activity" during it, "Wind down" in the evening,
  /// "Planned today" on a planned day (item 46).
  final String heading;

  /// What the card opens with, and the length it shows.
  ///
  /// Item 104: null means there is no length to show. It used to fall back
  /// to the morning cap, so a practice done fewer than three times printed
  /// "2 MIN" or "4 MIN" on Home and Practice, a length nobody had chosen.
  /// The morning slot passes its short dose explicitly.
  final int? minutes;

  /// The mono line in the card: "YOUR USUAL · 32 MIN", "PLANNED · 2 OF 3".
  final String? meta;

  /// Bug 45: the suggestion came from a fallback rather than a pin.
  final bool offerPin;

  /// The day slot opens the practice with no target set.
  final bool setsTarget;

  /// Item 46: one line under the card, e.g. the low-readiness alternative.
  final Widget? footnote;

  final VoidCallback? onPin;

  /// Item 94: shown as "Not today" when this is a planned practice. Null
  /// on an ordinary suggestion, which there is nothing to stand down from.
  final VoidCallback? onSkipToday;

  /// §3: once the suggestion itself has been done, the play button becomes a
  /// grey tick — the card stays tappable, to do it again.
  final bool doneToday;

  /// Practice's form: no heading, and `2 MIN · reason` inside the card under
  /// the name, so the duration scans first.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final hue = intent.hue(t);
    final soft = t.isDark ? intent.soft(t) : hue;
    final minutes = this.minutes;
    // Item 104: no meta and no minutes → no length at all.
    final lengthLine = meta ?? (minutes == null ? null : '$minutes MIN');
    final card = HairlineCard(
      padding: const EdgeInsets.fromLTRB(12, 11, 11, 11),
      // Bug 45: the day slot opens the practice with no target set — "your
      // usual 32 min" describes what you normally do, it does not set a goal.
      onTap: () => openActivityDetail(
        context,
        activity,
        minutes: setsTarget ? minutes : null,
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: hue.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Center(
              child: VyanaIcon(activity.icon, size: 20, color: soft),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  activity.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyanaType.label.copyWith(
                    color: t.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    // Items 45/46 made this line long — "PLANNED · 2 OF 3 ·
                    // YOUR USUAL 40 MIN" where it used to be "15 MIN" — so
                    // it needs room to give. Unconstrained it overflowed the
                    // row by 238px at 360dp.
                    if (lengthLine != null)
                      Flexible(
                        child: MonoEyebrow(
                          lengthLine,
                          size: 11,
                          spacing: 0.8,
                          color: t.heading,
                          shrinkToFit: true,
                        ),
                      ),
                    if (compact) ...[
                      if (lengthLine != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 3,
                          height: 3,
                          decoration: BoxDecoration(
                            color: t.mutedInk,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          reason,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: VyanaType.caption.copyWith(
                            color: t.mutedInk,
                            fontSize: 13,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: doneToday ? t.hairline : hue,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: VyanaIcon(
                doneToday ? 'check' : 'play',
                size: 18,
                color: doneToday
                    ? t.mutedInk
                    : (t.isDark ? const Color(0xFF071211) : Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
    // Bug 45: "Pin it" on a fallback suggestion, so the next one can come
    // from a pin instead.
    final extras = <Widget>[
      if (footnote case final line?) ...[const SizedBox(height: 8), line],
      if (offerPin && onPin != null) ...[
        const SizedBox(height: 8),
        InkWell(
          onTap: onPin,
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VyanaIcon('pin', size: 13, color: t.mutedInk),
                const SizedBox(width: 5),
                Text(
                  'Pin it',
                  style: VyanaType.caption.copyWith(
                    color: t.textSec,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      // Item 94: a planned practice could only be changed by editing My
      // week, which changes it every week. Someone who simply cannot run
      // today had the choice of looking at it until the evening or
      // rewriting their week.
      if (onSkipToday case final skip?) ...[
        const SizedBox(height: 8),
        InkWell(
          onTap: skip,
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VyanaIcon('x', size: 13, color: t.mutedInk),
                const SizedBox(width: 5),
                Text(
                  'Not today',
                  style: VyanaType.caption.copyWith(
                    color: t.textSec,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ];
    if (compact) {
      if (extras.isEmpty) return card;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [card, ...extras],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          heading,
          style: VyanaType.label.copyWith(color: t.heading, fontSize: 16.5),
        ),
        const SizedBox(height: 3),
        Text(
          reason,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: VyanaType.caption.copyWith(color: t.textSec, fontSize: 13.5),
        ),
        const SizedBox(height: 10),
        card,
        ...extras,
      ],
    );
  }
}

class _SuggestedPractice extends ConsumerWidget {
  const _SuggestedPractice({
    required this.intent,
    required this.state,
    required this.readiness,
    required this.moment,
  });

  final DayIntent intent;
  final WellnessState state;
  final int? readiness;
  final HomeMoment moment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(recentSessionsProvider).valueOrNull ?? const [];
    final today = todaysFinishedSessions(sessions);
    // Bug 45: one rule, one card — the heading, the practice and its length
    // all come from the moment of day.
    final suggestion = homeSuggestionFor(
      tracksBody: ref.watch(
        ringControllerProvider.select((c) => c.tracksBody),
      ),
      intent: intent,
      state: state,
      readiness: readiness,
      moment: moment,
      now: DateTime.now(),
      pins: ref.watch(pinnedPracticesProvider),
      history: [
        for (final s in sessions)
          if (s.endedAt != null) s,
      ],
      todaysFinished: today,
      plan: ref.watch(weeklyPlanProvider),
      // Item 94: what has been stood down for today, so both screens agree
      // about which planned practice is on offer.
      // Item 103: the state, not the notifier. Watching the notifier never
      // rebuilt on a skip, so "Not today" and Undo changed nothing on
      // screen until something else did.
      skippedToday:
          ref.watch(plannedSkipsProvider).skippedOn(DateTime.now()),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SuggestedPracticeBlock(
          intent: intent,
          activity: suggestion.activity,
          reason: suggestion.reason,
          heading: suggestion.heading,
          minutes: suggestion.minutes,
          meta: suggestion.meta,
          offerPin: suggestion.offerPin,
          setsTarget: suggestion.setsTarget,
          footnote: _LowReadinessAlternative(suggestion: suggestion),
          onPin: () => unawaited(
            ref
                .read(pinnedPracticesProvider.notifier)
                .pin(suggestion.activityId),
          ),
          onSkipToday: suggestion.canSkipToday
              ? () => unawaited(_skipPlannedToday(context, ref, suggestion))
              : null,
          doneToday:
              today.any((s) => s.vyanaActivityType == suggestion.activityId),
        ),
        DoneTodayLine(sessions: today),
      ],
    );
  }
}

/// Item 94: stands a planned practice down for today, and says so with a
/// way back.
///
/// The weekly plan is not touched. Today's reminder for it is cancelled,
/// because a reminder for something the person has just declined is the
/// app not listening — and re-armed by Undo through the same reschedule
/// every other change goes through.
Future<void> _skipPlannedToday(
  BuildContext context,
  WidgetRef ref,
  HomeSuggestion suggestion,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final skips = ref.read(plannedSkipsProvider.notifier);
  final reminders = ref.read(weeklyPlanReminderProvider.notifier);
  final id = suggestion.activityId;

  await skips.skip(id);
  await reminders.reschedule();

  // Item 129: persist: false, or recent Flutter keeps a snack bar that has
  // an action until it is dismissed, ignoring the six seconds — and on the
  // app-level messenger it followed the person to every other screen.
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Skipped for today'),
        duration: const Duration(seconds: 6),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            await skips.unskip(id);
            await reminders.reschedule();
          },
        ),
      ),
    );
}

/// Item 46: one line under a planned practice on a low-readiness day. The
/// plan is never swapped silently — it is offered, and the user decides.
class _LowReadinessAlternative extends StatelessWidget {
  const _LowReadinessAlternative({required this.suggestion});

  final HomeSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final id = suggestion.lowReadinessAlternative;
    final alternative = id == null ? null : activityById(id);
    if (alternative == null) return const SizedBox.shrink();
    final t = context.vyana;
    return InkWell(
      onTap: () => openActivityDetail(context, alternative),
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Low readiness. Try ${alternative.name} instead?',
            style: VyanaType.caption.copyWith(
              color: t.textSec,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ),
      ),
    );
  }
}

/// Today's finished sessions, oldest first — the order they happened in.
List<SessionRow> todaysFinishedSessions(
  List<SessionRow> sessions, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final day = DateTime(today.year, today.month, today.day);
  // Bug 32: keyed by the start date, a session that crossed midnight landed
  // on the day before and vanished from "Done today" the moment it ended.
  // A session belongs to the day it was finished on.
  final rows = [
    for (final s in sessions)
      // Item 114: the same day rule as every other screen.
      if (s.endedAt != null &&
          sessionDay(s.startedAt, endedAt: s.endedAt) == day)
        s,
  ]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  return rows;
}

/// §3 (new): one line under the suggested card listing what has actually been
/// done today. Each name opens that session's saved summary. Not rendered
/// when nothing has been done, and wraps rather than truncating.
class DoneTodayLine extends StatelessWidget {
  const DoneTodayLine({super.key, required this.sessions});

  final List<SessionRow> sessions;

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoEyebrow('DONE TODAY', size: 11.5, spacing: 0.9),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final row in sessions)
                _DoneChip(
                  row: row,
                  onTap: () => openPastSession(context, row),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DoneChip extends StatelessWidget {
  const _DoneChip({required this.row, required this.onTap});

  final SessionRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final activity = activityById(row.vyanaActivityType);
    // Bug 32: `.inMinutes` truncates, so a 40-second try read "0m" — which
    // says the session was worth nothing rather than that it was short.
    // Item 80: from the session's own record of how long it ran, so this
    // pill and the summary behind it cannot disagree about a paused run.
    final length = sessionLengthLabel(Duration(
      seconds: sessionSeconds(
        summaryJson: row.summaryJson,
        startedAt: row.startedAt,
        endedAt: row.endedAt,
      ),
    ));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(100),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(100),
          border: Border.all(color: t.hairline),
        ),
        child: Text(
          '${activity?.name ?? 'Session'} $length',
          style: VyanaType.caption.copyWith(color: t.textSec, fontSize: 13),
        ),
      ),
    );
  }
}

// ── No ring ─────────────────────────────────────────────────────────────────

class _DiscoverRingPanel extends StatelessWidget {
  const _DiscoverRingPanel({required this.controller});
  final RingController controller;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Panel(
      grad: true,
      pad: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoEyebrow('PRANA RING', size: 9.5),
          const SizedBox(height: 6),
          Text(
            'Wear your vitals.',
            style: VyanaType.titleSerif.copyWith(color: t.text, fontSize: 24),
          ),
          const SizedBox(height: 8),
          Text(
            'Heart rate, sleep and readiness unlock when you wear the ring. '
            'Black · sizes 7–13 · ships in 30 days.',
            style: VyanaType.bodySm.copyWith(color: t.textSec, height: 1.45),
          ),
          const SizedBox(height: 14),
          Cta(
            label: 'Buy PRANA ring',
            icon: 'ring',
            onTap: () => openRingOrder(context),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: controller.isReady
                  ? () => openScanner(context, controller)
                  : null,
              child: Text(
                'Already have a ring? Pair now',
                style: VyanaType.label.copyWith(color: t.gold),
              ),
            ),
          ),
          // Item 111: when Pair now is greyed out, the reason and a Retry.
          if (!controller.isReady)
            Align(
              alignment: Alignment.center,
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    ringServiceStatusLine(controller),
                    style: VyanaType.caption.copyWith(color: t.textMuted),
                  ),
                  if (controller.sdkFailure != null)
                    TextButton(
                      onPressed: () => unawaited(controller.retrySdkInit()),
                      child: Text(
                        'Retry',
                        style: VyanaType.label.copyWith(color: t.green),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Kept for the tests and the widget service: today's suggestion from the
/// wellness signals alone, before intent is applied.
String suggestedPracticeId(
  WellnessState state,
  int? readinessScore,
  HomeMoment moment,
) {
  final tense = state.signals.any(
    (signal) => signal.label == 'Calm' && signal.tone == WellnessTone.watch,
  );
  if (tense) return 'breathwork';
  if (readinessScore != null && readinessScore < 50) return 'recovery';
  if (state.tone == WellnessTone.watch) return 'recovery';
  if (readinessScore != null && readinessScore >= 75) {
    return switch (moment) {
      HomeMoment.morning => 'sunSalutation',
      HomeMoment.day => 'walk',
      HomeMoment.night => 'pranayama',
    };
  }
  return 'breathwork';
}

/// Bug 13(e): a session the system killed mid-walk is offered back rather
/// than vanishing — its samples and route are already stored, so nothing
/// captured is lost either way.
class RecoveredSessionLine extends ConsumerWidget {
  const RecoveredSessionLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final controller = ref.watch(sessionControllerProvider);
    final row = controller.recoverableSession;
    if (row == null || controller.active) return const SizedBox.shrink();
    final activity = activityById(row.vyanaActivityType);
    final clock =
        '${row.startedAt.hour.toString().padLeft(2, '0')}:'
        '${row.startedAt.minute.toString().padLeft(2, '0')}';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: BoxDecoration(
        color: t.gold.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.gold.withValues(alpha: 0.38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your ${activity?.name.toLowerCase() ?? 'session'} from $clock is '
            'still recording',
            style: VyanaType.caption.copyWith(
              color: t.text,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Everything captured up to now is saved either way.',
            style: VyanaType.caption.copyWith(color: t.textSec, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              BorderedPill(
                label: 'Resume',
                color: t.gold,
                onTap: () async {
                  // Item 85 (d, e): the messenger and navigator are taken
                  // before the await, and a failure is said out loud. This
                  // used to return on an error with the bar still sitting
                  // there, so tapping Resume on a session that could not be
                  // resumed did nothing at all, twice, and then a third
                  // time.
                  final messenger = ScaffoldMessenger.of(context);
                  final navigator = Navigator.of(context);
                  final error = await controller.resumeRecoveredSession();
                  if (error != null) {
                    messenger.showSnackBar(SnackBar(content: Text(error)));
                    return;
                  }
                  await navigator.push<void>(
                    MaterialPageRoute(
                      settings:
                          const RouteSettings(name: kLiveSessionRouteName),
                      builder: (_) => const LiveSessionScreen(),
                    ),
                  );
                },
              ),
              BorderedPill(
                label: 'End it',
                onTap: () => unawaited(controller.endRecoveredSession()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bug 18(5): Android's battery settings can close Vyana without warning, so
/// the app can only notice afterwards. Shown once, only when a kill actually
/// cost data, and never during setup.
class BatterySettingsLine extends ConsumerStatefulWidget {
  const BatterySettingsLine({super.key});

  @override
  ConsumerState<BatterySettingsLine> createState() =>
      _BatterySettingsLineState();
}

class _BatterySettingsLineState extends ConsumerState<BatterySettingsLine> {
  static const _dismissedKey = 'vyana.ring.batteryPromptDismissed';

  Duration? _gap;
  bool _checked = false;
  bool _exempt = true;
  OemBackgroundSteps? _oem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
  }

  Future<void> _check() async {
    if (_checked || !Platform.isAndroid) return;
    _checked = true;
    final prefs = await SharedPreferences.getInstance();
    // "Not now" means never again, as the handover asks.
    if (prefs.getBool(_dismissedKey) ?? false) return;
    final controller = ref.read(ringControllerProvider);
    if (controller.pairedRing == null ||
        !controller.foregroundServiceEnabled) {
      return;
    }
    // Bug 44 (b): the gap is the evidence, so it decides whether the card
    // shows. This used to return early whenever the battery exemption was
    // granted — but on a Honor 200 Pro the exemption was granted and MagicOS
    // stopped the service anyway, which is the whole reported failure.
    final gap = await RingForegroundService.missedWatchGap(
      intervalMinutes: controller.periodicSyncIntervalMinutes,
    );
    if (gap == null) return;
    final exempt =
        await RingForegroundService.isExemptFromBatteryOptimisation();
    final oem = OemBackgroundSteps.forManufacturer(
      await DeviceCapabilityService.instance.manufacturer(),
    );
    if (!mounted) return;
    setState(() {
      _gap = gap;
      _exempt = exempt;
      _oem = oem;
    });
  }

  Future<void> _dismissForever() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_dismissedKey, true);
    if (mounted) setState(() => _gap = null);
  }

  @override
  Widget build(BuildContext context) {
    final gap = _gap;
    if (gap == null) return const SizedBox.shrink();
    final t = context.vyana;
    final since = DateTime.now().subtract(gap);
    final clock =
        '${since.hour.toString().padLeft(2, '0')}:'
        '${since.minute.toString().padLeft(2, '0')}';
    final hours = gap.inHours;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: BoxDecoration(
        color: t.elevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Your phone stopped Vyana at $clock, so "
            '${hours < 1 ? 'some time' : '$hours ${hours == 1 ? 'hour' : 'hours'}'} '
            'are missing. Let it keep running?',
            style: VyanaType.caption.copyWith(
              color: t.text,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          // Bug 44 (b): on some phones the battery exemption is not enough —
          // the OEM's own launch manager closes the app regardless. Android
          // offers no API for those switches, so the steps are spelled out.
          if (_oem case final oem?) ...[
            const SizedBox(height: 10),
            Text(
              oem.heading,
              style: VyanaType.caption.copyWith(
                color: t.heading,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            for (final step in oem.steps)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '· $step',
                  style: VyanaType.caption.copyWith(
                    color: t.textSec,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!_exempt)
                BorderedPill(
                  label: 'Allow',
                  onTap: () async {
                    // Item 85 (f): dismissed only if the settings screen
                    // actually opened. Otherwise the card and its
                    // explanation were gone for good on a phone that cannot
                    // show that screen, and nothing said why.
                    final messenger = ScaffoldMessenger.of(context);
                    final opened =
                        await RingForegroundService.requestBatteryExemption();
                    if (!opened) {
                      messenger.showSnackBar(const SnackBar(
                        content: Text(
                          'This phone would not open its battery settings. '
                          'Look for Battery optimisation in Settings.',
                        ),
                      ));
                      return;
                    }
                    await _dismissForever();
                  },
                ),
              BorderedPill(
                label: 'Not now',
                onTap: () => unawaited(_dismissForever()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
