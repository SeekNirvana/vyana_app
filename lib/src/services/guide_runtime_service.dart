import 'dart:math';

import 'package:flutter/foundation.dart';

import 'nova_budget.dart';
import 'package:flutter/services.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_backend_service.dart';
import 'app_startup_service.dart';
import 'device_capability_service.dart';
import 'guide_model_manager.dart';
import 'guide_persona_prefs_service.dart';
import 'on_device_models.dart';

/// Runs on-device inference for the guides via flutter_edge_ai. The active chat
/// keeps multi-turn context internally; switching guides offloads and rebuilds
/// the session so each guide starts fresh with its own system prompt.
class GuideRuntimeService {
  GuideRuntimeService({
    required GuidePersonaPrefsService prefsService,
    required AiBackendController backend,
  })  : _prefsService = prefsService,
        _backend = backend;

  final GuidePersonaPrefsService _prefsService;

  /// Where Nova thinks: the Gemma bundle on this phone, or an endpoint the
  /// user runs. The routing lives here rather than at the call sites so that
  /// every caller — chat, journal reflections, the streaming replies —
  /// follows the user's choice without knowing there is one.
  final AiBackendController _backend;

  // Set rather than left to the model file: the sampling Nova's prompt was
  // tested with, and greedy decoding can fall into an identical-token loop.
  static const _guideTopK = 40;
  static const _guideTopP = 0.9;
  static const _maxIdenticalStreamTokens = 4;

  /// Below this many tokens of room left after a reply, the reply is taken
  /// to have run into the end of the window rather than finished.
  static const _windowFullMargin = 16;
  // Bump when inference/session defaults change to drop stale in-memory models.
  static const _runtimeConfigEpoch = 3;

  final Random _sessionRandom = Random();

  /// Whether this phone should try CPU before GPU. Set once from the
  /// measured RAM; unknown RAM keeps the Gemma-tuned order, because a guess
  /// either way is worse than the behaviour that has shipped.
  bool _prefersCpuFirst = false;
  int? _loadedConfigEpoch;
  int _backendAttemptIndex = 0;
  int? _loadedBackendAttempt;
  DateTime? _loadedPrefsUpdatedAt;

  InferenceModel? _currentModel;
  InferenceChat? _activeChat;

  /// The loaded session's window and instructions, for counting what is
  /// sent against what fits (items 123 and 126).
  int _windowTokens = 0;
  String _systemPrompt = '';
  int _systemTokens = 0;

  /// What the live session holds, turn by turn, and roughly how many tokens
  /// that is. Kept here because the session itself does not say, and it is
  /// what lets a cut-off reply be taken back out (123) and a long
  /// conversation be trimmed (126).
  final List<NovaTurn> _turns = [];
  int _turnTokens = 0;

  GuideKind? _activeGuide;
  bool _isGenerating = false;
  String? _lastError;

  GuideKind? get activeGuide => _activeGuide;
  bool get hasLoadedModel => _activeChat != null;
  bool get isGenerating => _isGenerating;

  /// Item 140: whether the last reply had to make room by dropping the
  /// start of a long conversation (not a fresh session for new DATA).
  bool _madeRoomForLastReply = false;
  bool get madeRoomForLastReply => _madeRoomForLastReply;
  String? get lastError => _lastError;

  /// Initialize the runtime for a specific guide.
  Future<void> initialize(GuideKind guide) async {
    if (!await DeviceCapabilityService.instance.runsOnDeviceModel()) {
      throw StateError(kModelNeedsNewerAndroid);
    }
    await AppStartupService.instance.ensureInitialized();
    _prefersCpuFirst = await DeviceCapabilityService.instance.isLowRam();

    final definition = guidePersonaDefinitions[guide]!;
    final effective = await _prefsService.effectiveConfig(definition);

    if (_activeGuide == guide &&
        _activeChat != null &&
        _loadedConfigEpoch == _runtimeConfigEpoch &&
        _loadedBackendAttempt == _backendAttemptIndex &&
        _loadedPrefsUpdatedAt == effective.prefsUpdatedAt) {
      return;
    }

    await offload(resetBackendAttempts: false);

    try {
      await _loadGuideModel(definition);
      _lastError = null;
    } catch (e, stack) {
      if (_isZipArchiveError(e)) {
        debugPrint(
          'Invalid model bundle detected for ${definition.name}. Reinstalling once.',
        );
        try {
          await _ensureGuideModelReady(definition, forceReinstall: true);
          await _loadGuideModel(definition);
          _lastError = null;
          return;
        } catch (retryError, retryStack) {
          debugPrint('Retry initialization failed: $retryError');
          debugPrint('Retry stack: $retryStack');
          _lastError = retryError.toString();
          rethrow;
        }
      }

      debugPrint('Error initializing runtime: $e');
      debugPrint('Stack: $stack');
      _lastError = e.toString();
      rethrow;
    }
  }

  /// Generate a full (non-streaming) response for [prompt].
  Future<String> generateResponse({
    required GuideKind guide,
    required String prompt,
    NovaData data = NovaData.none,
    String lookupBlock = '',
  }) async {
    var finalResponse = '';
    await for (final partial in streamResponse(
      guide: guide,
      prompt: prompt,
      data: data,
      lookupBlock: lookupBlock,
    )) {
      finalResponse = partial;
    }
    return finalResponse;
  }

  /// The key of the DATA block the live session has already been given.
  ///
  /// Item 70: cleared in [offload], so it is remembered for exactly as long
  /// as the session that received it. A block "already sent" to a session
  /// that no longer exists would leave Nova with no numbers at all.
  /// Item 106: the key, not the text, so a new minute or a new battery
  /// percentage does not send the numbers again.
  String? _sentDataKey;

  /// Stream a response for [prompt] as text accumulates.
  ///
  /// [data] and [lookupBlock] are passed separately rather than joined
  /// into [prompt] by the caller, because whether the DATA block needs
  /// sending depends on the session — which only this service knows about.
  Stream<String> streamResponse({
    required GuideKind guide,
    required String prompt,
    NovaData data = NovaData.none,
    String lookupBlock = '',
  }) async* {
    final onCloud = _backend.backend == AiBackend.cloud && _backend.cloudReady;

    if (onCloud) {
      // The endpoint carries the whole conversation in the prompt, so there
      // is no session to load, offload or retry on another backend. A
      // failure here is the user's server, and saying so beats a generic
      // "inference failed" that sends them looking at the phone.
      //
      // Item 69: the same persona configuration the on-device session is
      // created with. The endpoint used to get the user turn by itself —
      // including the DATA block of someone's vitals, which travels inside
      // the prompt — and none of Nova's instructions, so a server was
      // handed the health figures with no guidance about them and replied
      // as a stock assistant. Response length and temperature go too,
      // otherwise Guide settings would mean one thing on the phone and
      // nothing at all on a server.
      final cloudDefinition = guidePersonaDefinitions[guide]!;
      final cloudConfig = await _prefsService.effectiveConfig(cloudDefinition);
      // An HTTP request carries its whole context and remembers nothing
      // between calls, so the endpoint gets the data every time.
      yield* _backend.streamFromEndpoint(
        composeNovaPrompt(
          message: prompt,
          timeLine: data.timeLine,
          dataBlock: data.block,
          lookupBlock: lookupBlock,
        ),
        systemPrompt: cloudConfig.systemPrompt,
        temperature: cloudConfig.temperature,
        maxTokens: cloudConfig.replyTokens,
      );
      return;
    }

    final definition = guidePersonaDefinitions[guide]!;
    final backendCandidates = _litertLmBackends(definition);
    Object? lastError;

    for (var attempt = 0; attempt < backendCandidates.length; attempt++) {
      _backendAttemptIndex = attempt;
      try {
        await initialize(guide);
        yield* _streamOnce(
          prompt,
          data: data,
          lookupBlock: lookupBlock,
        );
        _backendAttemptIndex = 0;
        _loadedBackendAttempt = 0;
        return;
      } catch (error, stack) {
        lastError = error;
        debugPrint('Error generating response: $error');
        debugPrint('Stack: $stack');
        _lastError = error.toString();

        final canRetry = _isInferenceBackendError(error) &&
            attempt + 1 < backendCandidates.length;
        if (!canRetry) {
          throw _wrapInferenceFailure(error);
        }

        debugPrint(
          '[GuideRuntime] Backend ${backendCandidates[attempt]} failed; '
          'retrying with ${backendCandidates[attempt + 1]}.',
        );
        await offload(resetBackendAttempts: false);
      }
    }

    throw _wrapInferenceFailure(
      lastError ?? StateError('Guide inference failed'),
    );
  }

  /// One attempt at an on-device reply.
  ///
  /// Item 70: composing happens here, not in [streamResponse], because this
  /// is what the retry loop calls again. A failed attempt offloads, which
  /// clears the session's memory of the DATA block — so the second attempt
  /// has to send it again, and a prompt composed once before the loop
  /// would have arrived without it.
  Stream<String> _streamOnce(
    String message, {
    required NovaData data,
    required String lookupBlock,
  }) async* {
    if (_activeChat == null) {
      throw StateError('Failed to initialize chat');
    }

    if (_isGenerating) {
      throw StateError('Generation already in progress');
    }
    _isGenerating = true;
    _madeRoomForLastReply = false;

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future.delayed(const Duration(milliseconds: 100));
    }

    // An on-device chat keeps the turns it was given, so repeating the
    // numbers is what pushes the question out of the window.
    var sendData = novaDataNeedsSending(
      block: data.block,
      key: data.key,
      lastSentKey: _sentDataKey,
      sessionRemembers: true,
    );

    try {
      String compose({required bool withData}) => composeNovaPrompt(
            message: message,
            timeLine: data.timeLine,
            dataBlock: withData ? data.block : '',
            lookupBlock: lookupBlock,
          );
      var composed = compose(withData: sendData);
      var promptTokens = await _countTokens(composed);

      // Item 126: everything in one conversation accumulates in the
      // window, and nothing made room, so a long conversation eventually
      // left none for the reply (and the runtime then drops the oldest
      // turns on its own, DATA block included). When
      // the next turn and ~400 tokens of reply will not fit, start a fresh
      // session: the instructions, the current DATA block, the last few
      // turns. The conversation on screen stays whole; only what Nova
      // holds in memory is trimmed.
      //
      // Item 139: new numbers mid-conversation (the morning sync) also start
      // a fresh session. Sent on top, Nova would hold two DATA blocks that
      // both say "last night"; kept turns are replayed without theirs.
      final newDataMidConversation =
          sendData && _sentDataKey != null && _turns.isNotEmpty;
      if (_turns.isNotEmpty &&
          (newDataMidConversation ||
              novaWindowNeedsRoom(
                used: _systemTokens + _turnTokens,
                prompt: promptTokens,
                window: _windowTokens,
              ))) {
        final withData = compose(withData: data.block.trim().isNotEmpty);
        final withDataTokens = await _countTokens(withData);
        final keep = novaTurnsToKeep(
          turnTokens: [for (final t in _turns) t.tokens],
          fixedTokens:
              _systemTokens + withDataTokens + kNovaReplyReserveTokens,
          window: _windowTokens,
        );
        debugPrint(
          '[GuideRuntime] ${newDataMidConversation ? 'new DATA' : 'window nearly full'} '
          '(${_systemTokens + _turnTokens} + $promptTokens of '
          '$_windowTokens); fresh session with the last $keep turn(s).',
        );
        await _rebuildSession(_turns.sublist(_turns.length - keep));
        _madeRoomForLastReply = !newDataMidConversation;
        if (_activeChat == null) {
          throw StateError('Failed to make room in the conversation');
        }
        sendData = data.block.trim().isNotEmpty;
        composed = withData;
        promptTokens = withDataTokens;
      }
      final dataSent = sendData ? data.block : '';

      // Item 123, debug line 1: what this reply is being asked to fit
      // into. If replies are still cut short on a phone, this says whether
      // the window was the reason.
      debugPrint(
        '[GuideRuntime] sending: system=$_systemTokens '
        'data=${await _countTokens(dataSent)} '
        'lookup=${await _countTokens(lookupBlock)} '
        'message=${await _countTokens(message)} '
        'prompt=$promptTokens history=$_turnTokens window=$_windowTokens',
      );

      try {
        await _activeChat!.addQueryChunk(
          Message.text(text: composed, isUser: true),
        );
        // Recorded only now the session has it. Recording it when the
        // block was composed would mean a turn that failed to be added
        // left Nova with no numbers for the rest of the session, and no
        // sign of why.
        if (sendData) _sentDataKey = data.key;
      } catch (e) {
        throw StateError('Failed to add message to chat: $e');
      }

      var responseText = '';
      var end = NovaReplyEnd.finished;
      Object? failure;

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final response = await _activeChat!.generateChatResponse();
        if (response is! TextResponse) {
          throw StateError('Unexpected response type: ${response.runtimeType}');
        }
        responseText = response.token.trimRight();
        yield responseText;
      } else {
        final buffer = StringBuffer();
        // Item 123: empty and whitespace pieces no longer count as a
        // repeat; between words they tripped the guard after a few words.
        final guard = NovaRepeatGuard(limit: _maxIdenticalStreamTokens);

        try {
          await for (final response
              in _activeChat!.generateChatResponseAsync()) {
            if (response is! TextResponse) {
              continue;
            }

            final token = response.token;
            if (guard.shouldStop(token)) {
              debugPrint(
                '[GuideRuntime] Degenerate token loop detected ("$token"); '
                'stopping generation.',
              );
              end = NovaReplyEnd.guard;
              await _activeChat!.stopGeneration();
              break;
            }

            buffer.write(token);
            yield _trimRepeatingTail(buffer.toString());
          }
        } catch (error) {
          // A failure with nothing written is still a failure, and a
          // backend failure goes back to the retry loop. Anything else
          // after some text is a cut-off reply, not an answer.
          if (buffer.isEmpty || _isInferenceBackendError(error)) rethrow;
          end = NovaReplyEnd.error;
          failure = error;
        }
        responseText = _trimRepeatingTail(buffer.toString()).trimRight();
      }

      final replyTokens = await _countTokens(responseText);
      // The engine says when the window ran out. The count is for when it
      // cannot say how a reply ended.
      final lastEnd = _activeChat?.lastTurnEnd;
      if (end == NovaReplyEnd.finished &&
          (lastEnd == TurnEnd.contextLimit ||
              (lastEnd == null &&
                  _windowTokens > 0 &&
                  _systemTokens + _turnTokens + promptTokens + replyTokens >=
                      _windowTokens - _windowFullMargin))) {
        end = NovaReplyEnd.windowFull;
      }

      // Item 123, debug line 2: why the stream ended.
      debugPrint(
        '[GuideRuntime] reply ended: ${end.name} '
        '(${responseText.length} chars, ~$replyTokens tokens'
        '${failure == null ? '' : ', $failure'})',
      );

      if (end.isCutOff) {
        // The session now holds a question with half an answer, or none.
        // Put it back to the turns before this one, so Try again is asked
        // fresh rather than on top of a broken turn.
        await _rebuildSession(_turns);
        throw NovaReplyCutOff(responseText, end, failure);
      }

      if (responseText.isEmpty) {
        throw StateError('No response generated from model');
      }
      _turns.add(
        NovaTurn(
          message: message,
          reply: responseText,
          tokens: promptTokens + replyTokens,
        ),
      );
      _turnTokens += promptTokens + replyTokens;
      _lastError = null;
    } finally {
      _isGenerating = false;
    }
  }

  /// Token count of [text] by the loaded model's own tokenizer, or an
  /// estimate (four characters a token) when it cannot be asked.
  Future<int> _countTokens(String text) async {
    if (text.trim().isEmpty) return 0;
    final chat = _activeChat;
    if (chat != null) {
      try {
        return await chat.session.sizeInTokens(text);
      } on Object {
        // Fall through to the estimate.
      }
    }
    return novaTokenEstimate(text);
  }

  /// Replaces what the session holds with [keep]: the instructions, then
  /// those turns only. The DATA block goes again with the next message.
  ///
  /// The saved conversation on screen is not touched; this is only what
  /// Nova holds in memory.
  Future<void> _rebuildSession(List<NovaTurn> keep) async {
    final chat = _activeChat;
    if (chat == null) return;
    final kept = List<NovaTurn>.of(keep);
    try {
      await chat.clearHistory(
        replayHistory: [
          for (final turn in kept) ...[
            Message.text(text: turn.message, isUser: true),
            Message(text: turn.reply, isUser: false),
          ],
        ],
      );
      // Replayed without their DATA and LOOKUP blocks, so they cost less
      // than they did the first time; count them as they now sit.
      final recounted = [
        for (final turn in kept)
          NovaTurn(
            message: turn.message,
            reply: turn.reply,
            tokens: await _countTokens(turn.message) +
                await _countTokens(turn.reply),
          ),
      ];
      _turns
        ..clear()
        ..addAll(recounted);
      _turnTokens = recounted.fold(0, (sum, t) => sum + t.tokens);
    } on Object catch (error) {
      debugPrint('[GuideRuntime] could not rebuild the session ($error)');
      _turns.clear();
      _turnTokens = 0;
      // Called from inside a reply; offload would otherwise wait for it.
      _isGenerating = false;
      await offload(resetBackendAttempts: false);
    }
    _sentDataKey = null;
  }

  /// Drop the conversation so far without unloading the model.
  ///
  /// The chat screen's messages and this history were two records of one
  /// conversation, and only one of them was ever cleared: leaving the screen
  /// rebuilt the visible list and left this one intact, so a new-looking chat
  /// was answered by a model still carrying the last one. "New conversation"
  /// now ends both, and this is the half the user cannot see.
  ///
  /// Reloading the model is not needed — the session behind the chat is
  /// recreated with the same system prompt, which costs a moment rather than
  /// the two and a half gigabytes a reload would re-read.
  Future<void> forgetConversation() async {
    final chat = _activeChat;
    if (chat == null) return;
    if (_isGenerating) return;
    try {
      await chat.clearHistory();
      _turns.clear();
      _turnTokens = 0;
      // Item 70: the session has just forgotten the DATA block along with
      // everything else, so it has to be sent again. Without this, asking
      // for a new conversation left Nova with no numbers and nothing to
      // say about them.
      _sentDataKey = null;
    } on Object catch (error) {
      // A model that will not forget is worse than one that cannot be asked
      // to, so drop it and let the next message rebuild from nothing.
      debugPrint('[GuideRuntime] clearHistory failed ($error); offloading.');
      await offload();
    }
  }

  /// Offload and free resources.
  Future<void> offload({bool resetBackendAttempts = true}) async {
    if (_isGenerating) {
      var attempts = 0;
      while (_isGenerating && attempts < 50) {
        await Future.delayed(const Duration(milliseconds: 100));
        attempts++;
      }
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future.delayed(const Duration(milliseconds: 200));
    }

    final chat = _activeChat;
    _activeChat = null;
    _activeGuide = null;
    // Item 70: the DATA block is remembered for exactly as long as the
    // session that received it.
    _sentDataKey = null;
    _loadedConfigEpoch = null;
    _loadedBackendAttempt = null;
    _loadedPrefsUpdatedAt = null;
    _turns.clear();
    _turnTokens = 0;
    _isGenerating = false;
    final model = _currentModel;
    _currentModel = null;
    try {
      await chat?.close();
    } on Object catch (error) {
      debugPrint('[GuideRuntime] closing the chat failed ($error)');
    }
    await model?.close();

    if (resetBackendAttempts) {
      _backendAttemptIndex = 0;
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> dispose() async {
    await offload();
  }

  Future<void> _loadGuideModel(GuidePersonaDefinition definition) async {
    await _ensureGuideModelReady(definition);

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future.delayed(const Duration(milliseconds: 200));
    }

    final effective = await _prefsService.effectiveConfig(definition);
    final backend = _preferredBackendFor(definition);
    debugPrint(
      '[GuideRuntime] Loading ${definition.name} on $backend '
      '(contextTokens=${effective.contextTokens}, '
      'replyTokens=${effective.replyTokens}, temp=${effective.temperature})',
    );

    _currentModel = await FlutterEdgeAi.getActiveModel(
      // Item 70: the window, not the reply length.
      maxTokens: effective.contextTokens,
      preferredBackend: backend,
    );
    _windowTokens = effective.contextTokens;
    _systemPrompt = effective.systemPrompt;

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future.delayed(const Duration(milliseconds: 100));
    }

    _activeChat = await _currentModel!.openChat(
      modelType: definition.modelType,
      systemInstruction: effective.systemPrompt,
      temperature: effective.temperature,
      topK: _guideTopK,
      topP: _guideTopP,
      randomSeed: _sessionRandom.nextInt(1 << 30) + 1,
      enableThinking: false,
    );

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future.delayed(const Duration(milliseconds: 100));
    }

    _turns.clear();
    _turnTokens = 0;
    _systemTokens = await _countTokens(_systemPrompt);

    _activeGuide = definition.kind;
    _loadedConfigEpoch = _runtimeConfigEpoch;
    _loadedBackendAttempt = _backendAttemptIndex;
    _loadedPrefsUpdatedAt = effective.prefsUpdatedAt;
  }

  void invalidatePrefs() {
    _loadedPrefsUpdatedAt = null;
    _loadedConfigEpoch = null;
  }

  Future<void> _ensureGuideModelReady(
    GuidePersonaDefinition definition, {
    bool forceReinstall = false,
  }) async {
    final manager = FlutterEdgeAiPlugin.instance.modelManager;
    final spec = guideInferenceModelSpec(definition);

    if (forceReinstall) {
      await purgeInstalledGuideBundle(definition);
    }

    var isInstalled = await manager.isModelInstalled(spec);
    if (isInstalled) {
      final isValid = await validateInstalledGuideModel(definition);
      if (!isValid) {
        await purgeInstalledGuideBundle(definition);
        isInstalled = false;
      }
    }

    if (!isInstalled) {
      await downloadGuideModelFile(definition);
      await registerGuideModelAtPath(definition);

      final installedNow =
          await manager.isModelInstalled(spec) &&
          await validateInstalledGuideModel(definition);
      if (!installedNow) {
        await purgeInstalledGuideBundle(definition);
        throw StateError(
          'Downloaded ${definition.name}, but the model bundle is invalid. '
          'Delete it and download again.',
        );
      }
    }

    await registerGuideModelAtPath(definition);
  }

  bool _isZipArchiveError(Object error) {
    return error.toString().contains('Unable to open zip archive');
  }

  List<PreferredBackend> _litertLmBackends(
    GuidePersonaDefinition definition,
  ) {
    if (definition.modelFileType != ModelFileType.litertlm) {
      return [
        defaultTargetPlatform == TargetPlatform.iOS
            ? PreferredBackend.cpu
            : PreferredBackend.gpu,
      ];
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return [PreferredBackend.cpu];
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      // GPU is the supported LiteRT-LM path for Gemma 4 E2B — CPU often
      // fails tensor allocation there (DYNAMIC_UPDATE_SLICE) — and NPU is a
      // secondary attempt on Qualcomm / MediaTek / Tensor parts.
      //
      // That order is right for Gemma and wrong for a phone that cannot
      // afford it. Loading a model on the GPU path inflates well past the
      // file's size, and on a 4 GB device it does not fail politely: the
      // low-memory killer takes the app, and on the device this was found
      // on it took the system launcher with it. A SIGKILL is not an
      // exception, so the GPU→NPU fallback below never runs — the process
      // is simply gone.
      //
      // So on a phone short of memory, try CPU first. It may fail tensor
      // allocation and fall through to GPU, which is a recoverable error;
      // the reverse is not.
      if (_prefersCpuFirst) {
        return [
          PreferredBackend.cpu,
          PreferredBackend.gpu,
          PreferredBackend.npu,
        ];
      }
      return [PreferredBackend.gpu, PreferredBackend.npu];
    }

    return [PreferredBackend.gpu];
  }

  PreferredBackend _preferredBackendFor(GuidePersonaDefinition definition) {
    final backends = _litertLmBackends(definition);
    final index = _backendAttemptIndex.clamp(0, backends.length - 1);
    return backends[index];
  }

  bool _isInferenceBackendError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('failed to invoke the compiled model') ||
        message.contains('dynamic_update_slice') ||
        message.contains('failed to allocate tensors') ||
        message.contains('status code: 13') ||
        (error is PlatformException && error.code == 'ERROR');
  }

  Object _wrapInferenceFailure(Object error) {
    if (_isInferenceBackendError(error)) {
      return StateError(
        'On-device inference failed on this phone\'s AI backend. '
        'Restart Vyana and try again. If it keeps failing, your device may '
        'not support the Gemma guide model yet.',
      );
    }
    return error;
  }

  /// Removes a trailing run of identical short fragments (e.g. `" Roch"` loops).
  String _trimRepeatingTail(String text) {
    if (text.length < 8) {
      return text;
    }

    for (var unitLen = 1; unitLen <= 24; unitLen++) {
      if (text.length < unitLen * 3) {
        continue;
      }
      final unit = text.substring(text.length - unitLen);
      var repeats = 1;
      var index = text.length - unitLen;
      while (index >= unitLen &&
          text.substring(index - unitLen, index) == unit) {
        repeats++;
        index -= unitLen;
      }
      if (repeats >= 3) {
        return text.substring(0, index + unitLen);
      }
    }

    return text;
  }

}

/// Single long-lived runtime instance so multi-turn chat context survives
/// widget rebuilds.
final guideRuntimeServiceProvider = Provider<GuideRuntimeService>((ref) {
  final service = GuideRuntimeService(
    prefsService: ref.watch(guidePersonaPrefsServiceProvider),
    backend: ref.watch(aiBackendProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});