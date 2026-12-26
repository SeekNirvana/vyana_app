import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/ring/ring_kind.dart';
import 'package:vyana/src/theme/app_theme.dart';
import 'package:vyana_sdk/vyana_sdk.dart' hide RingKind;

import 'support/temp_folder.dart';

/// Items 149, 150 and 151: how a reading taken by hand starts, ends and shows.
typedef _Type = DeviceAppControlMeasureHealthDataType;

const _features = {
  'isSupportHeartRate': true,
  'isSupportStartHeartRateMeasurement': true,
  'isSupportBloodOxygen': true,
  'isSupportStartBloodOxygenMeasurement': true,
};

class _FakeRing extends RingRepository {
  _FakeRing(this.kind);
  final RingKind kind;
  final commands = <String>[];

  /// The ring's answer to a start. It takes it at once otherwise.
  Future<bool> Function()? answer;

  /// Whether it says that a reading Vyana stopped is over.
  bool reportsStop = true;
  RingHistory stored = RingHistory.empty();
  int syncs = 0;
  late void Function(dynamic event) emit;

  void end(_Type type, int state) => emit({
        NativeEventType.deviceHealthDataMeasureStateChange: {
          'state': state,
          'healthDataType': type.index,
        },
      });
  void heartRate(int bpm) =>
      emit({NativeEventType.deviceRealHeartRate: bpm});

  @override
  Future<bool> measure(_Type type, bool isEnable) async {
    commands.add('${isEnable ? 'start' : 'stop'} ${type.name}');
    if (!isEnable && reportsStop) scheduleMicrotask(() => end(type, 0));
    return isEnable ? await (answer?.call() ?? Future.value(true)) : true;
  }

  @override
  RingKind get activeKind => kind;
  @override
  RingVoice? get voice => null;
  @override
  RingCapabilities get capabilities => const RingCapabilities();
  @override
  Future<void> initialize(
    void Function(dynamic event) onEvent, {
    SavedPranaRing? savedRing,
  }) async =>
      emit = onEvent;
  @override
  Future<bool> isConnected() async => true;
  @override
  Future<int?> bluetoothState() async => null;
  @override
  Future<DeviceBasicSnapshot?> probeConnectedBasicInfo() async => null;
  @override
  Future<String?> connectedRingMac() async => null;
  @override
  Future<bool> reconnect(SavedPranaRing ring) async => true;
  @override
  Future<bool> setRealtimeData(bool isEnable,
          {DeviceRealTimeDataType dataType = DeviceRealTimeDataType.step}) async =>
      true;
  @override
  Future<RingSyncResult> sync({bool includeSleep = true}) async {
    syncs++;
    return RingSyncResult(
      basicInfo: null,
      features: DeviceFeatureSnapshot.fromDynamic(_features),
      history: stored,
      vitals: RingVitals.fromHistory(stored, null),
    );
  }
}

RingHistory _heartRates(Map<DateTime, int> records) => RingHistory(
      steps: const [],
      sleep: const [],
      heartRate: [
        for (final MapEntry(:key, :value) in records.entries)
          {
            'startTimeStamp': key.millisecondsSinceEpoch ~/ 1000,
            'heartRate': value,
          },
      ],
      bloodPressure: const [],
      combined: const [],
      invasive: const [],
      sport: const [],
    );

final _heart =
    realtimeMeasurementActions.firstWhere((a) => a.type == _Type.heartRate);
const _failed = "Couldn't get a reading. Keep the ring snug and try again.";
const _notStarted = "Couldn't start a reading. Try again in a moment.";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  runInTempFolder();

  late _FakeRing ring;
  late RingController c;

  Future<void> until(bool Function() isSo) async {
    for (var i = 0; i < 200 && !isSo(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(isSo(), isTrue);
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  Future<void> connect(
    RingKind kind, {
    Duration limit = const Duration(seconds: 5),
    Duration commandLimit = const Duration(seconds: 2),
  }) async {
    SharedPreferences.setMockInitialValues({});
    await PranaRingStore.save(SavedPranaRing.fromDevice(
      const {'macAddress': '08:00:00:00:01:5C'},
      kind: kind,
    ));
    ring = _FakeRing(kind);
    c = RingController(
      repository: ring,
      readingLimit: limit,
      commandLimit: commandLimit,
    );
    addTearDown(c.dispose);
    await c.initialize();
    await until(() => ring.syncs > 0 && !c.isSyncing && c.isConnected);
  }

  /// What the list on the heart rate screen shows.
  List<String> rows() => [
        for (final p in withCapturedReadings(
          vitalHistoryPoints(c.history, VitalsMetricKind.heartRate),
          c.capturedReadingsFor(VitalsMetricKind.heartRate),
          unit: 'bpm',
        ))
          p.label,
      ];

  test('how long a reading may take, by ring and kind', () {
    Map<String, int> limitsOf(RingKind kind) {
      final c = RingController(repository: _FakeRing(kind));
      addTearDown(c.dispose);
      return {
        for (final a in realtimeMeasurementActions)
          a.label: c.readingLimitFor(a.type).inSeconds,
      };
    }

    expect(limitsOf(RingKind.prana), {
      'Heart rate': 30,
      'SpO2': 65,
      'Blood pressure': 30,
      'Temperature': 30,
      'HRV': 65,
      'Glucose': 30,
    });
    expect(limitsOf(RingKind.svara).values.toSet(), {65});
  });

  for (final kind in RingKind.values) {
    group('${kind.name}: item 149, no reading hangs', () {
      test('the ring never answers the start', () async {
        await connect(kind, commandLimit: const Duration(milliseconds: 100));
        ring.answer = () => Completer<bool>().future;
        await c.runMeasurement(_heart);
        expect(c.isMeasuring, isFalse);
        expect(c.readingNotice, _notStarted);
        // It may still get round to the command.
        await settle();
        expect(ring.commands, ['start heartRate', 'stop heartRate']);
      });

      test('the limit counts from the tap, not from the answer', () async {
        await connect(kind, limit: const Duration(milliseconds: 300));
        ring.answer = () => Completer<bool>().future;
        unawaited(c.runMeasurement(_heart));
        await settle();
        expect(c.isMeasuring, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(c.isMeasuring, isFalse);
      });

      test('no value in time: stopped, and said so', () async {
        await connect(kind, limit: const Duration(milliseconds: 200));
        await c.runMeasurement(_heart);
        await until(() => !c.isMeasuring);
        expect(ring.commands, ['start heartRate', 'stop heartRate']);
        expect(c.lastMeasurement!.captured, isFalse);
        expect(c.testStatus, _failed);
      });

      test('a value in time: the newest one stands', () async {
        await connect(kind, limit: const Duration(milliseconds: 300));
        await c.runMeasurement(_heart);
        ring
          ..heartRate(70)
          ..heartRate(74);
        await until(() => !c.isMeasuring);
        expect(c.lastMeasurement!.value, '74');
        await settle();
        expect(rows(), ['74 bpm']);
      });

      test('Cancel stops the ring, keeps nothing, and frees the next', () async {
        await connect(kind);
        ring.reportsStop = false;
        await c.runMeasurement(_heart);
        ring.heartRate(70);
        final cancelled = c.cancelReading();
        expect(c.isMeasuring, isFalse);
        expect(c.lastMeasurement, isNull);
        await settle();
        expect(ring.commands, ['start heartRate', 'stop heartRate']);

        // The next one waits until the ring says that this one is over, or
        // its end would end the new reading.
        unawaited(c.runMeasurement(_heart));
        await settle();
        expect(ring.commands.length, 2);
        ring.end(_Type.heartRate, 0);
        await cancelled;
        await settle();
        expect(ring.commands.last, 'start heartRate');
        expect(ring.commands.length, 3);
        expect(c.isMeasuring, isTrue);
        expect(rows(), isEmpty);
      });

      test('Cancel stops Check vitals too', () async {
        await connect(kind);
        unawaited(c.runAllVitals());
        await until(() => ring.commands.isNotEmpty);
        await c.cancelReading();
        expect(c.allVitalsRunning, isFalse);
        expect(c.allVitalsPhase, AllVitalsPhase.idle);
        expect(c.canCancelReading, isFalse);
        await settle();
        await settle();
        expect(ring.commands, ['start heartRate', 'stop heartRate']);
      });
    });

    group('${kind.name}: item 150, the last result makes way late', () {
      Future<void> takeOne() async {
        await c.runMeasurement(_heart);
        ring
          ..heartRate(72)
          ..end(_Type.heartRate, 1);
        expect(c.lastMeasurement!.value, '72');
        await until(() => !c.isSyncing);
      }

      test('once the ring has started the next', () async {
        await connect(kind);
        await takeOne();
        final answer = Completer<bool>();
        ring.answer = () => answer.future;
        final started = c.runMeasurement(_heart);
        await settle();
        expect(c.isStartingReading, isTrue);
        expect(c.lastMeasurement!.value, '72');
        answer.complete(true);
        await started;
        expect(c.isStartingReading, isFalse);
        expect(c.lastMeasurement, isNull);
      });

      test('and stays when the next cannot start', () async {
        await connect(kind);
        await takeOne();
        ring.answer = () async => false;
        await c.runMeasurement(_heart);
        expect(c.isMeasuring, isFalse);
        expect(c.lastMeasurement!.value, '72');
        expect(c.readingNotice, _notStarted);
      });
    });

    group('${kind.name}: item 151, one reading, one value', () {
      test('the first value does not end it', () async {
        await connect(kind);
        await c.runMeasurement(_heart);
        ring.heartRate(91);
        expect(c.isMeasuring, isTrue);
        expect(c.hasFirstValue, isTrue);
        ring
          ..heartRate(0)
          ..heartRate(76)
          // One the ring took by itself.
          ..end(_Type.bloodOxygen, 1);
        expect(c.isMeasuring, isTrue);
        ring.end(_Type.heartRate, 1);
        expect(c.isMeasuring, isFalse);
        expect(c.lastMeasurement!.value, '76');
        // What comes after it is over is not this reading.
        ring
          ..heartRate(99)
          ..end(_Type.heartRate, 1);
        await until(() => !c.isSyncing);
        expect(c.lastMeasurement!.value, '76');
        expect(c.capturedReadingsFor(VitalsMetricKind.heartRate).length, 1);
      });

      test('what the ring saved takes its place, once', () async {
        await connect(kind);
        await c.runMeasurement(_heart);
        final now = DateTime.now();
        ring.heartRate(76);
        ring
          ..stored = _heartRates({
            now.subtract(const Duration(minutes: 1)): 64,
            now: 79,
          })
          ..end(_Type.heartRate, 1);
        expect(c.lastMeasurement!.value, '76');
        await until(() => c.lastMeasurement!.value == '79');
        expect(rows(), ['64 bpm', '79 bpm']);
        expect(
          c.capturedReadingsFor(VitalsMetricKind.heartRate).single.text,
          '79',
        );
      });

      test('an earlier record of the ring is not this reading', () async {
        await connect(kind);
        ring.stored = _heartRates({
          DateTime.now().subtract(const Duration(seconds: 40)): 64,
        });
        await c.runMeasurement(_heart);
        ring
          ..heartRate(76)
          ..end(_Type.heartRate, 1);
        final before = ring.syncs;
        await until(() => ring.syncs > before && !c.isSyncing);
        expect(c.lastMeasurement!.value, '76');
        expect(rows(), ['64 bpm', '76 bpm']);
        final page = measurementSeriesFor(_heart, c.measurementSnapshot.value);
        expect(page.latestText, '76');
        expect(page.points.map((p) => p.label), rows());
      });

      test('Check vitals reads all, and syncs once at the end', () async {
        await connect(kind);
        final before = ring.syncs;
        unawaited(c.runAllVitals());
        await until(() => ring.commands.length == 1);
        await settle();
        ring
          ..heartRate(70)
          ..heartRate(72)
          ..stored = _heartRates({DateTime.now(): 73})
          ..end(_Type.heartRate, 1);
        await until(() => ring.commands.length == 2);
        await settle();
        expect(ring.syncs, before);
        ring
          ..emit({NativeEventType.deviceRealBloodOxygen: 98})
          ..end(_Type.bloodOxygen, 1);
        await until(() => c.allVitalsPhase == AllVitalsPhase.done);
        expect(ring.commands, ['start heartRate', 'start bloodOxygen']);
        expect(ring.syncs, before + 1);
        expect(c.allVitalsMissedSome, isFalse);
        expect(rows(), ['73 bpm']);
      });
    });
  }

  test('Check vitals leaves out HRV and glucose, which a sync brings', () {
    final all = DeviceFeatureSnapshot.fromDynamic(const {
      ..._features,
      'isSupportStartBloodPressureMeasurement': true,
      'isSupportStartBodyTemperatureMeasurement': true,
      'isSupportStartHRVMeasurement': true,
      'isSupportStartBloodGlucoseMeasurement': true,
    });
    List<String> labels(List<MeasurementAction> actions) =>
        [for (final a in actions) a.label];
    expect(
      labels(checkVitalsActionsFor(all, RingKind.prana)),
      ['Heart rate', 'SpO2', 'Blood pressure', 'Temperature'],
    );
    expect(
      labels(measurementActionsFor(all, RingKind.prana)),
      containsAll(['HRV', 'Glucose']),
    );
    expect(
      labels(checkVitalsActionsFor(
          DeviceFeatureSnapshot.fromDynamic(_features), RingKind.svara)),
      ['Heart rate', 'SpO2'],
    );
    expect(checkVitalsActionsFor(null, RingKind.prana), isEmpty);
  });

  group('a temperature, which a PRANA repeats without an end', () {
    final temperature = realtimeMeasurementActions
        .firstWhere((a) => a.type == _Type.bodyTemperature);
    void send(double value) =>
        ring.emit({NativeEventType.deviceRealTemperature: value});

    testWidgets('ends soon after its first value', (tester) async {
      await tester.runAsync(
          () => connect(RingKind.prana, limit: const Duration(seconds: 30)));
      unawaited(c.runMeasurement(temperature));
      await tester.pump();
      send(36.7);
      await tester.pump(const Duration(seconds: 4));
      send(36.8);
      expect(c.isMeasuring, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(c.isMeasuring, isFalse);
      expect(c.lastMeasurement!.value, '36.8');
      expect(ring.commands, ['start bodyTemperature', 'stop bodyTemperature']);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('and not before one came', (tester) async {
      await tester.runAsync(
          () => connect(RingKind.prana, limit: const Duration(seconds: 30)));
      unawaited(c.runMeasurement(temperature));
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(c.isMeasuring, isTrue);
      await tester.pump(const Duration(seconds: 10));
      expect(c.isMeasuring, isFalse);
      expect(c.lastMeasurement!.captured, isFalse);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  test('finished without a value on the way, but saved', () async {
    await connect(RingKind.prana);
    await c.runMeasurement(_heart);
    ring
      ..stored = _heartRates({DateTime.now(): 71})
      ..end(_Type.heartRate, 1);
    await until(() => c.lastMeasurement!.captured);
    expect(c.lastMeasurement!.value, '71');
  });

  test('failed, and what is stored around then is another reading', () async {
    await connect(RingKind.prana);
    await c.runMeasurement(_heart);
    final before = ring.syncs;
    ring
      ..stored = _heartRates({DateTime.now(): 71})
      ..end(_Type.heartRate, 2);
    await until(() => ring.syncs > before && !c.isSyncing);
    expect(c.lastMeasurement!.captured, isFalse);
    expect(c.testStatus, _failed);
  });

  group('the card', () {
    Future<_Shown> show(WidgetTester tester, _Shown ring) async {
      addTearDown(ring.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: VyanaTheme.light(),
        home: VitalsDetailScreen(
          controller: ring,
          metric: VitalsMetricKind.heartRate,
        ),
      ));
      return ring;
    }

    MeasurementOutcome outcome({String? value}) => MeasurementOutcome(
          type: _Type.heartRate,
          captured: value != null,
          at: DateTime(2026, 12, 26, 10, 41),
          value: value,
        );

    for (final value in ['72', null]) {
      final title =
          value == null ? "Couldn't get a reading" : 'New reading · 72 bpm';
      testWidgets('"$title" is no button', (tester) async {
        final ring =
            await show(tester, _Shown()..measured = outcome(value: value));
        await tester.ensureVisible(find.text(title));
        await tester.tap(find.text(title));
        expect(ring.asked, isEmpty);
        await tester.tap(find.text('Take another reading'));
        expect(ring.asked, ['start']);
      });
    }

    testWidgets('Cancel while it measures', (tester) async {
      final ring = await show(tester, _Shown()..running = true);
      await tester.ensureVisible(find.text('Measuring…'));
      await tester.tap(find.text('Measuring…'));
      expect(ring.asked, isEmpty);
      await tester.tap(find.text('Cancel'));
      expect(ring.asked, ['cancel']);
    });

    testWidgets('the old result while the next one starts', (tester) async {
      await show(
        tester,
        _Shown()
          ..measured = outcome(value: '72')
          ..running = true
          ..starting = true,
      );
      expect(find.text('New reading · 72 bpm'), findsOneWidget);
      expect(find.text('Starting another reading…'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Take another reading'), findsNothing);
    });

    testWidgets('and when it could not start', (tester) async {
      await show(
        tester,
        _Shown()
          ..measured = outcome(value: '72')
          ..notice = _notStarted,
      );
      expect(find.text('New reading · 72 bpm'), findsOneWidget);
      expect(find.text(_notStarted), findsOneWidget);
      expect(find.text('Take another reading'), findsOneWidget);
    });
  });
}

class _Shown extends RingController {
  MeasurementOutcome? measured;
  bool running = false;
  bool starting = false;
  String? notice;
  final asked = <String>[];

  @override
  bool get isConnected => true;
  @override
  bool get isMeasuring => running;
  @override
  bool get isStartingReading => starting;
  @override
  bool get canCancelReading => running;
  @override
  String? get readingNotice => notice;
  @override
  MeasurementOutcome? get lastMeasurement => measured;
  @override
  DeviceFeatureSnapshot? get features =>
      DeviceFeatureSnapshot.fromDynamic(_features);
  @override
  Future<void> runMeasurement(MeasurementAction action) async =>
      asked.add('start');
  @override
  Future<void> cancelReading() async => asked.add('cancel');
}
