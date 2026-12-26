part of '../../main.dart';

/// Guides — on-device LLM chat. Persona replies are generated fully on-device by
/// [GuideRuntimeService] (flutter_gemma / Gemma E2B). Chat is gated until the
/// shared model bundle is downloaded; voice prompts use the offline Vani Voice
/// speech model. Switch among installed personas; "+" opens the library.
/// Nova's chat as a pushed route — Guides is no longer a tab; the Nova pill
/// above every tab's nav opens this.
class GuideChatScreen extends StatelessWidget {
  const GuideChatScreen({super.key, this.question});

  /// Typed into the box, not sent: the person can edit it first.
  final String? question;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: GuidesScreen(pushed: true, question: question),
        ),
      ),
    );
  }
}

class GuidesScreen extends ConsumerStatefulWidget {
  const GuidesScreen({super.key, this.pushed = false, this.question});

  /// When pushed (rather than hosted as a tab) the app bar leads with back.
  final bool pushed;

  /// Starts in the message box, e.g. from a chart's "Ask Nova".
  final String? question;

  @override
  ConsumerState<GuidesScreen> createState() => _GuidesScreenState();
}

class _GuidesScreenState extends ConsumerState<GuidesScreen> {
  late final _input = TextEditingController(text: widget.question);
  final _scroll = ScrollController();
  bool _sending = false;
  late final RingVoiceController _ringVoice = ref.read(ringVoiceProvider);

  @override
  void initState() {
    super.initState();
    _ringVoice
      ..openChats += 1
      ..addListener(_answerRing);
    WidgetsBinding.instance.addPostFrameCallback((_) => _answerRing());
  }

  @override
  void dispose() {
    _ringVoice
      ..openChats -= 1
      ..removeListener(_answerRing);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Sends what was said into the ring. One at a time, and after whatever is
  /// being answered now.
  void _answerRing() {
    if (!mounted || _sending || _ringVoice.question == null) return;
    final question = _ringVoice.takeQuestion();
    if (question == null) return;
    unawaited(() async {
      final guide =
          guideById(ref.read(activeGuideIdProvider)) ?? kActiveGuides.first;
      _ensureConversation(guide);
      final done = await _send(guide, text: question.text, spoken: true);
      if (done) {
        await _ringVoice.answered(question);
      } else {
        _ringVoice.notAnswered();
      }
      _answerRing();
    }());
  }

  /// The conversation outlives this screen now, so coming back shows what
  /// was said rather than a greeting the model had already forgotten about.
  /// Idempotent: called from every build.
  void _ensureConversation(GuidePersona guide) {
    ref.read(chatHistoryProvider).resume(
          personaId: guide.id,
          starter: guideDefinitionFor(guide).starterMessage,
        );
  }

  /// True once Nova has answered in full.
  Future<bool> _send(
    GuidePersona guide, {
    String? text,
    bool spoken = false,
  }) async {
    final prompt = (text ?? _input.text).trim();
    if (prompt.isEmpty || _sending) return false;

    final backend = ref.read(aiBackendProvider);
    final onCloud = backend.backend == AiBackend.cloud && backend.cloudReady;

    // Item 69: before the first message to a server, say what goes to it.
    // Asked here rather than when the endpoint is saved, because saving is
    // a connection test with nothing personal in it; this is the moment
    // someone's vitals are about to travel. Declining leaves the typed
    // message in the box, so the answer to "no" is not also losing what
    // you wrote.
    if (onCloud && !await _confirmEndpointSend(backend)) return false;
    if (!mounted) return false;

    setState(() {
      _input.clear();
      _sending = true;
    });

    // The user bubble and the empty one the reply streams into. Written to
    // the vault as it goes, so closing the app mid-answer loses the answer
    // rather than the question.
    ref.read(chatHistoryProvider).noteInput(spoken: spoken);
    final replyIndex = await ref.read(chatHistoryProvider).addUserTurn(
      personaId: guide.id,
      text: prompt,
      backend: onCloud ? 'cloud' : 'device',
      modelLabel: onCloud
          ? backend.endpoint.model
          : ref.read(onDeviceModelProvider).label,
    );
    _scrollToEnd();
    return _reply(guide, prompt, replyIndex);
  }

  /// Item 123: Try again on a reply that was cut off. Streams into the same
  /// bubble; the question is not asked twice.
  Future<void> _retry(GuidePersona guide, int replyIndex) async {
    if (_sending) return;
    final prompt = ref.read(chatHistoryProvider).resetReply(replyIndex);
    if (prompt == null) return;
    setState(() => _sending = true);
    _scrollToEnd();
    await _reply(guide, prompt, replyIndex);
  }

  /// Streams Nova's answer to [prompt] into the bubble at [replyIndex]. True
  /// if all of it arrived.
  Future<bool> _reply(GuidePersona guide, String prompt, int replyIndex) async {
    // Item 51: the model used to be sent the typed text and nothing else, so
    // it could not answer a question about the user's own data — and there
    // was never a privacy reason for it, since model and data are both on
    // this phone. The block is appended after the user's words; the user
    // never sees or types it, and the bubble below still shows `prompt`.
    // Item 70: handed over separately rather than joined here. Whether the
    // DATA block still needs sending depends on what the live session has
    // already been given, and the runtime is the only thing that knows
    // that — it used to go with every message, which pushed the question
    // out of the window by the third turn on Android.
    final lookup = novaLookupBlockFor(ref, prompt);
    final novaData = await novaDataBlockFor(ref);

    final kind = guideKindForPersona(guide);
    final runtime = ref.read(guideRuntimeServiceProvider);
    final manager = ref.read(guideModelManagerProvider);
    final voice = ref.read(guideVoiceServiceProvider);
    final history = ref.read(chatHistoryProvider);
    // Item 128: typed gets text, spoken gets spoken, unless the speaker
    // icon says otherwise. Read live, so tapping it mid-reply takes effect.
    bool aloud() => history.repliesAloud;

    try {
      if (manager.streamingEnabled) {
        await for (final partial
            in runtime.streamResponse(
          guide: kind,
          prompt: prompt,
          data: novaData,
          lookupBlock: lookup,
        )) {
          if (!mounted) return false;
          history.updateReply(replyIndex, partial);
          _scrollToEnd();
        }
        // Item 134: speak only once the whole reply is written, so writing
        // it and generating its audio do not compete for the phone.
        if (aloud()) {
          final reply = history.messages[replyIndex].text.trim();
          if (reply.isNotEmpty && !RegExp(r'[.!?…)"”]$').hasMatch(reply)) {
            debugPrint('[Nova] reply ended mid-sentence with the voice on: '
                '…${reply.substring(reply.length > 40 ? reply.length - 40 : 0)}');
          }
          _readAloud(voice, reply);
        }
        if (runtime.madeRoomForLastReply) history.noteMadeRoom(replyIndex);
      } else {
        final reply = await runtime.generateResponse(
          guide: kind,
          prompt: prompt,
          data: novaData,
          lookupBlock: lookup,
        );
        if (!mounted) return false;
        history.updateReply(replyIndex, reply);
        if (runtime.madeRoomForLastReply) history.noteMadeRoom(replyIndex);
        if (aloud()) _readAloud(voice, reply);
      }
      return true;
    } on NovaReplyCutOff catch (cut) {
      // Item 123: half an answer is shown as half an answer, with Try
      // again, and never stored as if it were complete.
      history.markCutOff(replyIndex, cut.partial);
      return false;
    } catch (e) {
      history.updateReply(
        replyIndex,
        'I couldn\'t finish that just now. Please try again.\n\n($e)',
      );
      return false;
    } finally {
      // Whatever the bubble ended up saying — the answer, or the apology —
      // is what the transcript should show, so it is stored either way.
      await history.finishReply(replyIndex);
      if (mounted) setState(() => _sending = false);
      _scrollToEnd();
    }
  }

  /// A sentence at a time, so the first is heard while the rest are still to
  /// be generated.
  void _readAloud(GuideVoiceService voice, String reply) {
    for (final sentence in splitSpokenSentences(reply)) {
      voice.queueSpeak(stripGuideMarkdown(sentence));
    }
  }

  /// Shows the one-line notice the first time anything is sent to a given
  /// server, and returns whether to go ahead.
  ///
  /// Remembered per server, so pointing Nova at a different host asks
  /// again — the data is going somewhere new, and the earlier agreement was
  /// about somewhere else.
  Future<bool> _confirmEndpointSend(AiBackendController backend) async {
    if (!await backend.endpointNoticeDue()) return true;
    if (!mounted) return false;
    final agreed = await showVyanaConfirmDialog<bool>(
      context: context,
      title: kEndpointNoticeTitle,
      message: endpointNoticeBody(backend.endpoint.baseUrl),
      confirmLabel: 'Send',
      cancelLabel: 'Not now',
    );
    if (agreed != true) return false;
    await backend.rememberEndpointNoticeShown();
    return true;
  }

  Future<void> _onVoice(GuidePersona guide) async {
    final voice = ref.read(guideVoiceServiceProvider);

    try {
      if (voice.isRecording) {
        final transcript = await voice.stopRecordingAndTranscribe();
        if (transcript.trim().isNotEmpty) {
          await _send(guide, text: transcript.trim(), spoken: true);
        }
      } else {
        if (!voice.whisperModelReady && !voice.isPreparingWhisperModel) {
          unawaited(voice.preloadWhisperModel());
        }
        await voice.startRecording();
      }
    } catch (e) {
      if (!mounted) return;
      final message = voice.lastError ?? e.toString();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Voice error: $message')));
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final manager = ref.watch(guideModelManagerProvider);
    final voice = ref.watch(guideVoiceServiceProvider);
    final installed = ref.watch(installedGuidesProvider);
    final activeId = ref.watch(activeGuideIdProvider);
    final guide = guideById(activeId) ?? kActiveGuides.first;
    final ac = t.vit(guide.accent);
    final ai = ref.watch(aiBackendProvider);
    // Not `manager.modelReady`: an endpoint that is set up and tested is a
    // Nova who can answer, and gating her chat on a model that backend never
    // loads left those users at a download screen with nothing to download.
    final modelReady = novaCanAnswer(
      backend: ai.backend,
      cloudReady: ai.cloudReady,
      localReady: manager.modelReady,
    );
    _ensureConversation(guide);
    final messages = ref.watch(chatHistoryProvider).messages;

    final installedGuides = [
      ...kActiveGuides,
      ...kGuideStore,
    ].where((g) => installed.contains(g.id)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: VAppBar(
            title: guide.name,
            sub: novaChatSubtitle(
              backend: ai.backend,
              endpoint: ai.endpoint,
              role: guide.role,
            ),
            leading: widget.pushed
                ? IconBtn(
                    icon: 'chevL',
                    onTap: () => Navigator.of(context).pop(),
                  )
                : Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: ac.withValues(alpha: t.isDark ? 0.2 : 0.13),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Center(
                      child: VyanaIcon(guide.icon, size: 21, color: ac),
                    ),
                  ),
            actions: [
              if (modelReady)
                IconBtn(
                  icon: 'settings',
                  onTap: () => openGuidePersonaSettings(context, guide),
                ),
              if (modelReady)
                // Item 128: overrides typed-gets-text / spoken-gets-spoken
                // for this conversation. Turning voice off also stops what
                // is being said.
                IconBtn(
                  icon: 'speaker',
                  active: ref.watch(chatHistoryProvider).repliesAloud,
                  onTap: () {
                    final history = ref.read(chatHistoryProvider);
                    history.toggleVoice();
                    if (!history.repliesAloud) unawaited(voice.stopSpeaking());
                  },
                ),
              // Was a plus that opened the AI settings — a leftover from
              // the guide library, and the fourth way into a screen You
              // already offers twice. Both conversation actions, the list
              // and starting a new one, live behind this.
              IconBtn(icon: 'chats', onTap: () => openChatHistory(context)),
            ],
          ),
        ),
        if (modelReady && installedGuides.length > 1)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final g in installedGuides)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Pill(
                      label: g.name,
                      icon: g.icon,
                      active: g.id == activeId,
                      accent: t.vit(g.accent),
                      onTap: () =>
                          ref.read(activeGuideIdProvider.notifier).state = g.id,
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: modelReady
              ? _buildChat(guide, ac, messages)
              : _GuideDownloadGate(guide: guide, backend: ai.backend),
        ),
        if (modelReady)
          _Composer(
            controller: _input,
            accent: ac,
            sending: _sending,
            recording: voice.isRecording,
            transcribing: voice.isTranscribing,
            voiceReady: true,
            onSend: () => _send(guide),
            onVoice: () => _onVoice(guide),
          ),
      ],
    );
  }

  Widget _buildChat(
      GuidePersona guide, Color ac, List<GuideMessage> messages) {
    final showQuickPrompts = messages.length <= 1 && !_sending;
    final forgetNoticeAt = ref.watch(chatHistoryProvider).forgetNoticeIndex;
    final tracksBody =
        ref.watch(ringControllerProvider.select((c) => c.tracksBody));
    final quickPrompts = [
      for (final prompt in guideDefinitionFor(guide).quickPrompts)
        if (tracksBody || prompt != kReadinessPrompt) prompt,
    ];
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      itemCount: messages.length + (showQuickPrompts ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= messages.length) {
          return _QuickPrompts(
            prompts: quickPrompts,
            accent: ac,
            onTap: (p) => _send(guide, text: p),
          );
        }
        final m = messages[i];
        final pending = !m.fromUser && m.text.isEmpty;
        final canRetry = m.cutOff && i == messages.length - 1 && !_sending;
        final bubble = _Bubble(
          fromUser: m.fromUser,
          accent: ac,
          text: pending ? '…' : m.text,
          cutOff: m.cutOff,
          onRetry: canRetry ? () => _retry(guide, i) : null,
        );
        if (i != forgetNoticeAt) return bubble;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [bubble, const _ForgetNotice()],
        );
      },
    );
  }
}

/// Model-not-downloaded state shown inside the chat tab. Lets the user pull the
/// shared guide model without leaving the screen, with live progress.
class _GuideDownloadGate extends ConsumerWidget {
  const _GuideDownloadGate({required this.guide, required this.backend});
  final GuidePersona guide;

  /// Which backend is chosen. Someone whose endpoint is half set up was
  /// offered a 2.6 GB download for a model that backend never loads.
  final AiBackend backend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final ac = t.vit(guide.accent);
    final manager = ref.watch(guideModelManagerProvider);
    final kind = guideKindForPersona(guide);
    final state = manager.stateFor(kind);
    final downloading = manager.downloadingState;
    final isDownloading = downloading != null;
    final failed = state.status == GuideModelStatus.failed;
    final onCloud = backend == AiBackend.cloud;
    final tooOld = !onCloud && !manager.runtimeAvailable;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 12, 20, 20 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: ac.withValues(alpha: t.isDark ? 0.2 : 0.13),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Center(child: VyanaIcon(guide.icon, size: 34, color: ac)),
          ),
          const SizedBox(height: 16),
          Text(
              onCloud
                  ? 'Finish setting up your endpoint'
                  : tooOld
                      ? '${guide.name} needs a server on this phone'
                      : 'Bring ${guide.name} on-device',
              textAlign: TextAlign.center,
              style: VyanaType.titleSerif.copyWith(color: t.text)),
          const SizedBox(height: 8),
          Text(
            onCloud
                ? 'Nova is set to think on your own server, and it still '
                    'needs an address and a model name before she can answer.'
                : tooOld
                    ? kModelNeedsNewerAndroid
                    : guideDefinitionFor(guide).shortDescription,
            textAlign: TextAlign.center,
            style: VyanaType.body.copyWith(color: t.textSec, height: 1.5),
          ),
          const SizedBox(height: 18),
          if (onCloud || tooOld)
            Cta(
              label: 'Set up the endpoint',
              icon: 'cloud',
              onTap: () => openAiSetup(context),
            )
          else
            Panel(
            pad: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    VyanaIcon('db', size: 18, color: t.gold),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Gemma E2B · runs fully on your phone',
                          style:
                              VyanaType.label.copyWith(color: t.text)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'One private model runs Nova. Download it once and she '
                  'works offline — no account, no servers.',
                  style:
                      VyanaType.bodySm.copyWith(color: t.textSec, height: 1.5),
                ),
                const SizedBox(height: 14),
                if (isDownloading)
                  _ProgressBlock(
                    progress: downloading.progress,
                    accent: ac,
                    label: downloading.status == GuideModelStatus.verifying
                        ? 'Verifying…'
                        : 'Downloading Nova\'s model…',
                  )
                else ...[
                  Cta(
                    label: failed ? 'Retry download' : 'Download Nova',
                    icon: 'download',
                    onTap: () => manager.downloadModel(kind),
                  ),
                  if (failed && state.errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(state.errorMessage!,
                        style:
                            VyanaType.mono10.copyWith(color: t.vit('hr'))),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (!onCloud && !tooOld)
            TextButton(
              onPressed: () => openAiSetup(context),
              child: Text('Model, voice and storage',
                  style: VyanaType.label.copyWith(color: t.green)),
            ),
        ],
      ),
    );
  }
}

class _ProgressBlock extends StatelessWidget {
  const _ProgressBlock({
    required this.progress,
    required this.accent,
    required this.label,
  });
  final double progress;
  final Color accent;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(100),
          child: LinearProgressIndicator(
            value: progress > 0 ? progress.clamp(0.0, 1.0) : null,
            minHeight: 8,
            backgroundColor: t.border,
            valueColor: AlwaysStoppedAnimation(accent),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          progress > 0
              ? '$label ${(progress * 100).clamp(0, 100).round()}%'
              : label,
          style: VyanaType.mono10.copyWith(color: t.textMuted),
        ),
      ],
    );
  }
}

class _QuickPrompts extends StatelessWidget {
  const _QuickPrompts({
    required this.prompts,
    required this.accent,
    required this.onTap,
  });
  final List<String> prompts;
  final Color accent;
  final void Function(String) onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('TRY ASKING',
              style: VyanaType.eyebrow.copyWith(color: t.gold)),
          const SizedBox(height: 8),
          for (final p in prompts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: () => onTap(p),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.border),
                  ),
                  child: Row(
                    children: [
                      VyanaIcon('sparkles', size: 16, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(p,
                            style: VyanaType.bodySm
                                .copyWith(color: t.textSec, height: 1.4)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Item 140: shown once, under the reply where Nova first made room.
class _ForgetNotice extends StatelessWidget {
  const _ForgetNotice();

  static const text =
      'This conversation is getting long, so Nova now remembers only the most '
      'recent part. Start a new conversation for a fresh start.';

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 40, bottom: 12),
      child: Text(
        text,
        style: VyanaType.caption.copyWith(color: t.textMuted, height: 1.4),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.fromUser,
    required this.text,
    required this.accent,
    this.cutOff = false,
    this.onRetry,
  });
  final bool fromUser;
  final String text;
  final Color accent;

  /// Item 123: the reply stopped before Nova finished it.
  final bool cutOff;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: fromUser ? accent.withValues(alpha: t.isDark ? 0.2 : 0.13) : t.card,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(fromUser ? 16 : 4),
            bottomRight: Radius.circular(fromUser ? 4 : 16),
          ),
          border: Border.all(color: fromUser ? Colors.transparent : t.border),
        ),
        child: !cutOff
            ? GuideFormattedText(
                text: text,
                style: VyanaType.body.copyWith(color: t.text, height: 1.45),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (text.trim().isNotEmpty)
                    GuideFormattedText(
                      text: text,
                      style: VyanaType.body
                          .copyWith(color: t.textSec, height: 1.45),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Cut off',
                        style: VyanaType.mono10.copyWith(color: t.textMuted),
                      ),
                      if (onRetry != null) ...[
                        const SizedBox(width: 12),
                        GestureDetector(
                          onTap: onRetry,
                          child: Text(
                            'Try again',
                            style: VyanaType.label.copyWith(color: accent),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.accent,
    required this.sending,
    required this.recording,
    required this.transcribing,
    required this.voiceReady,
    required this.onSend,
    required this.onVoice,
  });

  final TextEditingController controller;
  final Color accent;
  final bool sending;
  final bool recording;
  final bool transcribing;
  final bool voiceReady;
  final VoidCallback onSend;
  final VoidCallback onVoice;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final micColor = recording ? t.vit('hr') : (voiceReady ? accent : t.textSec);
    // The shell uses extendBody:true, so this composer sits behind the floating
    // tab bar. Pad by the bottom inset (tab bar + gesture area) so the input row
    // clears it instead of hiding underneath.
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset + 10),
      decoration: BoxDecoration(
        color: t.bg.withValues(alpha: 0.92),
        border: Border(top: BorderSide(color: t.borderSoft)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (recording || transcribing)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  VyanaIcon(recording ? 'waveform' : 'refresh',
                      size: 15, color: t.vit('hr')),
                  const SizedBox(width: 8),
                  Text(
                    recording
                        ? 'Listening… tap ■ to send'
                        : 'Transcribing your voice…',
                    style: VyanaType.mono10.copyWith(color: t.textMuted),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              GestureDetector(
                onTap: transcribing ? null : onVoice,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: recording
                        ? t.vit('hr').withValues(alpha: 0.14)
                        : t.card,
                    border: Border.all(
                        color: recording ? t.vit('hr') : t.border),
                  ),
                  child: Center(
                    child: transcribing
                        ? SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: t.textSec),
                          )
                        : VyanaIcon(recording ? 'stop' : 'mic',
                            size: 19, color: micColor),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(color: t.border),
                  ),
                  child: TextField(
                    controller: controller,
                    minLines: 1,
                    maxLines: 4,
                    enabled: !sending,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    style: VyanaType.body.copyWith(color: t.text),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      // Item 89: there is one guide, and she has a name.
                      hintText: 'Ask Nova…',
                      hintStyle: VyanaType.body.copyWith(color: t.textMuted),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: sending ? null : onSend,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                        colors: [accent, accent.withValues(alpha: 0.7)]),
                  ),
                  child: Center(
                    child: sending
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const VyanaIcon('send', size: 19, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
