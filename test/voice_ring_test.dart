import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/ring/ring_kind.dart';
import 'package:vyana/src/services/guide_model_manager.dart';
import 'package:vyana/src/services/guide_voice_service.dart';
import 'package:vyana/src/services/nova_budget.dart';
import 'package:vyana/src/theme/app_theme.dart';
import 'package:vyana/src/widgets/primitives.dart';
import 'package:vyana/src/wellness/wellness_state.dart';
import 'package:vyana_sdk/vyana_sdk.dart'
    show DeviceAppControlMeasureHealthDataType, RingUnpairResult;

/// A SVARA can report stress and nothing else about the body. No screen may
/// then promise a figure that will never come, or an ECG.
const _stressOnly = {
  'isSupportPressure': true,
  'isSupportStartPressureMeasurement': true,
};

class _FakeRing extends RingController {
  _FakeRing(
    this._kind, {
    required this.tracks,
    this.mic = false,
    this.inReach = true,
    this.measures = false,
    RingHistory? read,
  }) : _read = read ?? RingHistory.empty();

  /// Heart rate and oxygen, and nothing through the day and night.
  final bool measures;
  final RingHistory _read;
  @override
  RingHistory get history => _read;
  MeasurementOutcome? measured;

  /// When the last check ended without a value, if it did.
  DateTime? missedAt;
  @override
  bool get allVitalsMissedSome => missedAt != null;
  @override
  DateTime? get allVitalsFinishedAt => missedAt;
  @override
  String? get allVitalsMessage =>
      missedAt == null ? null : 'Heart rate needed a retake.';
  @override
  MeasurementOutcome? get lastMeasurement => measured;
  @override
  bool get takesReadings => tracks || measures;
  @override
  bool get countsSteps => tracks || measures;
  @override
  bool get canHoldToTalk => mic;
  final bool mic;
  final bool inReach;
  final RingKind _kind;
  final bool tracks;
  @override
  RingKind get ringKind => _kind;
  @override
  bool get tracksBody => tracks;
  @override
  bool get hasMic => mic;
  @override
  bool get hasRingContext => true;
  @override
  DeviceFeatureSnapshot? get features =>
      tracks || !inReach
          ? null
          : DeviceFeatureSnapshot.fromDynamic(
              measures ? _heartAndOxygen : _stressOnly,
            );
}

/// Near and connected, and not synced for two days.
class _UnsyncedRing extends _FakeRing {
  _UnsyncedRing(super.kind, {required super.tracks, super.measures});

  @override
  bool get isConnected => true;
  @override
  SavedPranaRing? get pairedRing => SavedPranaRing.fromDevice(
        const {'macAddress': '73:00:00:00:00:01'},
        kind: ringKind,
        tracksBody: tracks,
      );
  @override
  DateTime? get lastSyncedAt =>
      DateTime.now().subtract(const Duration(days: 2));
}

class _NoRing extends _FakeRing {
  _NoRing({required this.isReady}) : super(RingKind.prana, tracks: true);

  @override
  final bool isReady;
  @override
  bool get hasRingContext => false;
}

class _PairedRing extends _UnsyncedRing {
  _PairedRing(super.kind) : super(tracks: true);

  int unpaired = 0;
  @override
  bool get isReady => true;
  @override
  Future<RingUnpairResult> unpairCurrentRing() async {
    unpaired++;
    return const RingUnpairResult(unpaired: true);
  }
}

const _heartAndOxygen = {
  'isSupportHeartRate': true,
  'isSupportStartHeartRateMeasurement': true,
  'isSupportBloodOxygen': true,
  'isSupportStartBloodOxygenMeasurement': true,
};

final _promises = RegExp(
  // "Before sleep" is when to practise, which Vyana suggests in the evening.
  r'\bHRV?\b|heart.rate|\bECG\b|[Vv]itals|[Rr]eadiness|(?<!before )[Ss]leep|SpO|'
  r'[Bb]lood.oxygen|\b[Ss]teps\b|[Tt]emperature|\brecovery\b|measures you|'
  r'\bzones\b',
  caseSensitive: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stress alone is no reading, and a heart rate is not a night', () {
    final stress = DeviceFeatureSnapshot.fromDynamic(_stressOnly);
    expect(stress.tracksBody, isFalse);
    expect(stress.takesReadings, isFalse);
    final asked = DeviceFeatureSnapshot.fromDynamic(_heartAndOxygen);
    expect(asked.tracksBody, isFalse);
    expect(asked.takesReadings, isTrue);
    final steps = DeviceFeatureSnapshot.fromDynamic(const {'isSupportStep': true});
    expect(steps.countsSteps, isTrue);
    expect(steps.tracksBody, isFalse);
    for (final key in [
      'isSupportSleep',
      'isSupportHRV',
    ]) {
      expect(
        DeviceFeatureSnapshot.fromDynamic({..._stressOnly, key: true})
            .tracksBody,
        isTrue,
        reason: key,
      );
    }
  });

  test('a sync a SVARA did not answer is tried again soon, three times', () {
    const hour = Duration(hours: 1);
    Duration after(int failures) =>
        RingController.nextSyncAfter(hour, failedSvaraSyncs: failures);
    expect([for (var i = 0; i <= 4; i++) after(i).inMinutes], [60, 1, 1, 1, 60]);
  });

  test('stress is never measured on request, on either ring', () {
    expect(
      realtimeMeasurementActions.map((a) => a.label),
      ['Heart rate', 'SpO2', 'Blood pressure', 'Temperature', 'HRV', 'Glucose'],
    );
    const event = {
      'deviceRealPressure': {'pressure': 71},
    };
    expect(const RingVitals(pressure: 30).mergeLiveEvent(event).pressure, 30);
    expect(
      capturedReadingFrom(event,
          DeviceAppControlMeasureHealthDataType.pressure),
      isNull,
    );
  });

  test('a SVARA that keeps HRV is not asked to measure it', () {
    final keepsHrv = DeviceFeatureSnapshot.fromDynamic(
        const {..._heartAndOxygen, 'isSupportHRV': true});
    List<String> asked(RingKind kind) =>
        [for (final a in measurementActionsFor(keepsHrv, kind)) a.label];
    expect(asked(RingKind.svara), ['Heart rate', 'SpO2']);
    expect(asked(RingKind.prana), ['Heart rate', 'SpO2', 'HRV']);
    expect(measurementActionsFor(null, RingKind.prana), isEmpty);
  });

  test('what the ring said is remembered, and a PRANA has nothing to say', () {
    final svara = SavedPranaRing.fromDevice(
      const {'macAddress': '73:00:00:00:00:01'},
      kind: RingKind.svara,
      tracksBody: false,
      hasMic: false,
    );
    expect(SavedPranaRing.fromJson(svara.toJson()).hasMic, isFalse);
    expect(svara.copyWith(name: 'Mine').hasMic, isFalse);
    expect(SavedPranaRing.fromJson(svara.toJson()).tracksBody, isFalse);
    expect(svara.copyWith(name: 'Mine').tracksBody, isFalse);
    final prana = SavedPranaRing.fromDevice(
      const {'macAddress': '08:00:00:00:00:01'},
      kind: RingKind.prana,
    );
    expect(prana.toJson().containsKey('tracksBody'), isFalse);
    expect(prana.toJson().containsKey('hasMic'), isFalse);
  });

  test('no practice promises a reading, and each keeps its last step', () {
    // A pose sequence has steps of its own, and a nap is not a sleep reading.
    final figures = RegExp(
      r'\bHRV?\b|heart.rate|vitals|[Rr]eadiness|\bzones\b|\brecovery\b|measure how',
    );
    for (final a in kActivities) {
      final blurb = practiceBlurb(a, tracksBody: false);
      expect(blurb, isNot(matches(figures)), reason: a.id);
      expect(practiceBlurb(a, tracksBody: true), a.blurb);
      for (final tracksSets in [false, true]) {
        final how = howStepsFor(a, gymTracksSets: tracksSets);
        final steps = practiceSteps(how, tracksBody: false);
        expect(steps, isNotEmpty, reason: a.id);
        for (final step in steps) {
          if (step == kRingOffCard) continue;
          expect(step, isNot(matches(figures)), reason: '${a.id}: $step');
        }
        expect(practiceSteps(how, tracksBody: true), how);
      }
    }
  });

  Future<void> show(WidgetTester tester, Widget screen, _FakeRing ring) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final db = VyanaDatabase(NativeDatabase.memory());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        ringControllerProvider.overrideWith((_) => ring),
        // Never started: it would still be looking for files at the end.
        guideVoiceServiceProvider.overrideWith(
          (ref) => GuideVoiceService(
            modelManager: ref.read(guideModelManagerProvider),
            db: db,
          ),
        ),
      ],
      child: MaterialApp(
        theme: VyanaTheme.dark(),
        home: Scaffold(body: screen),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  Set<String> words(WidgetTester tester) => {
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          text.data ?? text.textSpan?.toPlainText() ?? '',
      };

  for (final (name, screen) in [
    ('Home', const HomeScreen()),
    ('Metrics', const MetricsScreen()),
    ('Notifications', const NotificationSettingsScreen()),
    ('Exports', const ExportsScreen(section: ExportSection.health)),
    ('Your practice', const YourWeekScreen()),
    ('Practice', const PracticeScreen()),
    ('You', const YouScreen()),
  ]) {
    for (final inReach in [true, false]) {
    testWidgets(
        '$name promises nothing the ring cannot give, '
        '${inReach ? 'in' : 'out of'} reach', (tester) async {
      await show(
        tester,
        screen,
        _FakeRing(RingKind.svara, tracks: false, inReach: inReach),
      );
      final promised = words(tester).where(_promises.hasMatch).toSet();
      expect(promised, isEmpty);
      expect(
        words(tester).where(RegExp(r'\bStress\b|[Hh]old to talk|and speak').hasMatch),
        isEmpty,
      );
      await finish(tester);
    });
    }
  }

  for (final ready in [true, false]) {
    testWidgets('Home names both rings before one is paired, ready: $ready',
        (tester) async {
      await show(tester, const HomeScreen(), _NoRing(isReady: ready));
      final said = words(tester);
      expect(
        said,
        containsAll([
          'Pair your PRANA or SVARA, and what it measures fills in here.',
          'No ring yet? Order PRANA',
        ]),
      );
      expect(said.where((w) => w.contains('30 days')), isEmpty);
      final pair = tester.widget<Cta>(find.ancestor(
          of: find.text('Pair my ring'), matching: find.byType(Cta)));
      expect(pair.disabled, !ready);
      expect(said.contains('Starting the ring service…'), !ready);
      await finish(tester);
    });
  }

  for (final kind in RingKind.values) {
    testWidgets('You asks before it unpairs a ${kind.name}', (tester) async {
      final ring = _PairedRing(kind);
      await show(tester, const YouScreen(), ring);
      Future<void> tap(Finder what) async {
        await tester.tap(what);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      final question = find.text('Unpair your ${kind.ringName}?');
      await tap(find.text('Unpair'));
      expect(question, findsOneWidget);
      expect(ring.unpaired, 0);
      await tap(find.text('Cancel'));
      expect(question, findsNothing);
      expect(ring.unpaired, 0);

      await tap(find.text('Unpair'));
      // The row's own label is behind the question.
      await tap(find.text('Unpair').last);
      expect(ring.unpaired, 1);
      expect(find.text('${kind.ringName} unpaired.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await finish(tester);
    });
  }

  testWidgets('hold to talk is offered by a ring that has a mic',
      (tester) async {
    await show(tester, const HomeScreen(),
        _FakeRing(RingKind.svara, tracks: false, mic: true));
    expect(words(tester), contains('Hold your ring and speak'));
    await finish(tester);
  });

  testWidgets('a finished practice shows its time, and no heart rate',
      (tester) async {
    final row = SessionRow(
      id: 's1',
      vyanaActivityType: 'coldPlunge',
      category: 'wellness',
      ringSportType: 0,
      phoneLocationEnabled: false,
      startedAt: DateTime(2026, 12, 24, 9),
      endedAt: DateTime(2026, 12, 24, 9, 4),
      summaryJson: '{"durationSec":240,"samples":0}',
    );
    await show(tester, PastSessionScreen(row: row),
        _FakeRing(RingKind.svara, tracks: false));
    expect(words(tester).where(_promises.hasMatch), isEmpty);
    await finish(tester);
  });

  testWidgets('Metrics on a PRANA still has it all', (tester) async {
    await show(
        tester, const MetricsScreen(), _FakeRing(RingKind.prana, tracks: true));
    expect(words(tester), containsAll(['READINESS TODAY', 'KEY METRICS', 'ECG']));
    await finish(tester);
  });

  testWidgets('a SVARA that does measure has vitals, and still no ECG',
      (tester) async {
    await show(
        tester, const MetricsScreen(), _FakeRing(RingKind.svara, tracks: true));
    expect(words(tester), contains('READINESS TODAY'));
    expect(words(tester), isNot(contains('ECG')));
    await finish(tester);
  });

  test('a sync promises more records only from a ring that has them', () {
    String said({required bool keepsHistory}) => RingSyncFeedback(
          success: true,
          recordCount: 0,
          keepsHistory: keepsHistory,
        ).snackMessage;
    expect(said(keepsHistory: true), contains('no new history records yet'));
    expect(said(keepsHistory: false), 'Ring synced.');
  });

  testWidgets('only a ring with a history has data waiting on it',
      (tester) async {
    const waiting = "The ring has data it hasn't handed over.";
    for (final (kind, tracks, measures, line) in [
      (RingKind.prana, true, false, waiting),
      (RingKind.svara, true, false, waiting),
      (RingKind.svara, false, true, "Sync to get today's steps."),
      (RingKind.svara, false, false, 'Keep it near your phone while it syncs.'),
    ]) {
      final ring = _UnsyncedRing(kind, tracks: tracks, measures: measures);
      await show(tester, RingStaleBanner(controller: ring), ring);
      expect(words(tester), containsAll([line, 'Sync now']));
      await finish(tester);
    }
  });

  group('a ring that measures heart rate and oxygen only', () {
    final now = DateTime.now();
    final read = [
      CapturedReading(
          kind: VitalsMetricKind.heartRate, value: 63, text: '63', at: now),
      CapturedReading(
          kind: VitalsMetricKind.spo2, value: 98, text: '98', at: now),
    ].fold(RingHistory.empty(), withLiveReading);
    _FakeRing ring({RingHistory? history, bool inReach = true}) => _FakeRing(
          RingKind.svara,
          tracks: false,
          measures: true,
          mic: true,
          inReach: inReach,
          read: history,
        );
    // What it does not measure must still not be promised.
    final others = RegExp(
      r'\bHRV?\b|\bECG\b|[Rr]eadiness|[Ss]leep (score|nights)|'
      r'[Tt]emperature|\bStress\b|NOT ON THIS RING|Resting HR',
    );

    testWidgets('Home has the same frame as with any ring', (tester) async {
      final fake = ring(history: read);
      await show(tester, const HomeScreen(), fake);
      final said = words(tester);
      expect(
        said,
        containsAll([
          "Today's read",
          'Check vitals',
          'Checked',
          'Heart rate typical · blood oxygen within range.',
          'HEART',
          'Typical',
          'OXYGEN',
          'Within range',
          'STEPS',
        ]),
      );
      expect(said.where((w) => w.startsWith('TODAY AT ')), hasLength(1));
      expect(said.where(others.hasMatch), isEmpty);
      // The circle carries no figure: it would pass for readiness.
      expect(
        find.descendant(
          of: find.byType(ProgressRing),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
      // The cards are where PRANA's are: above the day's intent.
      final cards = tester.getTopLeft(find.text('STEPS')).dy;
      expect(cards, lessThan(tester.getTopLeft(find.byType(IntentRow)).dy));
      final talk = find.text('Hold your ring and speak', skipOffstage: false);
      await tester.scrollUntilVisible(talk, 200,
          scrollable: find.byType(Scrollable).first);
      expect(
        tester.getTopLeft(talk).dy,
        greaterThan(tester.getTopLeft(find.byType(SuggestedPracticeBlock)).dy),
      );
      await finish(tester);
    });

    testWidgets('Home says when a check read nothing', (tester) async {
      // The reading from before the check stays, and is not passed off as new.
      await show(tester, const HomeScreen(),
          ring(history: read)..missedAt = now.add(const Duration(seconds: 2)));
      expect(words(tester),
          containsAll(['Checked', 'Heart rate needed a retake.']));
      await finish(tester);
    });

    testWidgets('a reading after that check settles it', (tester) async {
      await show(
          tester,
          const HomeScreen(),
          ring(history: read)
            ..missedAt = now.subtract(const Duration(seconds: 2)));
      expect(words(tester), isNot(contains('Heart rate needed a retake.')));
      await finish(tester);
    });

    testWidgets('Home says how, before the first reading', (tester) async {
      await show(tester, const HomeScreen(), ring());
      final said = words(tester);
      expect(said, containsAll(['Check vitals', 'NO READING YET', 'No reading']));
      expect(said.where((w) => w.startsWith('Wear your ring snugly')),
          hasLength(1));
      await finish(tester);
    });

    for (final inReach in [true, false]) {
    for (final (name, screen) in [
      ('Home', const HomeScreen()),
      ('Notifications', const NotificationSettingsScreen()),
      ('Your practice', const YourWeekScreen()),
      ('Practice', const PracticeScreen()),
      ('You', const YouScreen()),
    ]) {
      testWidgets('$name says nothing of the rest, in reach: $inReach',
          (tester) async {
        await show(tester, screen, ring(history: read, inReach: inReach));
        expect(words(tester).where(others.hasMatch), isEmpty);
        await finish(tester);
      });
    }

    testWidgets(
        'Metrics has a row for each, and none for the rest, '
        'in reach: $inReach', (tester) async {
      await show(
          tester, const MetricsScreen(), ring(history: read, inReach: inReach));
      final said = words(tester);
      expect(
        said,
        containsAll(['Heart rate', 'Blood oxygen', 'See all & test', 'STEPS']),
      );
      expect(said, isNot(contains('CALORIES')));
      expect(said.where((w) => w.startsWith('Taken at ')), hasLength(1));
      // Said once, so that nobody waits for a night after a sync.
      final missing = said.where((w) => w.contains('Sleep and HRV are not'));
      expect(missing, hasLength(1));
      expect(
        said.difference(missing.toSet()).where(others.hasMatch),
        isEmpty,
      );
      expect(
        said.intersection(const {
          'HRV', 'Sleep', 'Stress', 'Temperature', 'Blood pressure', 'Glucose', //
        }),
        isEmpty,
      );
      await finish(tester);
    });
    }

    testWidgets('the heart rate page shows the reading, not a resting one',
        (tester) async {
      final fake = ring(history: read);
      await show(
        tester,
        VitalsDetailScreen(
          controller: fake,
          metric: VitalsMetricKind.heartRate,
        ),
        fake,
      );
      final said = words(tester);
      expect(said, contains('63'));
      expect(said.where((w) => w.contains('last night')), isEmpty);
      await finish(tester);
    });

    testWidgets("one reading's value is not shown as another's",
        (tester) async {
      final fake = ring(history: read)
        ..measured = MeasurementOutcome(
          type: DeviceAppControlMeasureHealthDataType.bloodOxygen,
          captured: true,
          at: DateTime.now(),
          value: '97',
        );
      Future<Set<String>> said(VitalsMetricKind metric) async {
        await show(
          tester,
          VitalsDetailScreen(
            key: ValueKey(metric),
            controller: fake,
            metric: metric,
          ),
          fake,
        );
        return words(tester);
      }

      expect(await said(VitalsMetricKind.spo2), contains('New reading · 97 %'));
      expect(
        (await said(VitalsMetricKind.heartRate)).where((w) => w.contains('97')),
        isEmpty,
      );
      await finish(tester);
    });

    testWidgets('exports offer the readings, and no nights', (tester) async {
      await show(tester, const ExportsScreen(section: ExportSection.health),
          ring(history: read));
      expect(words(tester), contains('Every vital reading'));
      expect(words(tester), isNot(contains('Sleep nights')));
      await finish(tester);
    });

    test('its check is described, never judged', () {
      final state = WellnessState.fromCheck(heartRate: 88, bloodOxygen: 98);
      expect(
        wellnessResultSentence(state),
        'Heart rate typical · blood oxygen within range.',
      );
      expect(WellnessState.fromCheck().hasData, isFalse);
    });

    test('a practice keeps its heart rate, and loses the rest', () {
      for (final a in kActivities) {
        final said = [
          practiceBlurb(a, tracksBody: false, takesReadings: true),
          ...practiceSteps(a.how, tracksBody: false, takesReadings: true),
        ];
        for (final line in said) {
          expect(line, isNot(matches(RegExp(r'\bHRV\b|[Ss]tress'))),
              reason: a.id);
        }
      }
      final ride = kActivities.firstWhere((a) => a.id == 'boxing');
      expect(
        practiceBlurb(ride, tracksBody: false, takesReadings: true),
        ride.blurb,
      );
    });
  });

  test('Nova is told what the ring is, not that a night is missing', () {
    NovaFacts facts({
      required bool tracks,
      bool mic = false,
      bool measures = false,
      String? readings,
    }) =>
        NovaFacts(
          now: DateTime(2026, 12, 24, 15),
          lastNight: null,
          nightReason: MissingNightReason.neverSynced,
          yesterday: null,
          today: NovaDay(day: DateTime(2026, 12, 24)),
          hrvBase: null,
          restingHrBase: null,
          intent: DayIntent.recover,
          intentConfirmed: false,
          hasRing: true,
          ringTracksBody: tracks,
          ringHasMic: mic,
          ringTakesReadings: measures,
          readingsToday: readings,
          lastSyncedAt: DateTime(2026, 12, 24, 14),
          batteryPercent: 93,
        );
    expect(formatNovaData(facts(tracks: true)), contains('last night: missing'));
    final voice = formatNovaData(facts(tracks: false));
    expect(voice, isNot(contains('last night')));
    expect(voice, isNot(contains('mic')));
    expect(voice, contains('do not offer to check or track them'));
    expect(formatNovaData(facts(tracks: true)), isNot(contains('offer')));
    expect(formatNovaData(facts(tracks: false, mic: true)),
        contains('has a mic'));
    final asked = facts(
      tracks: false,
      measures: true,
      readings: 'heart rate 63 bpm at 10:44',
    );
    expect(formatNovaData(asked), contains('measures heart rate and blood'));
    expect(formatNovaData(asked),
        contains('readings today: heart rate 63 bpm at 10:44'));
    // A new reading is told to her once.
    expect(novaDataKey(asked), contains('63 bpm'));
  });
}
