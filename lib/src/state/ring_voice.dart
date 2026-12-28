part of '../../main.dart';

/// Something said into the ring, on its way to Nova.
class RingQuestion {
  const RingQuestion({
    required this.noteId,
    required this.text,
    required this.askedAt,
  });

  /// The voice note it was kept as. It goes once Nova has answered, and stays
  /// if anything goes wrong.
  final String noteId;
  final String text;
  final DateTime askedAt;

  /// A question from a while ago is not sent by itself when the phone is
  /// picked up again.
  bool isFresh(DateTime now) =>
      now.difference(askedAt) < const Duration(minutes: 15);
}

/// One line for the person about the ring's mic. [lasting] ones stay until
/// the next.
typedef RingVoiceNotice = ({String text, bool success, bool lasting});

/// Hold to talk, and the recordings a ring keeps, for a ring with a mic.
///
/// Where a hold goes is settled before the button is pressed, because the ring
/// waits only 350 ms for an answer: to Nova if she can hear and answer,
/// otherwise into a voice note. Either way the sound is saved as a note first,
/// so nothing that goes wrong afterwards can lose it.
///
/// Some of these rings say when they are held but send no sound. Then the
/// phone's mic listens for as long as the ring is held, with Vyana open.
class RingVoiceController extends ChangeNotifier {
  RingVoiceController({
    required RingController ring,
    required VoiceNotesService notes,
    required Future<bool> Function() novaIsReady,
    required Future<String> Function(String path) transcribe,
    required HoldRecorder recorder,
    bool Function()? isOnScreen,
    Future<bool> Function()? takeMic,
    Duration patience = const Duration(seconds: 20),
  })  : _ring = ring,
        _recorder = recorder,
        _isOnScreen = isOnScreen ?? _appIsOnScreen,
        _takeMic = takeMic ?? _micIsFree,
        _patience = patience,
        _notes = notes,
        _novaIsReady = novaIsReady,
        _transcribe = transcribe {
    _ring.addListener(refresh);
    refresh();
  }

  final RingController _ring;
  final VoiceNotesService _notes;
  final Future<bool> Function() _novaIsReady;
  final Future<String> Function(String path) _transcribe;

  RingVoice? _voice;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  SvaraVoiceDestination? _armedFor;
  bool _isArming = false;

  /// Something changed while the ring was being asked.
  bool _armAgain = false;
  DateTime? _armFailedAt;

  /// The ring's connection as it was when hold to talk was last set up.
  int? _armedLink;
  Future<void>? _recovery;

  /// Finds what an earlier run left, once, and before anything is written.
  Future<void> _recoverOnce() => _recovery ??= _recover();

  Future<void> _recover() async {
    try {
      await _notes.recover();
    } on Object catch (error) {
      debugPrint('[RingVoice] could not look for old recordings: $error');
    }
  }
  bool _disposed = false;

  RingQuestion? _question;
  int? _onRing;
  bool _isMoving = false;

  final _notices = StreamController<RingVoiceNotice>.broadcast();
  Stream<RingVoiceNotice> get notices => _notices.stream;

  /// Waiting for Nova's chat to take it.
  RingQuestion? get question => _question;

  /// Nova's chat is on screen, and takes questions itself.
  int openChats = 0;

  /// Whether the paired ring sends what it hears while it is held.
  bool get hasMic => _hasVoice && _ring.hasMic;
  bool _hadMic = false;
  bool _couldHold = false;

  /// The kind of ring that may have one. Followed before the ring has said.
  bool get _hasVoice => _ring.pairedRing != null && _ring.repo.voice != null;

  bool get canTalk => _isConnected && _ring.repo.capabilities.holdToTalk;

  /// Whether holding the ring does anything here, by either mic.
  bool get canHold => _hasVoice && _ring.canHoldToTalk;

  /// The ring is held and the phone listens.
  bool get usesPhoneMic => canHold && !_ring.hasMic;

  /// Whether the ring makes recordings by itself and gives them out. It can do
  /// so without sending what it hears during a hold.
  bool get keepsRecordings =>
      _hasVoice && _ring.repo.capabilities.ringRecordings;
  bool _keptRecordings = false;
  bool _couldReach = false;

  /// The ring can be asked for its recordings now.
  bool get canReachRecordings => _isConnected && keepsRecordings;

  /// Recordings on the ring, or null when it has not said.
  int? get recordingsOnRing => _onRing;

  /// The ring was making a recording when it was last asked.
  bool get isRingRecording => _ringRecords;
  bool _ringRecords = false;
  bool get isMovingRecordings => _isMoving;

  bool get _isConnected => _hasVoice && _ring.isConnected && !_ring.ringOnHold;

  void _say(String text, {bool success = true, bool lasting = false}) {
    if (!_disposed) {
      _notices.add((text: text, success: success, lasting: lasting));
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // ── Hold to talk ──────────────────────────────────────────────────────────

  /// Follows the ring's connection and Nova's readiness.
  void refresh() {
    if (_disposed || !_ring.isReady) return;
    if (hasMic != _hadMic ||
        canHold != _couldHold ||
        keepsRecordings != _keptRecordings ||
        canReachRecordings != _couldReach) {
      _hadMic = hasMic;
      _couldHold = canHold;
      _keptRecordings = keepsRecordings;
      _couldReach = canReachRecordings;
      // It may have ended one while it was away.
      if (!_couldReach) _ringRecords = false;
      _changed();
    }
    if (!_hasVoice) {
      _stopListening();
      return;
    }
    if (!_isConnected) {
      _armedFor = null;
      // Its release will never arrive.
      unawaited(_endPhoneHold());
      return;
    }
    _listen(_ring.repo.voice!);
    if (_armedLink != _ring.linkEvents) {
      _armedFor = null;
      _armFailedAt = null;
    }
    if (canTalk) unawaited(_arm());
  }

  void _listen(RingVoice voice) {
    if (identical(voice, _voice)) return;
    _stopListening();
    _voice = voice;
    _subscriptions
      ..add(voice.events.listen(_onEvent))
      ..add(voice.recordingCount.listen((count) {
        _onRing = count;
        _changed();
      }));
    _changed();
  }

  void _stopListening() {
    if (_voice == null) return;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _voice = null;
    _armedFor = null;
    _onRing = null;
    _ringRecords = false;
    _changed();
  }

  Future<void> _arm() async {
    if (_isArming) {
      _armAgain = true;
      return;
    }
    final failedAt = _armFailedAt;
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < const Duration(seconds: 10)) {
      return;
    }
    _isArming = true;
    try {
      // Before the first hold can be accepted, so nothing is being written.
      await _recoverOnce();
      final destination = await _novaIsReady()
          ? SvaraVoiceDestination.assistant
          : SvaraVoiceDestination.voiceNote;
      final voice = _voice;
      if (voice == null || !_isConnected || _armedFor == destination) return;
      // Noted first, so a disconnect while the ring answers clears it again.
      _armedFor = destination;
      _armedLink = _ring.linkEvents;
      await voice.armHoldToTalk(destination, directory: await _notes.folder());
      _armFailedAt = null;
    } on Object catch (error) {
      debugPrint('[RingVoice] could not arm hold to talk: $error');
      _armedFor = null;
      _armFailedAt = DateTime.now();
    } finally {
      _isArming = false;
      if (_armAgain) {
        _armAgain = false;
        refresh();
      }
    }
  }

  /// How long the ring may take to send the rest after a hold ends. The ring
  /// does not always say that nothing is coming.
  final Duration _patience;
  Timer? _waiting;

  /// The hold now under way was taken when the button went down.
  bool _isHeard = false;

  void _onEvent(SvaraVoiceEvent event) {
    if (event.phase != SvaraVoicePhase.audio) {
      debugPrint('RING_VOICE ${event.phase.name} '
          'for=${event.destination?.name} armed=${_armedFor?.name} '
          'session=${event.sessionId.isNotEmpty} error=${event.error?.code}');
    }
    if (usesPhoneMic) {
      if (event.phase == SvaraVoicePhase.pressed) unawaited(_startPhoneHold());
      if (event.phase == SvaraVoicePhase.released) unawaited(_endPhoneHold());
      return;
    }
    switch (event.phase) {
      case SvaraVoicePhase.pressed:
        _waiting?.cancel();
        // Held while nothing could take it.
        _isHeard = _armedFor != null && event.destination != null;
        if (_isHeard) {
          _say('Listening. Let go when you are done.', lasting: true);
        } else if (_armedFor != null && hasMic) {
          _say('Your ring did not turn on its mic. Try again.', success: false);
        }
      case SvaraVoicePhase.released:
        if (!_isHeard) return;
        _isHeard = false;
        _say('Saving what you said…', lasting: true);
        _waiting = Timer(_patience, () {
          debugPrint('RING_VOICE nothing came after the hold');
          _say(
            'Your ring has not sent what you said. If it still arrives, it '
            'goes to your Journal.',
            success: false,
          );
        });
      case SvaraVoicePhase.completed:
        _waiting?.cancel();
        unawaited(_onSaved(event));
      case SvaraVoicePhase.failed:
        _waiting?.cancel();
        _say(
          'That was not saved. Hold the ring a little longer and try again.',
          success: false,
        );
      case SvaraVoicePhase.started:
      case SvaraVoicePhase.audio:
        break;
    }
  }

  // ── Held ring, phone's mic ────────────────────────────────────────────────

  final HoldRecorder _recorder;
  final bool Function() _isOnScreen;
  final Future<bool> Function() _takeMic;

  static bool _appIsOnScreen() =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  static Future<bool> _micIsFree() async => true;

  /// The hold being recorded: the file it goes to, or null if it could not
  /// start.
  Future<({String path, DateTime at})?>? _phoneHold;
  Timer? _phoneLimit;

  /// For a release that never arrives.
  static const _longestPhoneHold = Duration(minutes: 5);

  /// Shorter than this is a press by accident.
  static const _shortestPhoneHold = Duration(milliseconds: 700);

  Future<void> _startPhoneHold() async {
    // A phone lets no app listen from the background, and nobody would see
    // why nothing happened.
    if (_phoneHold != null || !_isOnScreen()) return;
    final hold = _phoneHold = _recordHold();
    if (await hold == null) {
      if (identical(_phoneHold, hold)) _phoneHold = null;
      return;
    }
    if (!identical(_phoneHold, hold)) return;
    _say('Your phone is listening. Let go when you are done.', lasting: true);
    _phoneLimit = Timer(_longestPhoneHold, () => unawaited(_endPhoneHold()));
  }

  Future<({String path, DateTime at})?> _recordHold() async {
    try {
      if (!await _recorder.isAllowed()) {
        // The question covers the screen, so this hold is over either way.
        final allowed = await _recorder.ask();
        _say(
          allowed
              ? 'Ready. Hold your ring and speak.'
              : 'Vyana needs the microphone for this. You can allow it in '
                  'your phone\'s settings.',
          success: allowed,
        );
        return null;
      }
      if (!await _takeMic()) return null;
      await _recoverOnce();
      final at = DateTime.now();
      final path =
          '${await _notes.folder()}/phone-hold-${at.millisecondsSinceEpoch}.wav';
      await _recorder.start('$path.part');
      return (path: path, at: at);
    } on Object catch (error) {
      debugPrint('[RingVoice] the phone could not listen: $error');
      _say('Your phone could not listen just now. Try again.', success: false);
      return null;
    }
  }

  Future<void> _endPhoneHold() async {
    final pending = _phoneHold;
    if (pending == null) return;
    _phoneHold = null;
    _phoneLimit?.cancel();
    final hold = await pending;
    if (hold == null) return;
    final part = File('${hold.path}.part');
    final Duration duration;
    try {
      await _recorder.stop();
      duration = wavDuration(await part.length());
      if (duration < _shortestPhoneHold) {
        await part.delete();
        _say('Hold the ring a little longer, and speak while you hold it.',
            success: false);
        return;
      }
      await part.rename(hold.path);
    } on Object catch (error) {
      debugPrint('[RingVoice] could not finish a phone recording: $error');
      _say('That could not be saved.', success: false);
      return;
    }
    await _keepHold(
      path: hold.path,
      duration: duration,
      recordedAt: hold.at,
      destination: await _novaIsReady()
          ? SvaraVoiceDestination.assistant
          : SvaraVoiceDestination.voiceNote,
    );
  }

  Future<void> _onSaved(SvaraVoiceEvent event) async {
    final file = event.file;
    final voice = _voice;
    if (file == null) return;
    final destination = event.destination ?? SvaraVoiceDestination.voiceNote;
    await _keepHold(
      path: file.path,
      duration: file.duration,
      recordedAt: file.recordedAt,
      destination: destination,
      whenKept: () async {
        try {
          await voice?.handled(destination);
        } on Object catch (error) {
          debugPrint('[RingVoice] the ring was not told: $error');
        }
      },
    );
  }

  Future<void> _keepHold({
    required String path,
    required Duration duration,
    required DateTime recordedAt,
    required SvaraVoiceDestination destination,
    Future<void> Function()? whenKept,
  }) async {
    final VoiceNoteRow note;
    try {
      note = (await _notes.add(
        path: path,
        duration: duration,
        recordedAt: recordedAt,
        source: kVoiceNoteHold,
      ))
          .note;
    } on Object catch (error) {
      debugPrint('[RingVoice] could not keep a voice note: $error');
      _say('That could not be saved.', success: false);
      return;
    } finally {
      await whenKept?.call();
    }
    if (destination == SvaraVoiceDestination.assistant) {
      await _askNova(note);
    } else {
      _say('Voice note saved. It is in your Journal.');
    }
  }

  Future<void> _askNova(VoiceNoteRow note) async {
    try {
      final text =
          (await _transcribe((await _notes.fileOf(note)).path)).trim();
      if (text.isEmpty) throw StateError('No speech was detected.');
      await _notes.setTranscript(note, text);
      if (_disposed) return;
      _question =
          RingQuestion(noteId: note.id, text: text, askedAt: DateTime.now());
      _changed();
    } on Object catch (error) {
      debugPrint('[RingVoice] could not transcribe: $error');
      _say(
        'Nova could not make that out. It is kept as a voice note in your '
        'Journal.',
        success: false,
      );
    }
  }

  /// Hands over the waiting question. Null when there is none, or when it has
  /// waited too long; then it stays a voice note.
  RingQuestion? takeQuestion() {
    final question = _question;
    _question = null;
    return question != null && question.isFresh(DateTime.now())
        ? question
        : null;
  }

  /// Nova has answered: the words are in the chat, and the sound can go.
  Future<void> answered(RingQuestion question) => _notes.delete(question.noteId);

  /// Nova did not answer, so the voice note stays.
  void notAnswered() => _say(
        'Nova did not finish. What you said is kept as a voice note in your '
        'Journal.',
        success: false,
      );

  // ── Recordings on the ring ────────────────────────────────────────────────

  /// Asks the ring how many recordings it keeps and whether it is making one.
  /// It copies nothing and deletes nothing.
  Future<void> loadRecordings() async {
    final voice = _voice;
    if (voice == null ||
        !canReachRecordings ||
        _isMoving ||
        _isCounting ||
        _phoneHold != null ||
        _isHeard) {
      return;
    }
    _isCounting = true;
    try {
      final now = await voice.recordings();
      if (!identical(voice, _voice) || !_isConnected) return;
      if (now.count == _onRing && now.isRecording == _ringRecords) return;
      _onRing = now.count;
      _ringRecords = now.isRecording;
      debugPrint('RING_RECORDINGS count=$_onRing recording=$_ringRecords');
      _changed();
    } on Object catch (error) {
      debugPrint('[RingVoice] could not count recordings: $error');
    } finally {
      _isCounting = false;
    }
  }

  bool _isCounting = false;

  /// Ends the recording the ring is making. The ring keeps it.
  Future<void> stopRingRecording() async {
    final voice = _voice;
    if (voice == null || !canReachRecordings) {
      _say('Connect your ring first.', success: false);
      return;
    }
    try {
      final stopped = await voice.stopRecording();
      debugPrint('RING_RECORDINGS stop=$stopped');
      _say(stopped
          ? 'Stopped. The recording is on your ring.'
          : 'Your ring was not recording.');
    } on Object catch (error) {
      debugPrint('[RingVoice] could not stop the recording: $error');
      _say('Your ring did not stop. Tap it four times instead.',
          success: false);
    }
    await loadRecordings();
  }

  /// Copies the ring's oldest recording and leaves it there. The ring gives
  /// out no other until that one is deleted.
  Future<void> copyOldest() => _bring((voice, directory) async {
        final time = Stopwatch()..start();
        final file = await voice.downloadOldest(directory: directory);
        _logTransfer(file, time);
        final added = await _keep(file);
        _say(
          added.isNew
              ? 'Copied. The recording is still on your ring too.'
              : 'You already have the oldest one. Move it off the ring to '
                  'reach the next.',
        );
      });

  /// Moves every recording here. The ring deletes each one only after its file
  /// is complete on this phone.
  Future<void> moveAll() => _bring((voice, directory) async {
        var moved = 0;
        final seen = <String>{};
        var left = (await voice.recordings()).count;
        while (left > 0 && !_disposed) {
          _onRing = left;
          _changed();
          final time = Stopwatch()..start();
          final file = await voice.downloadOldest(
            directory: directory,
            deleteFromRing: true,
          );
          _logTransfer(file, time);
          await _keep(file);
          moved++;
          final before = left;
          left = (await voice.recordings()).count;
          debugPrint('RING_RECORDINGS left=$left');
          // A ring does not answer when it is told to delete, so its count
          // decides. A count that stays can also be a recording made
          // meanwhile; the same one coming again cannot.
          final isRepeat = !seen.add(file.id);
          if (left >= before && (isRepeat || !file.deletedFromRing)) {
            // The next download would bring the same one again.
            _say(
              'The recording is here, but your ring still has it. Try again '
              'to move the rest.',
              success: false,
            );
            return;
          }
        }
        _onRing = left;
        _say(moved == 0
            ? 'There are no recordings on your ring.'
            : moved == 1 ? '1 recording moved.' : '$moved recordings moved.');
      });

  Future<({VoiceNoteRow note, bool isNew})> _keep(SvaraAudioFile file) =>
      _notes.add(
        path: file.path,
        duration: file.duration,
        recordedAt: file.recordedAt,
        source: kVoiceNoteRing,
        ringRecordingId: file.id,
      );

  /// What a transfer brought, without anything of what was said.
  void _logTransfer(SvaraAudioFile file, Stopwatch time) => debugPrint(
      'RING_RECORDINGS got id=${file.id} seconds=${file.duration.inSeconds} '
      'took=${time.elapsed.inSeconds}s deleted=${file.deletedFromRing}');

  Future<void> _bring(
    Future<void> Function(RingVoice voice, String directory) work,
  ) async {
    final voice = _voice;
    if (voice == null || !_isConnected) {
      _say('Connect your ring first.', success: false);
      return;
    }
    if (_isMoving) return;
    _isMoving = true;
    _changed();
    try {
      // It clears away unfinished files, so not once one is being written.
      await _recoverOnce();
      await work(voice, await _notes.folder());
    } on SvaraException catch (error) {
      debugPrint('RING_RECORDINGS failed code=${error.code} $error');
      if (error.code == 'noRecordingFile') _onRing = 0;
      final message = _transferProblem(error.code);
      if (message != null) _say(message, success: false);
    } on Object catch (error) {
      debugPrint('[RingVoice] transfer failed: $error');
      _say('The recording could not be saved on this phone.', success: false);
    } finally {
      _isMoving = false;
      _changed();
    }
  }

  static String? _transferProblem(String code) => switch (code) {
        'cancelled' => null,
        'noRecordingFile' => 'There are no recordings on your ring.',
        'busy' => 'Your ring is busy. Try again in a moment.',
        'notConnected' ||
        'connectionLost' =>
          'The ring went out of reach. Recordings that were not moved are '
              'still on it.',
        'storageFailed' => 'This phone could not save the recording. It is '
            'still on your ring.',
        _ => 'That did not work. The recording is still on your ring.',
      };

  Future<void> cancelTransfer() async {
    try {
      await _voice?.cancelDownload();
    } on Object catch (error) {
      debugPrint('[RingVoice] could not cancel: $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _waiting?.cancel();
    _phoneLimit?.cancel();
    unawaited(_recorder.dispose());
    _ring.removeListener(refresh);
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_notices.close());
    super.dispose();
  }
}

final ringVoiceProvider = ChangeNotifierProvider<RingVoiceController>((ref) {
  final controller = RingVoiceController(
    ring: ref.watch(ringControllerProvider.notifier),
    notes: ref.watch(voiceNotesServiceProvider),
    novaIsReady: () async {
      final ai = ref.read(aiBackendProvider);
      final manager = ref.read(guideModelManagerProvider);
      return novaCanAnswer(
            backend: ai.backend,
            cloudReady: ai.cloudReady,
            localReady: manager.modelReady,
          ) &&
          // Asked of the file, not of the voice service: that one starts the
          // download as soon as anything looks at it.
          await GuideVoiceService.speechModelInstalled(manager);
    },
    transcribe: (path) =>
        ref.read(guideVoiceServiceProvider).transcribeFile(path),
    recorder: PhoneHoldRecorder(),
    takeMic: () async {
      // Not made just to ask it: that starts a download.
      if (!ref.exists(guideVoiceServiceProvider)) return true;
      final voice = ref.read(guideVoiceServiceProvider);
      if (voice.isRecording) return false;
      if (voice.isSpeaking) await voice.stopSpeaking();
      return true;
    },
  );
  ref
    ..listen(aiBackendProvider, (_, _) => controller.refresh())
    ..listen(guideModelManagerProvider, (_, _) => controller.refresh());
  return controller;
});
