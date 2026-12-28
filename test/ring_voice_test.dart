import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/ring/ring_kind.dart';
import 'package:vyana/src/services/backup_payload.dart';
import 'package:vyana/src/services/hold_recorder.dart';
import 'package:vyana/src/services/voice_notes_service.dart';
import 'package:vyana_sdk/vyana_sdk.dart' hide RingKind;

import 'support/temp_folder.dart';

/// v1.2.0: hold to talk and voice notes. What was said cannot be said again,
/// so whatever goes wrong afterwards, the sound must still be there.
class _FakeVoice implements RingVoice {
  final _events = StreamController<SvaraVoiceEvent>.broadcast(sync: true);
  final _counts = StreamController<int>.broadcast(sync: true);
  final log = <String>[];

  /// Recordings on the ring, oldest first.
  List<String> onRing = [];
  bool confirmsDelete = true;

  /// Deletes when asked, and says nothing about it.
  bool deletesSilently = false;

  /// Said to be deleted, and still there.
  bool losesDeletes = false;
  Object? armError;

  void emit(SvaraVoiceEvent event) => _events.add(event);

  @override
  Stream<SvaraVoiceEvent> get events => _events.stream;
  @override
  Stream<int> get recordingCount => _counts.stream;
  @override
  Stream<SvaraDownloadProgressEvent> get downloadProgress =>
      const Stream.empty();
  @override
  Future<void> armHoldToTalk(
    SvaraVoiceDestination destination, {
    required String directory,
    bool streamAudio = false,
  }) async {
    if (armError case final error?) throw error;
    log.add('arm ${destination.name}');
  }

  @override
  Future<void> disarmHoldToTalk() async => log.add('disarm');
  @override
  Future<void> handled(SvaraVoiceDestination destination) async =>
      log.add('handled');
  bool isRecording = false;
  int asked = 0;

  @override
  Future<SvaraRecordings> recordings() async {
    asked++;
    return SvaraRecordings(count: onRing.length, isRecording: isRecording);
  }

  @override
  Future<bool> stopRecording() async {
    log.add('stop');
    final was = isRecording;
    if (was) onRing = [...onRing, 'stopped'];
    isRecording = false;
    return was;
  }

  @override
  Future<SvaraAudioFile> downloadOldest({
    required String directory,
    bool deleteFromRing = false,
  }) async {
    log.add(deleteFromRing ? 'move' : 'copy');
    if (onRing.isEmpty) throw const SvaraException('noRecordingFile', '');
    final id = onRing.first;
    final file = File(p.join(directory, 'svara-ring-$id.wav'));
    await file.writeAsBytes(Uint8List(44 + 32000));
    final deleted = deleteFromRing && confirmsDelete;
    if (!losesDeletes && (deleted || (deleteFromRing && deletesSilently))) {
      onRing = onRing.sublist(1);
    }
    return SvaraAudioFile(
      path: file.path,
      duration: const Duration(seconds: 1),
      recordedAt: DateTime(2026, 12, 20),
      id: id,
      deletedFromRing: deleted,
    );
  }

  @override
  Future<bool> deleteFromRing(SvaraAudioFile saved) async => false;
  @override
  Future<void> cancelDownload() async {}
}

/// The phone's mic.
class _FakeMic implements HoldRecorder {
  bool allowed = true;
  bool answers = true;
  int seconds = 2;
  String? recording;
  int asked = 0;

  @override
  Future<bool> isAllowed() async => allowed;
  @override
  Future<bool> ask() async {
    asked++;
    return allowed = answers;
  }

  @override
  Future<void> start(String path) async => recording = path;
  @override
  Future<void> stop() async {
    await File(recording!).writeAsBytes(Uint8List(44 + 32000 * seconds));
    recording = null;
  }

  @override
  Future<void> dispose() async {}
}

class _FakeRing extends RingRepository {
  _FakeRing({this.hasMic = true, this.keepsRecordings = false});
  final bool hasMic;

  /// Without a mic for holds.
  final bool keepsRecordings;
  final fakeVoice = _FakeVoice();
  bool connected = true;
  late void Function(dynamic event) emit;

  @override
  RingVoice? get voice => fakeVoice;
  @override
  RingCapabilities get capabilities =>
      hasMic
          ? RingCapabilities.svara
          : RingCapabilities(ringRecordings: keepsRecordings);
  @override
  RingKind get activeKind => RingKind.svara;
  @override
  Future<void> initialize(
    void Function(dynamic event) onEvent, {
    SavedPranaRing? savedRing,
  }) async =>
      emit = onEvent;
  @override
  Future<bool> isConnected() async => connected;
  @override
  Future<int?> bluetoothState() async => null;
  @override
  Future<DeviceBasicSnapshot?> probeConnectedBasicInfo() async => null;
  @override
  Future<String?> connectedRingMac() async => null;
  @override
  Future<bool> reconnect(SavedPranaRing ring) async => connected;
  @override
  Future<RingSyncResult> sync({bool includeSleep = true}) async =>
      RingSyncResult(
        basicInfo: null,
        features: DeviceFeatureSnapshot.fromDynamic(
            const {'isSupportPressure': true}),
        history: RingHistory.empty(),
        vitals: RingVitals.empty(),
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  runInTempFolder();
  late VyanaDatabase db;
  late Directory temp;
  late VoiceNotesService notes;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = VyanaDatabase(NativeDatabase.memory());
    temp = await Directory.systemTemp.createTemp('vyana_voice');
    notes = VoiceNotesService(db, folder: () async => p.join(temp.path, 'v'));
  });
  tearDown(() async {
    await db.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 200));

  /// For what goes through files: how long that takes depends on how busy the
  /// computer is.
  Future<void> until(bool Function() isSo) async {
    for (var i = 0; i < 100 && !isSo(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(isSo(), isTrue);
  }

  Future<String> spoken(String name) async {
    final file = File(p.join(await notes.folder(), name));
    await file.writeAsBytes(Uint8List(44 + 64000));
    return file.path;
  }

  group('hold to talk', () {
    late _FakeRing ring;
    late RingVoiceController voice;
    late RingController controller;
    late List<String> said;
    var novaReady = false;
    Object? transcribeError;

    late _FakeMic mic;
    var onScreen = true;

    Future<void> start({
      bool nova = false,
      bool ringMic = true,
      bool keepsRecordings = false,
    }) async {
      mic = _FakeMic();
      onScreen = true;
      novaReady = nova;
      transcribeError = null;
      await PranaRingStore.save(SavedPranaRing.fromDevice(
        const {'macAddress': '08:00:00:00:01:5C'},
        kind: RingKind.svara,
      ));
      ring = _FakeRing(hasMic: ringMic, keepsRecordings: keepsRecordings);
      controller = RingController(repository: ring);
      addTearDown(controller.dispose);
      await controller.initialize();
      voice = RingVoiceController(
        ring: controller,
        notes: notes,
        recorder: mic,
        isOnScreen: () => onScreen,
        patience: const Duration(milliseconds: 300),
        novaIsReady: () async => novaReady,
        transcribe: (path) async {
          if (transcribeError case final error?) throw error;
          return 'How did I sleep?';
        },
      );
      addTearDown(voice.dispose);
      said = [];
      voice.notices.listen((notice) => said.add(notice.text));
      await settle();
      // The first start of a run can take longer, and whether the ring has a
      // mic is only known after its first sync.
      for (var i = 0;
          i < 20 &&
              (ringMic
                  ? ring.fakeVoice.log.isEmpty || !voice.hasMic
                  : !voice.usesPhoneMic);
          i++) {
        await settle();
      }
    }

    Future<void> hold() async {
      final destination = novaReady
          ? SvaraVoiceDestination.assistant
          : SvaraVoiceDestination.voiceNote;
      ring.fakeVoice.emit(SvaraVoiceEvent(
        SvaraVoicePhase.completed,
        sessionId: '1',
        destination: destination,
        file: SvaraAudioFile(
          path: await spoken('svara-hold-1.wav'),
          duration: const Duration(seconds: 2),
          recordedAt: DateTime(2026, 12, 20, 9),
        ),
      ));
      await settle();
    }

    test('where it goes is settled on connecting, before any press', () async {
      await start();
      expect(ring.fakeVoice.log, ['arm voiceNote']);
      novaReady = true;
      voice.refresh();
      await settle();
      expect(ring.fakeVoice.log, ['arm voiceNote', 'arm assistant']);
      // Nothing changed, so the ring is left alone.
      voice.refresh();
      await settle();
      expect(ring.fakeVoice.log, hasLength(2));
    });

    void phase(SvaraVoicePhase phase, {bool mic = true}) =>
        ring.fakeVoice.emit(SvaraVoiceEvent(
          phase,
          sessionId: '',
          destination: mic ? SvaraVoiceDestination.voiceNote : null,
        ));

    test('a hold the ring never finishes is not left at "Saving"', () async {
      await start();
      phase(SvaraVoicePhase.pressed);
      phase(SvaraVoicePhase.released);
      await pumpEventQueue();
      expect(said.last, 'Saving what you said…');
      await settle();
      await settle();
      expect(said.last, startsWith('Your ring has not sent what you said.'));
      // Late, and still kept.
      await hold();
      expect(await db.allVoiceNotes(), hasLength(1));
      expect(said.last, 'Voice note saved. It is in your Journal.');
    });

    test('a hold without the mic says so, and nothing about saving', () async {
      await start();
      phase(SvaraVoicePhase.pressed, mic: false);
      phase(SvaraVoicePhase.released, mic: false);
      await until(() => said.isNotEmpty);
      await settle();
      expect(said, ['Your ring did not turn on its mic. Try again.']);
    });

    group('on a ring that sends no sound, the phone listens', () {
      Future<void> press() async {
        phase(SvaraVoicePhase.pressed, mic: false);
        await settle();
      }

      Future<void> release() async {
        phase(SvaraVoicePhase.released, mic: false);
        await settle();
      }

      Future<void> untilSaid(String start) =>
          until(() => said.isNotEmpty && said.last.startsWith(start));

      test('for as long as it is held, and keeps a voice note', () async {
        await start(ringMic: false);
        expect(voice.hasMic, isFalse);
        expect(voice.canHold, isTrue);
        await press();
        await untilSaid('Your phone is listening.');
        expect(mic.recording, isNotNull);
        await release();
        await untilSaid('Voice note saved. It is in your Journal.');
        expect(mic.recording, isNull);
        final note = (await db.allVoiceNotes()).single;
        expect(note.source, kVoiceNoteHold);
        expect(note.durationMs, 2000);
        expect((await notes.fileOf(note)).existsSync(), isTrue);
        // The ring is never armed, nor told of a finish it does not know.
        expect(ring.fakeVoice.log, isEmpty);
      });

      test('for Nova too', () async {
        await start(nova: true, ringMic: false);
        await press();
        await release();
        await until(() => voice.question != null);
        expect(voice.takeQuestion()!.text, 'How did I sleep?');
      });

      test('but not with Vyana in the background', () async {
        await start(ringMic: false);
        onScreen = false;
        await press();
        await release();
        expect(mic.recording, isNull);
        expect(said, isEmpty);
      });

      test('and asks for the mic once, before the first', () async {
        await start(ringMic: false);
        mic.allowed = false;
        await press();
        await release();
        expect(mic.asked, 1);
        expect(said.last, 'Ready. Hold your ring and speak.');
        expect(await db.allVoiceNotes(), isEmpty);
        await press();
        await release();
        await untilSaid('Voice note saved');
        expect(await db.allVoiceNotes(), hasLength(1));
      });

      test('a press by accident leaves nothing behind', () async {
        await start(ringMic: false);
        mic.seconds = 0;
        await press();
        await release();
        await untilSaid('Hold the ring a little longer');
        expect(await db.allVoiceNotes(), isEmpty);
        expect(Directory(await notes.folder()).listSync(), isEmpty);
      });

      test('a release at once still stops the recording', () async {
        await start(ringMic: false);
        phase(SvaraVoicePhase.pressed, mic: false);
        phase(SvaraVoicePhase.released, mic: false);
        await untilSaid('Voice note saved');
        expect(mic.recording, isNull);
        expect(await db.allVoiceNotes(), hasLength(1));
      });
    });

    test('what the ring sends live is kept, and a practice is not', () async {
      await start(ringMic: false);
      void send(int bpm, {bool last = false}) {
        ring.emit({NativeEventType.deviceRealHeartRate: bpm});
        if (!last) return;
        ring.emit({
          NativeEventType.deviceHealthDataMeasureStateChange: {
            'state': 1,
            'healthDataType':
                DeviceAppControlMeasureHealthDataType.heartRate.index,
          },
        });
      }

      send(71);
      expect(controller.history.heartRate, isEmpty);
      send(64, last: true);
      expect(
        vitalHistoryPoints(controller.history, VitalsMetricKind.heartRate)
            .map((p) => p.value),
        [64],
      );
      expect(controller.takesReadings, isTrue);
      expect(controller.tracksBody, isFalse);
      // A sync that brings nothing leaves it there.
      final synced = await controller.syncDeviceData();
      expect(synced?.snackMessage, 'Ring synced.');
      expect(controller.history.heartRate, hasLength(1));
      controller.setSessionActive(true);
      send(140, last: true);
      expect(controller.history.heartRate, hasLength(1));
    });

    test("the day's steps are the ring's total, counted once", () async {
      await start(ringMic: false);
      void walk(int steps) => ring.emit({
            NativeEventType.deviceRealStep: {
              'step': steps,
              'distance': steps ~/ 2,
              'calories': 0,
            },
            kReadingTakenAtKey: DateTime.now().millisecondsSinceEpoch,
          });
      walk(30);
      walk(48);
      walk(48);
      expect(controller.history.steps, hasLength(1));
      expect(HomeDashboard.from(controller).todaySteps, 48);
      expect(HomeDashboard.from(controller).todayDistanceMeters, 24);
      expect(controller.countsSteps, isTrue);
      expect(controller.tracksBody, isFalse);
    });

    test('it is settled again after every reconnect', () async {
      await start();
      ring.connected = false;
      ring.emit({
        NativeEventType.bluetoothStateChange: BluetoothState.disconnected,
      });
      // A short drop does not show, but the ring has forgotten all the same.
      expect(controller.isConnected, isTrue);
      ring.connected = true;
      ring.emit({
        NativeEventType.bluetoothStateChange: BluetoothState.connected,
      });
      await settle();
      expect(ring.fakeVoice.log.length, greaterThan(1));
      final armed = ring.fakeVoice.log.length;
      voice.refresh();
      await settle();
      expect(ring.fakeVoice.log, hasLength(armed));
    });

    test('a ring that would not listen is asked again once it reconnects',
        () async {
      await start();
      ring.fakeVoice.armError = const SvaraException('notConnected', '');
      ring.emit({
        NativeEventType.bluetoothStateChange: BluetoothState.disconnected,
      });
      await settle();
      ring.fakeVoice.log.clear();
      ring.fakeVoice.armError = null;
      ring.emit({
        NativeEventType.bluetoothStateChange: BluetoothState.connected,
      });
      await settle();
      expect(ring.fakeVoice.log, ['arm voiceNote']);
    });

    test('without Nova it is a voice note', () async {
      await start();
      await hold();
      final note = (await db.allVoiceNotes()).single;
      expect(note.source, kVoiceNoteHold);
      expect(note.durationMs, 2000);
      expect((await notes.fileOf(note)).existsSync(), isTrue);
      expect(ring.fakeVoice.log.last, 'handled');
      expect(voice.question, isNull);
      expect(said.last, contains('Voice note saved'));
    });

    test('with Nova it is a question, and the sound goes once answered',
        () async {
      await start(nova: true);
      await hold();
      final question = voice.takeQuestion()!;
      expect(question.text, 'How did I sleep?');
      expect(voice.question, isNull);
      // Still here while Nova is thinking.
      final note = (await db.allVoiceNotes()).single;
      final file = await notes.fileOf(note);
      expect(file.existsSync(), isTrue);
      await voice.answered(question);
      expect(await db.allVoiceNotes(), isEmpty);
      expect(file.existsSync(), isFalse);
    });

    test('if Nova fails, what was said is kept', () async {
      await start(nova: true);
      await hold();
      voice
        ..takeQuestion()
        ..notAnswered();
      final note = (await db.allVoiceNotes()).single;
      expect(note.transcript, 'How did I sleep?');
      expect((await notes.fileOf(note)).existsSync(), isTrue);
    });

    test('if it cannot be turned into words, it is kept', () async {
      await start(nova: true);
      transcribeError = StateError('No speech was detected.');
      await hold();
      expect(voice.question, isNull);
      expect(await db.allVoiceNotes(), hasLength(1));
      await settle();
      expect(said.last, contains('kept as a voice note'));
    });

    test('an old question is not sent by itself', () {
      final asked = DateTime(2026, 12, 20, 9);
      final question = RingQuestion(noteId: 'a', text: 'b', askedAt: asked);
      expect(question.isFresh(asked.add(const Duration(minutes: 5))), isTrue);
      expect(question.isFresh(asked.add(const Duration(hours: 1))), isFalse);
    });

    test('moving takes every recording, and empties the ring', () async {
      await start();
      ring.fakeVoice.onRing = ['a', 'b', 'c'];
      await voice.moveAll();
      expect(await db.allVoiceNotes(), hasLength(3));
      expect(ring.fakeVoice.onRing, isEmpty);
      expect(voice.recordingsOnRing, 0);
    });

    test('moving stops when the ring does not confirm the delete', () async {
      await start();
      ring.fakeVoice
        ..onRing = ['a', 'b']
        ..confirmsDelete = false;
      await voice.moveAll();
      expect(await db.allVoiceNotes(), hasLength(1));
      // Asked again, the same recording is not a second note.
      await voice.moveAll();
      expect(await db.allVoiceNotes(), hasLength(1));
      expect(ring.fakeVoice.onRing, ['a', 'b']);
    });

    test('a ring that deletes without answering is believed by its count',
        () async {
      await start();
      ring.fakeVoice
        ..onRing = ['a', 'b']
        ..confirmsDelete = false
        ..deletesSilently = true;
      await voice.moveAll();
      expect(await db.allVoiceNotes(), hasLength(2));
      expect(voice.recordingsOnRing, 0);
      await settle();
      expect(said.last, '2 recordings moved.');
    });

    test('a delete that never reached the ring does not repeat forever',
        () async {
      await start();
      ring.fakeVoice
        ..onRing = ['a', 'b']
        ..losesDeletes = true;
      await voice.moveAll();
      expect(await db.allVoiceNotes(), hasLength(1));
      expect(ring.fakeVoice.log.where((l) => l == 'move'), hasLength(2));
      await settle();
      expect(said.last, contains('your ring still has it'));
    });

    test('a ring that only keeps recordings still uses the phone\'s mic',
        () async {
      await start(ringMic: false, keepsRecordings: true);
      expect(voice.keepsRecordings, isTrue);
      expect(voice.canReachRecordings, isTrue);
      expect(voice.hasMic, isFalse);
      expect(controller.hasMic, isFalse);
      expect(voice.usesPhoneMic, isTrue);
      ring.fakeVoice.emit(
          const SvaraVoiceEvent(SvaraVoicePhase.pressed, sessionId: ''));
      await until(() => mic.recording != null);
      // Not asked while the ring is held.
      final asked = ring.fakeVoice.asked;
      await voice.loadRecordings();
      expect(ring.fakeVoice.asked, asked);
      ring.fakeVoice.emit(
          const SvaraVoiceEvent(SvaraVoicePhase.released, sessionId: ''));
      await until(
          () => said.isNotEmpty && said.last.contains('Voice note saved'));
      expect((await db.allVoiceNotes()).single.source, kVoiceNoteHold);
    });

    test('nothing leaves the ring by itself', () async {
      await start(ringMic: false, keepsRecordings: true);
      ring.fakeVoice.onRing = ['a', 'b'];
      await voice.loadRecordings();
      expect(voice.recordingsOnRing, 2);
      await controller.syncDeviceData();
      ring.connected = false;
      await controller.reconnectSavedRing(force: true);
      ring.connected = true;
      await controller.reconnectSavedRing(force: true);
      await settle();
      voice.refresh();
      await voice.loadRecordings();
      expect(ring.fakeVoice.log, isEmpty);
      expect(ring.fakeVoice.onRing, ['a', 'b']);
      expect(await db.allVoiceNotes(), isEmpty);
    });

    test('a recording under way can be stopped, and stays on the ring',
        () async {
      await start(ringMic: false, keepsRecordings: true);
      ring.fakeVoice.isRecording = true;
      await voice.loadRecordings();
      expect(voice.isRingRecording, isTrue);
      await voice.stopRingRecording();
      expect(voice.isRingRecording, isFalse);
      expect(voice.recordingsOnRing, 1);
      expect(said.last, contains('on your ring'));
      await voice.stopRingRecording();
      expect(said.last, 'Your ring was not recording.');
      expect(ring.fakeVoice.log, ['stop', 'stop']);
    });

    test('a ring out of reach is not shown as recording', () async {
      await start(ringMic: false, keepsRecordings: true);
      ring.fakeVoice.isRecording = true;
      await voice.loadRecordings();
      expect(voice.isRingRecording, isTrue);
      var redrawn = 0;
      voice.addListener(() => redrawn++);

      ring.connected = false;
      ring.emit({NativeEventType.bluetoothStateChange: BluetoothState.off});
      expect(controller.isConnected, isFalse);
      voice.refresh();
      expect(voice.canReachRecordings, isFalse);
      expect(voice.isRingRecording, isFalse);
      expect(redrawn, greaterThan(0));
      await voice.stopRingRecording();
      expect(said.last, 'Connect your ring first.');
      expect(ring.fakeVoice.log, isEmpty);
    });

    test('copying leaves the recording on the ring', () async {
      await start();
      ring.fakeVoice.onRing = ['a'];
      await voice.copyOldest();
      expect(ring.fakeVoice.onRing, ['a']);
      final note = (await db.allVoiceNotes()).single;
      expect(note.source, kVoiceNoteRing);
      expect(note.ringRecordingId, 'a');
    });
  });

  group('the files', () {
    test('a finished recording the app never noted is found again', () async {
      await spoken('svara-hold-9.wav');
      final part = File(await spoken('svara-ring-3.wav.part'));
      expect(await notes.recover(), 1);
      expect(await notes.recover(), 0);
      final note = (await db.allVoiceNotes()).single;
      expect(note.durationMs, 2000);
      expect(part.existsSync(), isFalse);
    });

    test('a backup carries the sound, and brings it back', () async {
      final added = await notes.add(
        path: await spoken('svara-hold-1.wav'),
        duration: const Duration(seconds: 2),
        recordedAt: DateTime(2026, 12, 20),
        source: kVoiceNoteHold,
      );
      await notes.setTranscript(added.note, 'Remember the seeds');
      final payload = await buildBackupPayload(db: db, settings: const {});
      final collected =
          await collectVoiceNotes(db: db, folder: await notes.folder());
      final unpacked = Directory(p.join(temp.path, 'unpacked'))..createSync();
      final files = {
        for (final MapEntry(:key, :value) in collected.entries)
          key: await value.copy(p.join(unpacked.path, '0')),
      };
      expect(files.keys, ['voice_notes/svara-hold-1.wav']);

      await db.clearRingRecordedData();
      await notes.clearFiles();
      expect(await db.allVoiceNotes(), isEmpty);
      // A note made since, which the backup replaces.
      await notes.add(
        path: await spoken('svara-hold-2.wav'),
        duration: const Duration(seconds: 2),
        recordedAt: DateTime(2026, 12, 21),
        source: kVoiceNoteHold,
      );

      await restoreBackupPayload(db: db, payload: payload);
      await restoreVoiceNotes(files: files, folder: await notes.folder());
      await notes.removeUnknownFiles();
      final note = (await db.allVoiceNotes()).single;
      expect(note.transcript, 'Remember the seeds');
      expect(await (await notes.fileOf(note)).length(), 44 + 64000);
      expect(Directory(await notes.folder()).listSync(), hasLength(1));

      // Not mistaken for a meal photo.
      expect(
        await restoreMealPhotos(
          files: files,
          mealPhotosPath: p.join(temp.path, 'meals'),
        ),
        0,
      );
    });

    test("another ring's backup leaves its voice notes out", () async {
      await notes.add(
        path: await spoken('svara-hold-1.wav'),
        duration: const Duration(seconds: 2),
        recordedAt: DateTime(2026, 12, 20),
        source: kVoiceNoteHold,
      );
      final payload = await buildBackupPayload(db: db, settings: const {});
      final other = VyanaDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      await restoreBackupPayload(
        db: other,
        payload: payload,
        includeRingData: false,
      );
      expect(await other.allVoiceNotes(), isEmpty);
    });
  });
}
