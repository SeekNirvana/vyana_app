import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyana/src/services/nova_voice_assets.dart';
import 'package:vyana/src/services/nova_voice_service.dart';
import 'package:vyana/src/services/speech_worker.dart';

/// Holds up its isolate the way Kokoro does, and keeps a list of what it was
/// asked to say. "bad" fails, "nothing" makes no sound, and "long" takes long
/// enough to tell a stop from an ending on a busy machine.
class _SlowVoice implements BlockingVoice {
  _SlowVoice(this.log);

  final String log;

  void _note(String line) =>
      File(log).writeAsStringSync('$line\n', mode: FileMode.append);

  @override
  Duration? write(String text, {required double speed, required String path}) {
    _note(text);
    sleep(Duration(milliseconds: text.contains('long') ? 2000 : 400));
    if (text.contains('bad')) throw StateError('no such word');
    if (text.contains('nothing')) return null;
    File(path).writeAsStringSync(text);
    return Duration(milliseconds: 100 * text.length);
  }

  @override
  void close() => _note('closed');
}

BlockingVoice Function() _slow(String log) => () => _SlowVoice(log);

BlockingVoice _broken() => throw StateError('no model');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late String log;
  late SpeechWorker worker;

  List<String> said() =>
      File(log).existsSync() ? File(log).readAsLinesSync() : const [];
  String wav(String name) => p.join(tmp.path, name);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('nova_voice_test');
    log = p.join(tmp.path, 'said.txt');
    worker = await SpeechWorker.start(_slow(log));
  });

  tearDown(() async {
    await worker.close();
    await tmp.delete(recursive: true);
  });

  group('the worker', () {
    test('the screen keeps running while a sentence is made', () async {
      var frames = 0;
      final screen =
          Timer.periodic(const Duration(milliseconds: 16), (_) => frames++);
      final length = await worker.write('Good', speed: 1, path: wav('a.wav'));
      screen.cancel();
      expect(length, const Duration(milliseconds: 400));
      expect(File(wav('a.wav')).readAsStringSync(), 'Good');
      // 400 ms holds 25 frames. Made on this isolate, none would run.
      expect(frames, greaterThan(10));
    });

    test('jobs are done in order', () async {
      await Future.wait([
        for (final text in ['one', 'two', 'three'])
          worker.write(text, speed: 1, path: wav('$text.wav')),
      ]);
      expect(said(), ['one', 'two', 'three']);
    });

    test('a stop is answered at once, and what is behind it never starts',
        () async {
      final stopped = Completer<void>();
      final one =
          worker.write('long', speed: 1, path: wav('a'), stopped: stopped.future);
      final two =
          worker.write('two', speed: 1, path: wav('a'), stopped: stopped.future);
      final three = worker.write('three', speed: 1, path: wav('b'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final clock = Stopwatch()..start();
      stopped.complete();
      expect(await one, isNull);
      expect(await two, isNull);
      expect(clock.elapsedMilliseconds, lessThan(1000));
      expect(await three, isNotNull);
      expect(said(), ['long', 'three']);
    });

    test('one failure is reported and the next sentence still works',
        () async {
      await expectLater(
        worker.write('bad', speed: 1, path: wav('a')),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('no such word'))),
      );
      expect(await worker.write('nothing', speed: 1, path: wav('a')), isNull);
      expect(await worker.write('fine', speed: 1, path: wav('a')), isNotNull);
      expect(worker.isOpen, isTrue);
    });

    test('a voice that cannot open says why', () async {
      await expectLater(
        SpeechWorker.start(_broken),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('no model'))),
      );
    });

    test('closing answers what was waiting and frees the voice', () async {
      final one = worker.write('one', speed: 1, path: wav('a'));
      final two = worker.write('two', speed: 1, path: wav('a'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await worker.close();
      expect(await one, isNull);
      expect(await two, isNull);
      expect(worker.isOpen, isFalse);
      expect(said(), ['one', 'closed']);
      await expectLater(
        worker.write('three', speed: 1, path: wav('a')),
        throwsStateError,
      );
    });
  });

  group('Nova', () {
    const player = MethodChannel('xyz.luan/audioplayers');
    const global = MethodChannel('xyz.luan/audioplayers.global');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Directory storage;
    late NovaVoiceService nova;
    late List<String> played;
    late MockStreamHandlerEventSink events;

    // Kept for the whole group: the app finds its storage once.
    setUpAll(() async {
      storage = await Directory.systemTemp.createTemp('nova_voice_storage');
      SharedPreferences.setMockInitialValues({});
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => storage.path,
      );
      await Directory(await novaVoiceDirectory()).create(recursive: true);
    });

    tearDownAll(() => storage.delete(recursive: true));

    setUp(() {
      played = [];
      messenger
        ..setMockMethodCallHandler(global, (_) async => null)
        ..setMockMethodCallHandler(player, (call) async {
          final args = call.arguments as Map;
          if (call.method == 'create') {
            messenger.setMockStreamHandler(
              EventChannel('xyz.luan/audioplayers/events/${args['playerId']}'),
              MockStreamHandler.inline(onListen: (_, sink) => events = sink),
            );
          }
          if (call.method == 'setSourceUrl') {
            final file = File(args['url'] as String);
            played.add(file.existsSync() ? file.readAsStringSync() : 'missing');
            events.success({'event': 'audio.onPrepared', 'value': true});
          }
          return null;
        });
      nova = NovaVoiceService.withWorker(worker);
    });

    void finishPlaying() => events.success({'event': 'audio.onComplete'});

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(done(), isTrue);
    }

    test('a reply is made, then heard, then done', () async {
      var over = false;
      unawaited(nova.speak('You slept well.').then((_) => over = true));
      await until(() => played.isNotEmpty);
      expect(played, ['You slept well.']);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(over, isFalse);
      finishPlaying();
      await until(() => over);
    });

    test('stopped while it is being made, it is never heard', () async {
      final reply = nova.speak('You slept long.');
      await until(() => said().isNotEmpty);
      final clock = Stopwatch()..start();
      await nova.stop();
      await reply;
      expect(clock.elapsedMilliseconds, lessThan(1000));
      await worker.write('after it', speed: 1, path: wav('a'));
      expect(played, isEmpty);
    });

    test('a newer thing to say takes over from the one being made', () async {
      final first = nova.speak('First.');
      await until(() => said().isNotEmpty);
      final second = nova.speak('Second.');
      await first;
      await until(() => played.isNotEmpty);
      expect(played, ['Second.']);
      finishPlaying();
      await second;
    });

    group('with the next sentence known', () {
      test('it is made while this one plays, and not made again',
          () async {
        final one = nova.speak('One.', next: 'Two.');
        await until(() => played.isNotEmpty);
        await until(() => said().length == 2);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(played, ['One.']);
        finishPlaying();
        await one;

        // Already there, so nothing is made before it is heard.
        final two = nova.speak('Two.', next: 'Three.');
        await until(() => played.length == 2);
        expect(played, ['One.', 'Two.']);
        // Its own file is not touched while the third is made.
        await until(() => said().length == 3);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        finishPlaying();
        await two;

        final three = nova.speak('Three.');
        await until(() => played.length == 3);
        expect(played, ['One.', 'Two.', 'Three.']);
        expect(said(), ['One.', 'Two.', 'Three.']);
        finishPlaying();
        await three;
      });

      test('a stop drops both', () async {
        final one = nova.speak('One.', next: 'Two.');
        await until(() => said().isNotEmpty);
        await nova.stop();
        await one;
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(said(), ['One.']);
        expect(played, isEmpty);
      });

      test('stopped while waiting for it, it is never heard', () async {
        final one = nova.speak('One.', next: 'Two.');
        await until(() => played.isNotEmpty);
        finishPlaying();
        await one;
        final two = nova.speak('Two.');
        await nova.stop();
        await two;
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(played, ['One.']);
      });

      test('something else can be said instead', () async {
        final one = nova.speak('One.', next: 'Two.');
        await until(() => played.isNotEmpty);
        finishPlaying();
        await one;
        final other = nova.speak('Hold.');
        await until(() => played.length == 2);
        expect(played, ['One.', 'Hold.']);
        finishPlaying();
        await other;
      });

      test('if it fails, this one is still heard', () async {
        final one = nova.speak('One.', next: 'A bad one.');
        await until(() => said().length == 2);
        await until(() => played.isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(nova.lastError, isNull);
        finishPlaying();
        await one;
        await expectLater(nova.speak('A bad one.'), throwsStateError);
        expect(nova.lastError, contains('no such word'));
      });
    });

    test('a prepared cue is made once and plays without being made again',
        () async {
      await Future.wait([nova.prepare('Hold'), nova.prepare('Hold')]);
      expect(said(), ['Hold']);
      expect(nova.isPrepared('Hold'), isTrue);
      final cue = nova.speak('Hold');
      await until(() => played.isNotEmpty);
      expect(played, ['Hold']);
      expect(said(), ['Hold']);
      finishPlaying();
      await cue;
    });

    test('a sentence she cannot say is an error, with the reason', () async {
      await expectLater(nova.speak('A bad one.'), throwsStateError);
      expect(nova.lastError, contains('no such word'));
      expect(played, isEmpty);
    });

    test('removing the voice ends it', () async {
      expect(nova.isReady, isTrue);
      await nova.dispose();
      expect(nova.isReady, isFalse);
      expect(said(), ['closed']);
      await expectLater(nova.speak('Hello.'), throwsStateError);
    });
  });

  test('speech is only ever made on the worker', () {
    final source =
        File('lib/src/services/nova_voice_service.dart').readAsStringSync();
    final voice = source.indexOf('class _KokoroVoice implements BlockingVoice');
    expect(voice, greaterThan(0));
    for (final native in ['sherpa.OfflineTts(', '.generate(', 'writeWave(']) {
      expect(source.indexOf(native), greaterThan(voice), reason: native);
    }
  });

  test('replies are read a sentence at a time on every phone', () {
    final source =
        File('lib/src/screens/guides_screen.dart').readAsStringSync();
    expect(source, isNot(contains('voice.speak(')));
    expect('_readAloud(voice, reply)'.allMatches(source), hasLength(2));
    final queue =
        File('lib/src/services/guide_voice_service.dart').readAsStringSync();
    expect(queue, contains('next: _speakQueue.isEmpty'));
  });
}
