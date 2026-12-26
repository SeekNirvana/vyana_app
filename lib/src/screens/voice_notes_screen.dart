part of '../../main.dart';

/// Voice notes: what was said into the ring, to play, read, share or delete.
Future<void> openVoiceNotes(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => const VoiceNotesScreen()),
  );
}

/// Copies of every voice note in the exports folder, named by when they were
/// spoken, with one text file of the words where there are any.
Future<List<File>> exportVoiceNotes(VoiceNotesService service) async {
  String stamp(DateTime at) => at
      .toIso8601String()
      .substring(0, 19)
      .replaceAll(':', '-')
      .replaceAll('T', ' ');
  final files = <File>[];
  final words = StringBuffer();
  final used = <String>{};
  for (final note in await service.withAudio()) {
    var name = 'vyana-voice ${stamp(note.recordedAt)}';
    if (!used.add(name)) name = '$name ${note.id}';
    final target = await _exportFile('$name.wav');
    files.add(await (await service.fileOf(note)).copy(target.path));
    if (note.transcript case final text?) {
      words.writeln('$name\n$text\n');
    }
  }
  if (words.isNotEmpty) {
    files.add(await (await _exportFile('vyana-voice-notes.txt'))
        .writeAsString('$words'));
  }
  return files;
}

/// The way in from the Journal. Only there for a ring with a mic, or notes
/// from one.
class VoiceNotesCard extends ConsumerWidget {
  const VoiceNotesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final notes = ref.watch(voiceNotesProvider).valueOrNull ?? const [];
    final canHold = ref.watch(ringVoiceProvider.select((v) => v.canHold));
    if (notes.isEmpty && !canHold) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: HairlineCard(
        padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
        onTap: () => openVoiceNotes(context),
        child: Row(
          children: [
            VyanaIcon('mic', size: 17, color: t.mutedInk),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Voice notes',
                style: VyanaType.label.copyWith(color: t.text, fontSize: 15.5),
              ),
            ),
            VyanaIcon('chevR', size: 18, color: t.textMuted),
          ],
        ),
      ),
    );
  }
}

class VoiceNotesScreen extends ConsumerStatefulWidget {
  const VoiceNotesScreen({super.key});

  @override
  ConsumerState<VoiceNotesScreen> createState() => _VoiceNotesScreenState();
}

class _VoiceNotesScreenState extends ConsumerState<VoiceNotesScreen> {
  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  String? _playing;

  /// The note being turned into words, and what is happening to it.
  String? _transcribing;
  String _transcribingLabel = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(ringVoiceProvider).loadRecordings());
    });
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player?.dispose());
    super.dispose();
  }

  void _tell(String message, {bool success = true}) {
    if (!mounted) return;
    showVyanaSnackBar(
      context,
      message: message,
      icon: success ? 'check' : 'alert',
      success: success,
    );
  }

  Future<void> _togglePlay(VoiceNoteRow note) async {
    final wasPlaying = _playing == note.id;
    try {
      await _player?.stop();
      if (mounted) setState(() => _playing = null);
      if (wasPlaying) return;
      final file = await ref.read(voiceNotesServiceProvider).fileOf(note);
      if (!file.existsSync()) {
        _tell('The sound of this note is no longer here.', success: false);
        return;
      }
      await AudioRouteService.instance.preparePlayback();
      if (!mounted) return;
      final player = _player ??= _newPlayer();
      setState(() => _playing = note.id);
      await player.play(DeviceFileSource(file.path));
    } on Object catch (error) {
      debugPrint('[VoiceNotes] could not play: $error');
      if (mounted) setState(() => _playing = null);
      _tell('That could not be played.', success: false);
    }
  }

  AudioPlayer _newPlayer() {
    final player = AudioPlayer();
    _subscriptions.add(player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = null);
    }));
    return player;
  }

  Future<void> _transcribe(VoiceNoteRow note) async {
    if (_transcribing != null) return;
    setState(() {
      _transcribing = note.id;
      _transcribingLabel = 'Transcribing…';
    });
    try {
      final installed = await GuideVoiceService.speechModelInstalled(
        ref.read(guideModelManagerProvider),
      );
      if (!mounted) return;
      if (!installed) {
        final download = await showVyanaConfirmDialog<bool>(
          context: context,
          title: 'Download the speech model?',
          message: 'Vyana turns speech into words on this phone, and needs a '
              'model of about 75 MB for it. Your voice note is saved either '
              'way.',
          confirmLabel: 'Download',
          cancelLabel: 'Not now',
        );
        if (download != true || !mounted) return;
        setState(() => _transcribingLabel = 'Getting the speech model…');
        await ref.read(guideVoiceServiceProvider).installSpeechModel();
        if (!mounted) return;
        setState(() => _transcribingLabel = 'Transcribing…');
      }
      final notes = ref.read(voiceNotesServiceProvider);
      final text = await ref
          .read(guideVoiceServiceProvider)
          .transcribeFile((await notes.fileOf(note)).path);
      await notes.setTranscript(note, text);
    } on Object catch (error) {
      debugPrint('[VoiceNotes] could not transcribe: $error');
      _tell(
        '$error'.contains('No speech')
            ? 'No speech was found in this note.'
            : 'This note could not be transcribed. It is still saved.',
        success: false,
      );
    } finally {
      if (mounted) setState(() => _transcribing = null);
    }
  }

  Future<void> _share(VoiceNoteRow note) async {
    final file = await ref.read(voiceNotesServiceProvider).fileOf(note);
    final result = await const FileExchangeService()
        .offerFile(file: file, subject: 'Vyana voice note');
    if (result == FileOfferResult.unavailable) {
      _tell('This note could not be shared.', success: false);
    }
  }

  Future<void> _delete(VoiceNoteRow note) async {
    final confirmed = await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'Delete this voice note?',
      message: 'The sound and its words are removed from this phone. This '
          'cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    if (_playing == note.id) await _togglePlay(note);
    await ref.read(voiceNotesServiceProvider).delete(note.id);
  }

  Future<void> _moveAll(RingVoiceController voice) async {
    final confirmed = await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'Move the recordings to this phone?',
      message: 'Each one is deleted from the ring once it is saved here. Keep '
          'the ring close until it is done.',
      confirmLabel: 'Move',
    );
    if (confirmed == true) await voice.moveAll();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final notes = ref.watch(voiceNotesProvider).valueOrNull;
    final voice = ref.watch(ringVoiceProvider);
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              VAppBar(
                title: 'Voice notes',
                leading: IconBtn(
                  icon: 'chevL',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 14),
                child: Text(
                  voice.usesPhoneMic
                      ? 'Hold your ring and speak. Your phone listens while '
                          'you hold it, with Vyana open. Nova answers if she '
                          'is set up. Otherwise it is kept here, on this '
                          'phone.'
                      : voice.hasMic
                      ? 'Hold your ring and speak. Nova answers if she is set '
                          'up. Otherwise it is kept here, on this phone.'
                      : 'Kept on this phone.',
                  style:
                      VyanaType.caption.copyWith(color: t.textSec, height: 1.4),
                ),
              ),
              if (voice.keepsRecordings)
                _RingRecordings(
                  voice: voice,
                  onMoveAll: () => unawaited(_moveAll(voice)),
                ),
              if (notes != null && notes.isEmpty)
                const EmptyState(
                  icon: Icons.mic_none_rounded,
                  text: 'No voice notes yet.',
                )
              else
                for (final note in notes ?? const <VoiceNoteRow>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _VoiceNoteCard(
                      note: note,
                      playing: _playing == note.id,
                      progress:
                          _transcribing == note.id ? _transcribingLabel : null,
                      canTranscribe: _transcribing == null,
                      onPlay: () => unawaited(_togglePlay(note)),
                      onTranscribe: () => unawaited(_transcribe(note)),
                      onShare: () => unawaited(_share(note)),
                      onDelete: () => unawaited(_delete(note)),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The recordings the ring made by itself. It says how many there are, and
/// hands over only the oldest.
class _RingRecordings extends StatelessWidget {
  const _RingRecordings({required this.voice, required this.onMoveAll});

  final RingVoiceController voice;
  final VoidCallback onMoveAll;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final count = voice.recordingsOnRing;
    final moving = voice.isMovingRecordings;
    final line = !voice.canTalk
        ? 'Connect your ring to see its recordings.'
        : switch (count) {
            null => 'Asking your ring…',
            0 => 'No recordings on your ring.',
            1 => '1 recording on your ring.',
            _ => '$count recordings on your ring.',
          };
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Panel(
        pad: 14,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                VyanaIcon('ring', size: 18, color: t.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    moving ? 'Copying from your ring…' : line,
                    style: VyanaType.label.copyWith(color: t.text),
                  ),
                ),
              ],
            ),
            if (moving) ...[
              const SizedBox(height: 12),
              Cta(
                label: 'Stop',
                solid: false,
                onTap: () => unawaited(voice.cancelTransfer()),
              ),
            ] else if (voice.canTalk && (count ?? 0) > 0) ...[
              const SizedBox(height: 12),
              Cta(
                label: count == 1 ? 'Move to phone' : 'Move all to phone',
                icon: 'download',
                onTap: onMoveAll,
              ),
              const SizedBox(height: 16),
              Cta(
                label: count == 1 ? 'Copy, keep on ring' : 'Copy the oldest',
                solid: false,
                onTap: () => unawaited(voice.copyOldest()),
              ),
              const SizedBox(height: 8),
              Text(
                'Your ring hands over its oldest recording first, and the '
                'next one only after that is deleted from it.',
                style:
                    VyanaType.caption.copyWith(color: t.textSec, height: 1.4),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VoiceNoteCard extends StatelessWidget {
  const _VoiceNoteCard({
    required this.note,
    required this.playing,
    required this.progress,
    required this.canTranscribe,
    required this.onPlay,
    required this.onTranscribe,
    required this.onShare,
    required this.onDelete,
  });

  final VoiceNoteRow note;
  final bool playing;
  final String? progress;
  final bool canTranscribe;
  final VoidCallback onPlay;
  final VoidCallback onTranscribe;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final at = note.recordedAt;
    final transcript = note.transcript;
    final seconds = (note.durationMs / 1000).round();
    final length = '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Semantics(
                button: true,
                label: playing ? 'Stop' : 'Play',
                child: IconBtn(
                  icon: playing ? 'stop' : 'play',
                  active: playing,
                  onTap: onPlay,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${at.day} ${kShortMonths[at.month - 1]}, '
                      '${_timeLabel(at)}',
                      style: VyanaType.label.copyWith(color: t.text),
                    ),
                    Text(
                      note.source == kVoiceNoteRing
                          ? '$length · recorded on the ring'
                          : length,
                      style: VyanaType.caption.copyWith(color: t.textSec),
                    ),
                  ],
                ),
              ),
              Semantics(
                button: true,
                label: 'Share',
                child: IconBtn(icon: 'download', size: 36, onTap: onShare),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                label: 'Delete',
                child: IconBtn(icon: 'trash', size: 36, onTap: onDelete),
              ),
            ],
          ),
          if (transcript != null && transcript.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 10, 6, 2),
              child: SelectableText(
                transcript,
                style: VyanaType.bodySm.copyWith(color: t.text, height: 1.5),
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: progress == null && canTranscribe
                    ? onTranscribe
                    : null,
                child: Text(
                  progress ?? 'Transcribe',
                  style: VyanaType.label.copyWith(
                    color: progress == null && canTranscribe
                        ? t.green
                        : t.textMuted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
