import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyana/main.dart';
import 'package:vyana/src/data/db.dart';
import 'package:vyana/src/services/voice_note_player.dart';
import 'package:vyana/src/services/voice_notes_service.dart';
import 'package:vyana/src/theme/app_theme.dart';

/// A recording from the ring can last half an hour, so getting around in it
/// matters as much as hearing it.
class _Sound implements NoteSound {
  final log = <String>[];
  final places = StreamController<Duration>.broadcast(sync: true);
  final ends = StreamController<void>.broadcast(sync: true);
  Object? fails;

  /// Holds the next order back until it completes.
  Completer<void>? slow;

  Future<void> _do(String order) async {
    log.add(order);
    if (fails case final error?) throw error;
    await slow?.future;
  }

  @override
  Stream<Duration> get positions => places.stream;
  @override
  Stream<void> get finished => ends.stream;
  @override
  Future<void> play(String path, {required Duration from}) =>
      _do('play $path ${from.inSeconds}');
  @override
  Future<void> pause() => _do('pause');
  @override
  Future<void> resume() => _do('resume');
  @override
  Future<void> seek(Duration to) => _do('seek ${to.inSeconds}');
  @override
  Future<void> stop() => _do('stop');
  @override
  Future<void> dispose() async => log.add('dispose');
}

const _long = Duration(minutes: 30);
Duration _s(int seconds) => Duration(seconds: seconds);

void main() {
  late _Sound sound;
  late VoiceNotePlayer player;
  setUp(() {
    sound = _Sound();
    player = VoiceNotePlayer(prepare: () async {}, sound: () => sound);
  });

  Future<void> tap(String id) =>
      player.toggle(id: id, path: id, length: _long);

  group('the player', () {
    tearDown(() => player.dispose());

    test('pausing keeps the place, and goes on from there', () async {
      await tap('a');
      sound.places.add(_s(65));
      await tap('a');
      expect(player.isPlaying, isFalse);
      expect(player.position.value, _s(65));
      // A late report does not move it.
      sound.places.add(_s(66));
      expect(player.position.value, _s(65));
      await tap('a');
      expect(player.isPlaying, isTrue);
      expect(sound.log, ['play a 0', 'pause', 'resume']);
    });

    test('dragging moves the bar at once and the sound once', () async {
      await tap('a');
      player
        ..drag(_s(100))
        ..drag(_s(900));
      sound.places.add(_s(3));
      expect(player.position.value, _s(900));
      expect(sound.log, ['play a 0']);
      await player.seek(_s(1000));
      expect(sound.log.last, 'seek 1000');
      sound.places.add(_s(1001));
      expect(player.position.value, _s(1001));
    });

    test('while the sound still moves, the bar does not jump back', () async {
      await tap('a');
      sound.slow = Completer();
      final moved = player.seek(_s(600));
      await Future<void>.delayed(Duration.zero);
      sound.places.add(_s(2));
      expect(player.position.value, _s(600));
      sound.slow!.complete();
      await moved;
      sound.places.add(_s(601));
      expect(player.position.value, _s(601));
    });

    test('ten seconds back or ahead stays inside the note', () async {
      await tap('a');
      sound.places.add(_s(4));
      await player.skip(_s(-10));
      expect(player.position.value, Duration.zero);
      await player.skip(_s(10));
      await player.skip(_s(10));
      expect(player.position.value, _s(20));
      await player.skip(_long);
      expect(player.position.value, _long);
    });

    test('a paused note can be moved, and plays from the new place', () async {
      await tap('a');
      await tap('a');
      await player.seek(_s(300));
      expect(player.isPlaying, isFalse);
      await tap('a');
      expect(sound.log, ['play a 0', 'pause', 'seek 300', 'resume']);
    });

    test('at the end it is ready to play again from the start', () async {
      await tap('a');
      sound.places.add(_long);
      sound.ends.add(null);
      expect(player.isPlaying, isFalse);
      expect(player.position.value, Duration.zero);
      expect(player.noteId, 'a');
      await tap('a');
      expect(sound.log, ['play a 0', 'play a 0']);
    });

    test('a note that ends while it is being moved does not freeze the bar',
        () async {
      await tap('a');
      sound.slow = Completer();
      final moved = player.skip(_long);
      await Future<void>.delayed(Duration.zero);
      sound.ends.add(null);
      sound.slow!.complete();
      await moved;
      sound.slow = null;
      await tap('a');
      sound.places.add(_s(3));
      expect(player.position.value, _s(3));
    });

    test('nor does another note, started while one is being moved', () async {
      await tap('a');
      sound.slow = Completer();
      final moved = player.seek(_s(300));
      await Future<void>.delayed(Duration.zero);
      final other = tap('b');
      sound.slow!.complete();
      await Future.wait([moved, other]);
      sound.places.add(_s(2));
      expect(player.position.value, _s(2));
    });

    test('another note takes over, and the first keeps its place', () async {
      await tap('a');
      sound.places.add(_s(120));
      await tap('b');
      expect(player.noteId, 'b');
      expect(player.position.value, Duration.zero);
      await tap('a');
      expect(sound.log, ['play a 0', 'play b 0', 'play a 120']);
    });

    test('a pause right after play leaves it silent', () async {
      sound.slow = Completer();
      final started = tap('a');
      await Future<void>.delayed(Duration.zero);
      final paused = tap('a');
      sound.slow!.complete();
      await Future.wait([started, paused]);
      expect(sound.log, ['play a 0', 'pause']);
      expect(player.isPlaying, isFalse);
    });

    test('a note that cannot be played says so and stops', () async {
      sound.fails = StateError('no sound');
      await expectLater(tap('a'), throwsStateError);
      expect(player.isPlaying, isFalse);
      sound.fails = null;
      await tap('a');
      expect(player.isPlaying, isTrue);
    });
  });

  group('on the screen', () {
    late Directory temp;
    late VyanaDatabase db;
    late VoiceNotesService notes;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('vyana_player');
      db = VyanaDatabase(NativeDatabase.memory());
      notes = VoiceNotesService(db, folder: () async => temp.path);
    });
    tearDown(() async {
      await db.close();
      temp.deleteSync(recursive: true);
    });

    VoiceNoteRow note(String id, Duration length) {
      File('${temp.path}/$id.wav').writeAsBytesSync(const [0]);
      return VoiceNoteRow(
        id: id,
        recordedAt: DateTime(2026, 12, 27, 18, 54),
        createdAt: DateTime(2026, 12, 28),
        durationMs: length.inMilliseconds,
        fileName: '$id.wav',
        source: kVoiceNoteRing,
      );
    }

    Future<void> open(WidgetTester tester, List<VoiceNoteRow> rows) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ringVoiceProvider.overrideWith((ref) => _NoVoice()),
          voiceNotesProvider.overrideWith((ref) => Stream.value(rows)),
          voiceNotesServiceProvider.overrideWithValue(notes),
          voiceNotePlayerProvider.overrideWithValue(() => player),
        ],
        child: MaterialApp(
          theme: VyanaTheme.dark(),
          home: const VoiceNotesScreen(),
        ),
      ));
      await tester.pump();
    }

    Future<void> press(WidgetTester tester, Finder what) async {
      await tester.tap(what);
      // Finding the file goes through the disk.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    testWidgets('off the screen, an iPhone pauses the note and Android plays on',
        (tester) async {
      await open(tester, [note('a', _s(1800))]);
      await press(tester, find.bySemanticsLabel('Play'));
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(
        player.isPlaying,
        defaultTargetPlatform == TargetPlatform.android,
      );
      for (final state in const [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpWidget(const SizedBox());
    },
        variant: const TargetPlatformVariant(
            {TargetPlatform.iOS, TargetPlatform.android}));

    testWidgets('a note opens its bar when it plays', (tester) async {
      await open(tester, [
        note('a', const Duration(minutes: 5, seconds: 52)),
        note('b', _s(71)),
      ]);
      expect(find.byType(Slider), findsNothing);
      await press(tester, find.bySemanticsLabel('Play').first);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('5:52'), findsOneWidget);
      expect(find.text('0:00'), findsOneWidget);
      sound.places.add(_s(65));
      await tester.pump();
      expect(find.text('1:05'), findsOneWidget);

      // To the middle, like in a song.
      final bar = tester.getRect(find.byType(Slider));
      await tester.timedDragFrom(
        Offset(bar.left + 9 + (bar.width - 18) * 65 / 352, bar.center.dy + 4),
        Offset((bar.width - 18) * (176 - 65) / 352, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pump();
      expect(sound.log.where((l) => l.startsWith('seek')), hasLength(1));
      expect(player.position.value.inSeconds, closeTo(176, 12));

      final at = player.position.value;
      await tester.tap(find.byTooltip('Ahead 10 seconds'));
      await tester.pump();
      expect(player.position.value, at + _s(10));
      await tester.tap(find.byTooltip('Back 10 seconds'));
      await tester.pump();
      expect(player.position.value, at);

      await press(tester, find.bySemanticsLabel('Pause'));
      expect(player.isPlaying, isFalse);
      expect(find.byType(Slider), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(sound.log.last, 'dispose');
    });
  });

  testWidgets('a note over five minutes says why it has no Transcribe',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    VoiceNoteRow row(String id, int seconds) => VoiceNoteRow(
          id: id,
          recordedAt: DateTime(2026, 12, 27, 18, 54),
          durationMs: seconds * 1000,
          fileName: '$id.wav',
          source: kVoiceNoteRing,
          createdAt: DateTime(2026, 12, 27, 19),
        );
    Future<void> show(VoiceNoteRow note) async {
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(note.id),
        overrides: [
          ringVoiceProvider.overrideWith((ref) => _NoVoice()),
          voiceNotesProvider.overrideWith((ref) => Stream.value([note])),
        ],
        child: MaterialApp(
          theme: VyanaTheme.dark(),
          home: const VoiceNotesScreen(),
        ),
      ));
      await tester.pump();
    }

    await show(row('short', 300));
    expect(find.text('Transcribe'), findsOneWidget);
    expect(find.textContaining('Too long'), findsNothing);

    await show(row('held', 302));
    expect(find.text('Transcribe'), findsOneWidget);

    await show(row('long', 303));
    expect(find.text('Transcribe'), findsNothing);
    expect(
      find.text(
          'Too long to transcribe. Vyana can do up to 5 minutes for now.'),
      findsOneWidget,
    );
    // It still plays, and can still be shared and deleted.
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    expect(find.bySemanticsLabel('Share'), findsOneWidget);
    expect(find.bySemanticsLabel('Delete'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

class _NoVoice extends ChangeNotifier implements RingVoiceController {
  @override
  bool get keepsRecordings => false;
  @override
  bool get usesPhoneMic => true;
  @override
  bool get hasMic => false;
  @override
  Future<void> loadRecordings() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
