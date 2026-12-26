import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'nova_voice_assets.dart';
import 'speech_worker.dart';
import 'spoken_text.dart';

/// Something Nova is about to say, being written to [path].
typedef _Speech = ({
  String key,
  String path,
  Completer<void> dropped,
  Future<Duration?> length,
});

/// Nova's own voice, generated on the phone — and the only voice she has.
///
/// Nova used to speak through the phone's system text-to-speech
/// (`flutter_tts`), which is built for screen reading and sounds flat. That
/// fallback is gone: it was only ever as good as the engine the phone
/// happened to have, and on a phone without Google services — which the
/// dApp Store build cannot assume — it was the screen-reader voice nobody
/// wants guidance in. She speaks with Kokoro, run locally through
/// sherpa-onnx, or she does not speak.
///
/// Three rules hold without exception:
///
/// * **Never a cloud voice.** Every reply would leave the phone, which breaks
///   "This conversation never leaves your phone". Nothing in this file opens
///   a socket; the only network access is the pinned, checksummed download in
///   [nova_voice_assets.dart], which happens once, when the user asks for it.
/// * **Verified before first load.** The model is re-checked against its
///   pinned SHA-256 before it is ever handed to sherpa-onnx.
/// * **Silence, not a worse voice.** If the voice is missing, still
///   downloading or fails its check, [isReady] stays false, the reply stays
///   on screen, and the UI says what is missing.
///
/// Loading the voice and generating speech both happen on a [SpeechWorker],
/// so the screen keeps answering. This class only plays what comes back.
///
/// Listening (Whisper, on device) is untouched.
class NovaVoiceService {
  NovaVoiceService._();

  @visibleForTesting
  NovaVoiceService.withWorker(SpeechWorker worker) : _worker = worker;

  static final NovaVoiceService instance = NovaVoiceService._();

  SpeechWorker? _worker;
  final AudioPlayer _player = AudioPlayer();
  Future<void>? _loading;
  String? _lastError;

  /// Set when the pinned files failed to verify, so the UI can say why Nova
  /// has gone quiet rather than leaving the reply unexplained.
  String? get lastError => _lastError;

  bool get isReady => _worker?.isOpen ?? false;

  /// Loads Kokoro if its files are present and verified. Safe to call often;
  /// the work happens once. Returns false when the voice is not available,
  /// which is the signal to use a system voice instead.
  Future<bool> ensureLoaded() async {
    if (isReady) return true;
    if (!novaVoiceConfigured) return false;
    _loading ??= _load();
    await _loading;
    _loading = null;
    return isReady;
  }

  Future<void> _load() async {
    try {
      // Verified again here, not just after download: a file can be corrupted
      // on disk between the two, and the whole point of pinning is that
      // nothing unchecked is ever executed by the runtime.
      if (!await novaVoiceIsReady()) {
        _lastError = 'Nova\'s voice files are missing or did not verify.';
        return;
      }

      _worker = await SpeechWorker.start(_kokoroIn(await novaVoiceDirectory()));
      _lastError = null;
    } on Object catch (error, stack) {
      debugPrint('[NovaVoice] load failed: $error\n$stack');
      _lastError = 'Nova\'s voice could not start: $error';
      _worker = null;
    }
  }

  /// Its own function, so that what is sent to the worker holds [dir] and
  /// nothing else.
  static BlockingVoice Function() _kokoroIn(String dir) =>
      () => _KokoroVoice(dir);

  /// Which of the pack's 11 English voices Nova uses.
  static const int kDefaultSpeakerId = 0;

  /// Cue audio prepared in advance, by [cueKey] (item 130).
  final Map<String, ({String path, Duration length})> _prepared = {};

  /// Phrases being prepared now, so asking twice does not make them twice.
  final Map<String, Future<void>> _preparing = {};

  /// What is being spoken, from the moment it is asked for: completed when
  /// it ends, or is stopped. Waiting on onPlayerComplete alone hung forever
  /// after a stop(), which never fires it.
  Completer<void>? _speaking;

  /// What comes after it, made while it plays.
  _Speech? _next;

  /// Which of two files the last speech went to: one plays while the other
  /// is written.
  bool _secondFile = false;

  /// The key a prepared phrase is kept under: the words as spoken, the
  /// rate, and the voice pack, so a new voice never plays an old file.
  static String cueKey(String text, double rate) =>
      '$kNovaVoiceVersion|$kDefaultSpeakerId|${rate.toStringAsFixed(2)}|'
      '${speakableText(text)}';

  /// Whether [text] at [rate] is ready to play without generating.
  bool isPrepared(String text, {double rate = 1.0}) =>
      _prepared.containsKey(cueKey(text, rate));

  /// Item 130: generates [text] once and keeps it as a file, so playing it
  /// later starts at once instead of 1–2 s after it was asked for.
  ///
  /// Kept on disk by a hash of [cueKey], so the next session (and the next
  /// launch) finds it without generating again.
  Future<void> prepare(String text, {double rate = 1.0}) {
    final key = cueKey(text, rate);
    if (_prepared.containsKey(key)) return Future<void>.value();
    return _preparing[key] ??= _prepare(key, speakableText(text), rate)
        .whenComplete(() {
      // In braces: handed back, it would be waited for, and it is this.
      _preparing.remove(key);
    });
  }

  Future<void> _prepare(String key, String normalized, double rate) async {
    final worker = _worker;
    if (worker == null || normalized.isEmpty) return;

    final dir = Directory(p.join(await novaVoiceDirectory(), 'cues'));
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, '${_stableHash(key)}.wav'));
    if (await file.exists() && await file.length() > 44) {
      _prepared[key] = (path: file.path, length: _wavLength(file));
      return;
    }
    try {
      final length =
          await worker.write(normalized, speed: rate, path: file.path);
      if (length != null) _prepared[key] = (path: file.path, length: length);
    } on Object catch (error) {
      debugPrint('[NovaVoice] could not prepare "$normalized": $error');
    }
  }

  /// Speaks [text] and completes when playback finishes, or as soon as it is
  /// stopped.
  ///
  /// Throws if the voice is not loaded — callers check [isReady] first.
  ///
  /// Item 130: a phrase prepared with [prepare] plays straight away.
  /// Anything else is generated first, all of it before any is heard, so a
  /// long reply is best spoken a sentence at a time. A sentence can take as
  /// long to make as to say: given [next], that one is made while this one
  /// plays, and speaking it then starts at once.
  Future<void> speak(String text, {double rate = 1.0, String? next}) async {
    final worker = _worker;
    if (worker == null) throw StateError('Nova voice is not loaded');
    // The one place text becomes speech, so the one place numbers become
    // words. Kokoro's lexicon has no entry for any digit and skips what it
    // cannot find, which turned "Halfway. 5 minutes." into "Halfway.
    // minutes." — see spoken_text.dart.
    final normalized = speakableText(text);
    if (normalized.isEmpty) return;

    // Set before anything is waited for, so a stop, or the next thing to
    // say, reaches this one while it is still being generated.
    final key = cueKey(text, rate);
    final ahead = _next?.key == key ? _next : null;
    if (ahead != null) _next = null;
    final stopping = stop();
    final speaking = _speaking = Completer<void>();
    if (ahead != null) _dropWith(speaking, ahead);
    try {
      await stopping;

      final ready = _prepared[key];
      if (ready != null && File(ready.path).existsSync()) {
        await _play(ready.path, ready.length, speaking);
        return;
      }

      final dir = await novaVoiceDirectory();
      if (speaking.isCompleted) return;
      final speech = ahead ?? _make(worker, dir, text, rate);
      if (ahead == null) _dropWith(speaking, speech);
      if (next != null && speakableText(next).isNotEmpty) {
        _next = _make(worker, dir, next, rate);
      }

      final Duration? length;
      try {
        length = await speech.length;
      } on Object catch (error) {
        debugPrint('[NovaVoice] generate failed: $error');
        _lastError = 'Nova could not speak that: $error';
        rethrow;
      }
      if (length != null) await _play(speech.path, length, speaking);
    } finally {
      if (identical(_speaking, speaking)) _speaking = null;
    }
  }

  _Speech _make(SpeechWorker worker, String dir, String text, double rate) {
    _secondFile = !_secondFile;
    final path = p.join(dir, _secondFile ? 'reply-2.wav' : 'reply.wav');
    final dropped = Completer<void>();
    final length = worker.write(
      speakableText(text),
      speed: rate,
      path: path,
      stopped: dropped.future,
    );
    // If it fails, whoever waits for it is told, when its turn comes.
    length.ignore();
    return (
      key: cueKey(text, rate),
      path: path,
      dropped: dropped,
      length: length,
    );
  }

  void _dropWith(Completer<void> speaking, _Speech speech) =>
      unawaited(speaking.future.then((_) => speech.dropped.complete()));

  Future<void> _play(
    String path,
    Duration length,
    Completer<void> speaking,
  ) async {
    if (speaking.isCompleted) return;
    final sub = _player.onPlayerComplete.listen((_) {
      if (!speaking.isCompleted) speaking.complete();
    });
    try {
      await _player.play(DeviceFileSource(path));
      // Stopped while the file was being opened: play() starts it all the
      // same, unless something newer has the player.
      if (speaking.isCompleted && identical(_speaking, speaking)) {
        await _player.stop();
      }
      // A ceiling, in case the player never reports the end.
      await speaking.future.timeout(
        length + const Duration(seconds: 2),
        onTimeout: () {},
      );
    } finally {
      await sub.cancel();
    }
  }

  Future<void> stop() async {
    final speaking = _speaking;
    if (speaking != null && !speaking.isCompleted) speaking.complete();
    _next?.dropped.complete();
    _next = null;
    try {
      await _player.stop();
    } on Object {
      // Nothing playing is not an error.
    }
  }

  /// FNV-1a, so a cue's file name is the same on every launch (String
  /// hashCode is not guaranteed to be).
  static String _stableHash(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// Length of a 16-bit mono WAV from its size; a ceiling for [_play].
  static Duration _wavLength(File file) {
    try {
      final bytes = file.lengthSync() - 44;
      final header = file.openSync()..setPositionSync(24);
      final rateBytes = header.readSync(4);
      header.closeSync();
      final sampleRate = rateBytes[0] |
          (rateBytes[1] << 8) |
          (rateBytes[2] << 16) |
          (rateBytes[3] << 24);
      if (sampleRate <= 0) return const Duration(seconds: 5);
      // sherpa writes 16-bit mono.
      return Duration(
        microseconds: (bytes / 2 / sampleRate * 1e6).round(),
      );
    } on Object {
      return const Duration(seconds: 5);
    }
  }

  /// Frees the voice. Called when it is deleted or replaced.
  Future<void> dispose() async {
    final worker = _worker;
    _worker = null;
    _prepared.clear();
    await stop();
    await worker?.close();
  }
}

/// Kokoro, through sherpa-onnx. Made and used on the worker's isolate only.
class _KokoroVoice implements BlockingVoice {
  _KokoroVoice(String dir) : _tts = _open(dir);

  final sherpa.OfflineTts _tts;

  /// On a phone with four fast cores, four threads made a sentence in the
  /// time it takes to say it, and two needed 1.4 times that; five were slower
  /// than four. Not measured on iPhone, which stays at two.
  static int get _threads =>
      Platform.isAndroid ? (Platform.numberOfProcessors ~/ 2).clamp(2, 4) : 2;

  static sherpa.OfflineTts _open(String dir) {
    // Bindings belong to the isolate that asks for them.
    sherpa.initBindings();
    return sherpa.OfflineTts(
      sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          kokoro: sherpa.OfflineTtsKokoroModelConfig(
            model: p.join(dir, kNovaVoiceModelFile),
            voices: p.join(dir, kNovaVoiceVoicesFile),
            tokens: p.join(dir, kNovaVoiceTokensFile),
            // Not `dataDir`. sherpa-onnx 2.0.1 tokenises Kokoro through the
            // lexicon only: with an espeak directory and no lexicon every
            // sentence fails with "No lexicon available" and generate()
            // hands back an empty waveform — silence that looks like a
            // working voice. See nova_voice_assets.dart.
            lexicon: p.join(dir, kNovaVoiceLexiconFile),
          ),
          numThreads: _threads,
          debug: false,
        ),
        maxNumSentences: 1,
      ),
    );
  }

  @override
  Duration? write(String text, {required double speed, required String path}) {
    final audio = _tts.generate(
      text: text,
      sid: NovaVoiceService.kDefaultSpeakerId,
      speed: speed,
    );
    if (audio.samples.isEmpty) return null;
    // Renamed into place, so a file being looked for is never half written.
    final part = '$path.part';
    if (!sherpa.writeWave(
      filename: part,
      samples: audio.samples,
      sampleRate: audio.sampleRate,
    )) {
      throw FileSystemException('Could not write the audio', part);
    }
    File(part).renameSync(path);
    return Duration(
      microseconds: (audio.samples.length / audio.sampleRate * 1e6).round(),
    );
  }

  @override
  void close() => _tts.free();
}
