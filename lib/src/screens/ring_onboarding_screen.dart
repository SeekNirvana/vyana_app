part of '../../main.dart';

Future<void> openRingOnboarding(BuildContext context, RingController c) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => RingOnboardingScreen(controller: c),
    ),
  );
}

/// How big the ring art may be given [space], the height left for the whole
/// step — chrome included.
///
/// The chrome around each step (ring, dots, buttons) is a fixed height and
/// the keyboard takes half the screen on the first step; at the Large
/// display size on a 360dp phone that overflowed the column by 37px. The
/// ring is the decoration, so it is what gives way. 0 means draw none.
double onboardingRingBox(double space) {
  if (space < 420) return 0;
  if (space < 560) return 84;
  return 132;
}

/// Post-scan first-time setup for a ring.
///
/// Runs once per ring, not once per phone: [RingController]
/// .currentRingNeedsOnboarding decides, so re-pairing a ring you already
/// named comes straight back to You, while a ring this phone has not seen
/// gets its own setup.
///
/// The same steps for every kind of ring. What only some rings can do, such
/// as measuring on their own or erasing what they stored, is in You › Ring
/// data, which shows what the connected ring has.
enum _SetupStep { name, background }

class RingOnboardingScreen extends ConsumerStatefulWidget {
  const RingOnboardingScreen({super.key, required this.controller});

  final RingController controller;

  @override
  ConsumerState<RingOnboardingScreen> createState() =>
      _RingOnboardingScreenState();
}

class _RingOnboardingScreenState extends ConsumerState<RingOnboardingScreen>
    with TickerProviderStateMixin {
  late final PageController _pageController;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;
  final _nameController = TextEditingController();

  int _page = 0;
  bool _nameBusy = false;
  bool _finishBusy = false;

  // Step 1: rename
  String _name = '';
  String? _nameError;

  /// Set when a rename came back unsuccessful, so the way out appears only
  /// once there is something to get out of.
  bool _renameFailed = false;

  // Step 2: foreground service
  bool _foregroundEnabled = true;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1800),
      vsync: this,
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.96, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    final initialName = widget.controller.editableRingName;
    _nameController.text = initialName;
    _name = initialName;
    _validateName(initialName);

    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _pageController.dispose();
    _pulseController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  /// Item 60: this used to decide whether the rename had worked by looking
  /// for words in the controller's status string — "Ring renamed",
  /// "required", "characters", "only contain". Any failure phrased some
  /// other way read as success, and the step moved on from work it had not
  /// done. [renameRing] returns its result now, so there is nothing left to
  /// infer; this just keeps the screen in step with the ring.
  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _validateName(String value) {
    final clean = normalizeRingName(value);
    setState(() {
      _name = clean ?? '';
      _nameError = validateRingName(value);
    });
  }

  /// Whether setup shows the "Keep Vyana running" step.
  ///
  /// Item 75: Android only. The step promises that vitals keep syncing in
  /// the background and points at an Android foreground-service setting,
  /// neither of which exists on iPhone — so on iOS it was a promise the app
  /// could not keep, next to a switch that did nothing.
  bool get _hasForegroundStep => !kIsWeb && Platform.isAndroid;

  late final RingKind _ring = widget.controller.ringKind;

  /// The steps this phone has.
  late final List<_SetupStep> _steps = [
    _SetupStep.name,
    if (_hasForegroundStep) _SetupStep.background,
  ];

  _SetupStep get _step => _steps[_page];
  bool get _isLastStep => _page == _steps.length - 1;

  /// On to the next step. Leaving the last one ends setup, and which one is
  /// last depends on the phone.
  void _next() {
    if (_isLastStep) {
      unawaited(_onFinish());
    } else {
      _goTo(_page + 1);
    }
  }

  void _goTo(int page) {
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _onRenameContinue() async {
    if (_nameError != null || _name.isEmpty || _nameBusy) return;
    setState(() => _nameBusy = true);
    // Item 60: the result, not the status string. Reading status for the
    // word "failed" meant a failure with any other wording looked like a
    // success, and a ring that was not connected looked like one too.
    final result = await widget.controller.renameRing(_name);
    if (!mounted) return;
    setState(() {
      _nameBusy = false;
      _nameError = result.successful ? null : result.message;
      _renameFailed = !result.successful;
    });
    if (result.successful) _next();
  }

  /// Leaves the ring called whatever it is already called.
  ///
  /// The name is a convenience, not a requirement — nothing else in setup
  /// depends on it — so a ring that will not accept one must not be able to
  /// hold a person on the first screen of a flow they cannot back out of.
  void _skipRename() {
    setState(() {
      _nameError = null;
      _renameFailed = false;
    });
    _next();
  }

  Future<void> _onFinish() async {
    if (_finishBusy) return;
    setState(() => _finishBusy = true);
    await widget.controller.completeRingOnboarding(
      // Item 75/76: false where there is no foreground step, so the switch
      // that was never shown cannot stand for an answer — and so pairing
      // takes the branch that asks iOS for notification permission.
      enableForegroundService: _hasForegroundStep && _foregroundEnabled,
    );
    unawaited(_startMonitoring(widget.controller));
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  /// A ring that can measure on its own starts doing so without being asked
  /// about. It takes a few seconds, so setup does not wait, and only a ring
  /// that did not confirm is worth a word.
  static Future<void> _startMonitoring(RingController c) async {
    final result = await c.startHealthMonitoring();
    final context = vyanaNavigatorKey.currentContext;
    if (result == null || result.successful) return;
    if (context == null || !context.mounted) return;
    showVyanaSnackBar(
      context,
      message: '${result.message} Automatic monitoring is in You › Ring data.',
      success: false,
      duration: const Duration(seconds: 8),
    );
  }

  /// [box] shrinks with the space left for it — see the LayoutBuilder in
  /// build(). The three discs and the glyph keep their proportions.
  Widget _ringIcon(VyanaColors t, {double box = 132}) {
    final disc = box * 120 / 132;
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        final v = _pulseAnimation.value;
        final scale1 = 1.0 + (v - 0.96) * 3.0;
        final scale2 = 1.0 + (v - 0.96) * 5.0;
        final opacity1 = (0.18 - (v - 0.96) * 1.8).clamp(0.0, 1.0);
        final opacity2 = (0.10 - (v - 0.96) * 1.0).clamp(0.0, 1.0);
        return SizedBox(
          width: box,
          height: box,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: opacity2,
                child: Transform.scale(
                  scale: scale2,
                  child: Container(
                    width: disc,
                    height: disc,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: t.gold.withValues(alpha: 0.08),
                    ),
                  ),
                ),
              ),
              Opacity(
                opacity: opacity1,
                child: Transform.scale(
                  scale: scale1,
                  child: Container(
                    width: disc,
                    height: disc,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: t.gold.withValues(alpha: 0.14),
                    ),
                  ),
                ),
              ),
              Container(
                width: disc,
                height: disc,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: t.cardGradient,
                  border: Border.all(
                    color: t.gold.withValues(alpha: 0.25),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: t.gold.withValues(alpha: 0.18),
                      blurRadius: 28,
                      spreadRadius: 4,
                    ),
                    ...t.shadowSoft,
                  ],
                ),
                child: Center(
                  child: VyanaIcon(
                    'ring',
                    size: disc * 64 / 120,
                    color: t.gold,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _stepTitle(String title, VyanaColors t) {
    return Text(
      title,
      style: VyanaType.titleSerif.copyWith(
        color: t.text,
        fontSize: 28,
        height: 1.05,
      ),
      textAlign: TextAlign.center,
    );
  }

  Widget _stepCaption(String caption, VyanaColors t) {
    return Text(
      caption,
      style: VyanaType.body.copyWith(color: t.textSec, height: 1.5),
      textAlign: TextAlign.center,
    );
  }

  Widget _dots(int count, int active, VyanaColors t) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++) ...[
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            width: i == active ? 18 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: i == active ? t.gold : t.borderSoft,
              borderRadius: BorderRadius.circular(3.5),
            ),
          ),
          if (i < count - 1) const SizedBox(width: 6),
        ],
      ],
    );
  }

  Widget _continueButton(
    VyanaColors t,
    String label,
    VoidCallback? onTap, {
    bool busy = false,
  }) {
    return SizedBox(
      width: double.infinity,
      child: Cta(
        label: busy ? 'Working…' : label,
        icon: busy ? 'refresh' : 'chevR',
        onTap: busy ? null : onTap,
      ),
    );
  }

  Widget _buildRenameStep(VyanaColors t) {
    final suffix = widget.controller.ringNameSuffix;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepTitle('Name your ring', t),
        const SizedBox(height: 10),
        _stepCaption(
          'Give your ${widget.controller.ringKind.ringName} a friendly name. '
          '${_ring.storesName ? 'The last 4 characters of its identifier stay the same so you can always tell which ring it is.' : 'The name is kept in Vyana. The last 4 characters of its identifier tell you which ring it is.'}',
          t,
        ),
        const SizedBox(height: 28),
        Panel(
          pad: 0,
          radius: 22,
          child: TextField(
            controller: _nameController,
            style: VyanaType.body.copyWith(color: t.text),
            maxLength: kRingNameMaxLength,
            autofocus: true,
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: t.surface,
              labelText: 'Ring name',
              suffixText: '· $suffix',
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: t.gold, width: 1.5),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: t.vit('hr'), width: 1.5),
              ),
              labelStyle: VyanaType.label.copyWith(color: t.textMuted),
              floatingLabelStyle: VyanaType.label.copyWith(color: t.gold),
              suffixStyle: VyanaType.caption.copyWith(color: t.textMuted),
              errorStyle: VyanaType.caption.copyWith(color: t.vit('hr')),
              errorText: _nameError,
            ),
            onChanged: _validateName,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _onRenameContinue(),
          ),
        ),
      ],
    );
  }

  Widget _buildForegroundStep(VyanaColors t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepTitle('Keep Vyana running', t),
        const SizedBox(height: 10),
        _stepCaption(
          'A foreground notification keeps the ring connected and your vitals '
          'syncing in the background. You can change this later in You › Ring data.',
          t,
        ),
        const SizedBox(height: 24),
        Panel(
          pad: 14,
          grad: true,
          child: Row(
            children: [
              VyanaIconBadge(name: 'bell', color: t.gold),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Always-on service',
                      style: VyanaType.label.copyWith(color: t.text),
                    ),
                    Text(
                      'Android foreground notification',
                      style: VyanaType.caption.copyWith(
                        color: t.textSec,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              VSwitch(
                on: _foregroundEnabled,
                color: t.gold,
                onTap: () => setState(() => _foregroundEnabled = !_foregroundEnabled),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: t.bgGradient),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              // The note sits outside the LayoutBuilder so the ring art is
              // sized to the space left under it.
              child: Column(children: [
                const SetupChargerNote(),
                Expanded(child: LayoutBuilder(builder: (context, constraints) {
                final ringBox = onboardingRingBox(constraints.maxHeight);
                return Column(
                children: [
                  if (ringBox > 0) ...[
                    _ringIcon(t, box: ringBox),
                    SizedBox(height: ringBox >= 132 ? 28 : 14),
                  ] else
                    const SizedBox(height: 4),
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (p) => setState(() => _page = p),
                      // The PageView's height is whatever is left after the
                      // icon, dots and buttons, and on a 1080×1920 screen
                      // "Name your ring" is 115px taller than that once the
                      // keyboard halves the space. Each step
                      // scrolls rather than overflowing; the Expanded inside
                      // them are all in Rows, so vertical scrolling is safe.
                      children: [
                        for (final step in _steps)
                          SingleChildScrollView(
                            child: switch (step) {
                              _SetupStep.name => _buildRenameStep(t),
                              _SetupStep.background => _buildForegroundStep(t),
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_steps.length > 1) ...[
                    _dots(_steps.length, _page, t),
                    const SizedBox(height: 24),
                  ],
                  if (_step == _SetupStep.name)
                    _continueButton(
                      t,
                      _isLastStep ? "Let's Go!" : 'Continue',
                      _onRenameContinue,
                      busy: _nameBusy || _finishBusy,
                    )
                  else
                    _continueButton(t, "Let's Go!", _onFinish, busy: _finishBusy),
                  const SizedBox(height: 10),
                  // Item 60: setup cannot be backed out of (canPop is
                  // false), so a step that can fail needs a door. A ring
                  // that will not take a name keeps the one it has.
                  if (_step == _SetupStep.name && _renameFailed && !_nameBusy)
                    TextButton(
                      onPressed: _skipRename,
                      child: Text(
                        'Skip, keep current name',
                        style: VyanaType.label.copyWith(color: t.textSec),
                      ),
                    ),
                  if (_page > 0)
                    TextButton(
                      onPressed: () => _goTo(_page - 1),
                      child: Text(
                        'Back',
                        style: VyanaType.label.copyWith(color: t.textMuted),
                      ),
                    ),
                ],
                );
              })),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
