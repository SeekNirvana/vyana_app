import 'dart:async';
import 'dart:isolate';

/// A voice that holds up the isolate it runs on while it works, which is
/// what [SpeechWorker] is for.
abstract interface class BlockingVoice {
  /// Writes [text], spoken at [speed], to [path] as a WAV and returns how
  /// long it lasts. Null if nothing came out.
  Duration? write(String text, {required double speed, required String path});

  void close();
}

typedef _Job = ({int id, String text, double speed, String path});
typedef _Done = ({int id, Duration? length, String? error});

/// Runs a [BlockingVoice] on an isolate of its own.
///
/// Turning a sentence into speech takes a second or more in one native call.
/// Made on the main isolate, that call stops the screen: a long enough reply
/// had Android offer to close Vyana.
///
/// The voice is opened, used and closed on that one isolate, because its
/// native handle must not be shared. Jobs run one at a time, in order.
class SpeechWorker {
  SpeechWorker._(this._jobs);

  final SendPort _jobs;
  final Map<int, Completer<Duration?>> _waiting = {};
  final Completer<void> _gone = Completer<void>();
  int _nextId = 0;
  bool _open = true;

  bool get isOpen => _open;

  /// Opens a voice on a new isolate. Throws if [open] does.
  ///
  /// [open] is copied there, so it may only hold plain values.
  static Future<SpeechWorker> start(BlockingVoice Function() open) async {
    final started = Completer<SpeechWorker>();
    final inbox = ReceivePort();
    SpeechWorker? worker;
    Object? failure;
    inbox.listen((message) {
      switch (message) {
        case final SendPort jobs:
          started.complete(worker = SpeechWorker._(jobs));
        case final _Done done:
          worker?._finish(done);
        case [final Object error, ...]:
          failure = error;
        case null:
          // The isolate has ended, asked to or not.
          inbox.close();
          worker?._ended(failure);
          if (!started.isCompleted) {
            started.completeError(StateError('$failure'));
          }
      }
    });
    try {
      await Isolate.spawn(
        _run,
        (inbox.sendPort, open),
        onError: inbox.sendPort,
        onExit: inbox.sendPort,
        debugName: 'nova-voice',
      );
    } on Object {
      inbox.close();
      rethrow;
    }
    return started.future;
  }

  /// Writes [text] to [path] without holding up the caller.
  ///
  /// Null if nothing came out, or if [stopped] completed first. A job that
  /// is stopped before its turn is never started; one already running
  /// finishes unheard.
  Future<Duration?> write(
    String text, {
    required double speed,
    required String path,
    Future<void>? stopped,
  }) {
    if (!_open) return Future.error(StateError('The voice has stopped'));
    final id = _nextId++;
    final answer = _waiting[id] = Completer<Duration?>();
    _jobs.send((id: id, text: text, speed: speed, path: path));
    if (stopped != null) {
      unawaited(stopped.then((_) {
        final unheard = _waiting.remove(id);
        if (unheard == null) return;
        if (_open) _jobs.send(id);
        unheard.complete(null);
      }));
    }
    return answer.future;
  }

  /// Frees the voice, after the sentence it is on.
  Future<void> close() async {
    if (_open) {
      _open = false;
      _jobs.send(null);
      _settle((answer) => answer.complete(null));
    }
    await _gone.future.timeout(const Duration(seconds: 10), onTimeout: () {});
  }

  void _finish(_Done done) {
    final answer = _waiting.remove(done.id);
    if (answer == null) return;
    final error = done.error;
    error == null
        ? answer.complete(done.length)
        : answer.completeError(StateError(error));
  }

  void _ended(Object? failure) {
    _open = false;
    _settle(
      (answer) => answer.completeError(
        StateError('The voice has stopped: $failure'),
      ),
    );
    _gone.complete();
  }

  void _settle(void Function(Completer<Duration?> answer) how) {
    final left = _waiting.values.toList();
    _waiting.clear();
    left.forEach(how);
  }

  static const String _turn = 'turn';

  static void _run((SendPort, BlockingVoice Function()) start) {
    final (outbox, open) = start;
    final voice = open();
    final inbox = ReceivePort();
    final queue = <_Job>[];
    var due = false;

    // A turn is a message to itself, so whatever arrived first, such as a
    // stop, is read before the next job starts.
    void takeTurn() {
      if (due || queue.isEmpty) return;
      due = true;
      inbox.sendPort.send(_turn);
    }

    void next() {
      due = false;
      if (queue.isEmpty) return;
      final job = queue.removeAt(0);
      Duration? length;
      String? error;
      try {
        length = voice.write(job.text, speed: job.speed, path: job.path);
      } on Object catch (e) {
        error = '$e';
      }
      outbox.send((id: job.id, length: length, error: error));
      takeTurn();
    }

    inbox.listen((message) {
      switch (message) {
        case final _Job job:
          queue.add(job);
          takeTurn();
        case _turn:
          next();
        case final int id:
          queue.removeWhere((job) => job.id == id);
        case null:
          queue.clear();
          inbox.close();
          voice.close();
      }
    });
    outbox.send(inbox.sendPort);
  }
}
