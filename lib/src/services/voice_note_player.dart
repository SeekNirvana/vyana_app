import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// What plays the sound of a note.
abstract class NoteSound {
  /// Where it is, while it plays.
  Stream<Duration> get positions;
  Stream<void> get finished;
  Future<void> play(String path, {required Duration from});
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration to);
  Future<void> stop();
  Future<void> dispose();
}

class PhoneNoteSound implements NoteSound {
  PhoneNoteSound() {
    // By default it says so with every frame drawn.
    _player.positionUpdater = TimerPositionUpdater(
      interval: const Duration(milliseconds: 200),
      getPosition: _player.getCurrentPosition,
    );
  }

  final _player = AudioPlayer();

  @override
  Stream<Duration> get positions => _player.onPositionChanged;
  @override
  Stream<void> get finished => _player.onPlayerComplete;
  @override
  Future<void> play(String path, {required Duration from}) => _player.play(
        DeviceFileSource(path),
        position: from == Duration.zero ? null : from,
      );
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> resume() => _player.resume();
  @override
  Future<void> seek(Duration to) =>
      _player.seek(to).timeout(const Duration(seconds: 3));
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> dispose() => _player.dispose();
}

/// Plays one voice note at a time, and gets around in it like in a song.
class VoiceNotePlayer extends ChangeNotifier {
  VoiceNotePlayer({
    required this._prepare,
    NoteSound Function()? sound,
  }) : _newSound = sound ?? PhoneNoteSound.new;

  /// Gets the phone ready to play, before each start.
  final Future<void> Function() _prepare;

  /// Made with the first note played, not before.
  final NoteSound Function() _newSound;
  NoteSound? _sound;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  String? _id;
  String _path = '';
  Duration _length = Duration.zero;
  bool _isPlaying = false;

  /// The sound has the note open, so it can go on from where it is.
  bool _isOpen = false;
  bool _isMoving = false;
  bool _disposed = false;

  /// Where each note was left.
  final Map<String, Duration> _places = {};
  final _position = ValueNotifier<Duration>(Duration.zero);

  /// The note that was started last, playing or paused.
  String? get noteId => _id;
  bool get isPlaying => _isPlaying;
  Duration get length => _length;
  ValueListenable<Duration> get position => _position;

  /// Orders to the sound go one after the other, however fast they are given.
  Future<void> _last = Future.value();
  Future<void> _next(Future<void> Function() order) {
    final result = _last.then((_) => order());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  NoteSound _open() {
    if (_sound case final sound?) return sound;
    final sound = _sound = _newSound();
    _subscriptions
      ..add(sound.positions.listen((at) {
        if (_isPlaying && _isOpen && !_isMoving) _set(at);
      }))
      ..add(sound.finished.listen((_) {
        if (!_isOpen) return;
        _isOpen = false;
        _isPlaying = false;
        _isMoving = false;
        _set(Duration.zero);
        _changed();
      }));
    return sound;
  }

  void _set(Duration at) {
    if (_disposed) return;
    final place = at < Duration.zero
        ? Duration.zero
        : at > _length
            ? _length
            : at;
    _position.value = place;
    if (_id case final id?) _places[id] = place;
  }

  /// Starts a note where it was left, or pauses the one that plays.
  Future<void> toggle({
    required String id,
    required String path,
    required Duration length,
  }) {
    if (_id == id) return _isPlaying ? pause() : _start();
    _isOpen = false;
    _isMoving = false;
    _id = id;
    _path = path;
    _length = length;
    _set(_places[id] ?? Duration.zero);
    return _start();
  }

  Future<void> _start() {
    // At its end there is nothing left to hear.
    if (_position.value >= _length) _set(Duration.zero);
    _isPlaying = true;
    _changed();
    final id = _id;
    return _next(() async {
      if (_disposed || !_isPlaying || _id != id) return;
      try {
        await _prepare();
        if (_disposed || !_isPlaying || _id != id) return;
        if (_isOpen) {
          await _sound!.resume();
        } else {
          await _open().play(_path, from: _position.value);
          _isOpen = _id == id;
        }
      } on Object {
        if (_id == id) {
          _isOpen = false;
          _isPlaying = false;
          _changed();
        }
        rethrow;
      }
    });
  }

  Future<void> pause() {
    _isPlaying = false;
    _changed();
    return _next(() async {
      if (!_isPlaying) await _sound?.pause();
    });
  }

  /// Follows a finger on the bar. Nothing is heard of it until [seek].
  void drag(Duration to) {
    _isMoving = true;
    _set(to);
  }

  Future<void> seek(Duration to) {
    _isMoving = true;
    _set(to);
    final target = _position.value;
    final id = _id;
    return _next(() async {
      try {
        // One that is not open starts from the new place anyway.
        if (_isOpen && _id == id) await _sound!.seek(target);
      } on Object catch (error) {
        debugPrint('[VoiceNotes] could not move: $error');
      } finally {
        if (_position.value == target) _isMoving = false;
      }
    });
  }

  Future<void> skip(Duration by) => seek(_position.value + by);

  /// Puts the note away, for example before it is deleted.
  Future<void> stop() {
    final id = _id;
    _id = null;
    _isPlaying = false;
    _isOpen = false;
    _isMoving = false;
    if (id != null) _places.remove(id);
    _position.value = Duration.zero;
    _changed();
    return _next(() async => _sound?.stop());
  }

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_sound?.dispose());
    _position.dispose();
    super.dispose();
  }
}
