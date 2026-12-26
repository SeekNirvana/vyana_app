part of '../../main.dart';

/// The active bottom-tab index. Screens use this to switch tabs
/// (e.g. Home's "Choose a practice" jumps to the Practice tab).
final tabIndexProvider = StateProvider<int>((_) => 0);

/// Root navigation shell: Home · Metrics · Practice · Journal · You — five
/// identical tab items (Practice sits centre for thumb reach) and Nova as a
/// right-aligned pill above the nav on every tab. Pushed sub-screens (scan, measurements, session,
/// editors, Nova's chat) use the root navigator and cover the bar.
class VyanaShell extends ConsumerStatefulWidget {
  const VyanaShell({super.key});

  @override
  ConsumerState<VyanaShell> createState() => _VyanaShellState();
}

class _VyanaShellState extends ConsumerState<VyanaShell>
    with WidgetsBindingObserver {
  bool _profilePromptShown = false;

  StreamSubscription<Uri?>? _widgetClickSub;

  static const _tabs = <Widget>[
    HomeScreen(),
    MetricsScreen(),
    PracticeScreen(),
    JournalScreen(),
    YouScreen(),
  ];

  /// Tab indices, so screens deep-link by name rather than by number.
  static const homeTab = 0;
  static const metricsTab = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Item 66: WalletConnect is deliberately *not* started here. Launching
    // the app used to initialise Reown on every non-Solana phone, which
    // opened relay connections, fetched the wallet directory and asked
    // Reown's API whether to send analytics — telling it the project id and
    // this phone's IP before anyone had been near the Wallet screen, while
    // the privacy screen said it happens "only if you connect".
    //
    // The Wallet screen initialises it when it opens, which is the moment
    // the person asked for it. Nothing else needs it: a connected address
    // is read back from preferences by the wallet controller, not from a
    // live session, and since item 61 buying a ring is a browser handoff
    // to the website that touches no wallet at all.
    _listenForWidgetLaunch();
    _listenToRing();
    // Item 108: on Android the weekly backup also runs from the background
    // service's heartbeat, which reaches this isolate every sync interval
    // while the service keeps the process alive, so a week passes without
    // the app having to be opened. It is a check on preferences until one
    // is due. iPhone has no such service and runs it on launch.
    if (Platform.isAndroid) {
      FlutterForegroundTask.addTaskDataCallback(_onServiceTick);
    }
  }

  void _onServiceTick(Object data) {
    if (data != kRingForegroundSyncTick || !mounted) return;
    unawaited(_runWeeklyBackupIfDue());
  }

  /// The action home-screen widget launches Vyana with a deep link; when we see
  /// it (either on cold start or while running) we jump to Home and kick off a
  /// hands-off Monitor-all-vitals run.
  void _listenForWidgetLaunch() {
    _widgetClickSub = HomeWidgetService.instance.clicks.listen(
      _handleWidgetUri,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final uri = await HomeWidgetService.instance.initialLaunchUri();
      _handleWidgetUri(uri);
      unawaited(_runWeeklyBackupIfDue());
      // Item 79: one reminder is scheduled at a time, and it was only
      // re-armed by finishing a session or opening My week. Someone who did
      // neither — which is to say, someone the reminder was for — got one
      // and then silence. Launching re-arms it, so every planned day keeps
      // its reminder whether or not the plan screen is ever opened again.
      if (!mounted) return;
      unawaited(
        ref.read(weeklyPlanReminderProvider.notifier).reschedule(),
      );
    });
  }

  /// Item 53: the weekly backup, when it is on and one is due.
  ///
  /// On launch, and (item 108) on Android also on the background service's
  /// heartbeat. Not a separate scheduled job: WorkManager and iOS
  /// background refresh both run too unreliably to be the only chance a
  /// backup gets.
  Future<void> _runWeeklyBackupIfDue() async {
    try {
      final info = await PackageInfo.fromPlatform();
      await ref
          .read(backupServiceProvider)
          .runAutoBackupIfDue(appVersion: info.version);
    } on Object catch (error) {
      debugPrint('[Backup] weekly check failed: $error');
    }
  }

  /// What the ring and its mic have to say, on whichever screen is open.
  void _listenToRing() {
    _ringVoice.addListener(_openChatForRing);
    _ringSubs
      ..add(_ringVoice.notices.listen((notice) {
        if (!mounted) return;
        showVyanaSnackBar(
          context,
          message: notice.text,
          icon: 'mic',
          success: notice.success,
          duration: Duration(seconds: notice.lasting ? 90 : 5),
        );
      }))
      ..add(ref
          .read(ringControllerProvider)
          .repo
          .pairingPrompts
          .listen((state) {
        final message = switch (state) {
          SvaraPairing.requested =>
            // Many phones ask with a notification only, and drop the request
            // after 30 seconds.
            'Your phone is asking to pair with the ring. Tap Pair. If you '
                'do not see it, swipe down from the top for the notification.',
          SvaraPairing.refused =>
            'Not paired in Bluetooth settings, so the ring may disconnect now '
                'and then. Tap Pair when your phone asks again.',
          SvaraPairing.paired || SvaraPairing.notNeeded => null,
        };
        if (!mounted) return;
        if (message == null) {
          if (_pairingPromptShown) {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
          }
          _pairingPromptShown = false;
          return;
        }
        _pairingPromptShown = state == SvaraPairing.requested;
        showVyanaSnackBar(
          context,
          message: message,
          icon: 'bluetooth',
          duration: Duration(seconds: _pairingPromptShown ? 28 : 8),
        );
      }));
  }

  late final RingVoiceController _ringVoice = ref.read(ringVoiceProvider);
  final List<StreamSubscription<dynamic>> _ringSubs = [];
  bool _pairingPromptShown = false;

  /// A question for Nova opens her chat, unless it is open and takes it.
  void _openChatForRing() {
    final navigator = vyanaNavigatorKey.currentState;
    if (_ringVoice.question == null ||
        _ringVoice.openChats > 0 ||
        navigator == null) {
      return;
    }
    // Counted from now: the screen itself is built a frame later.
    _ringVoice.openChats += 1;
    unawaited(navigator.push<void>(
      MaterialPageRoute(builder: (_) => const GuideChatScreen()),
    ));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ringVoice.openChats -= 1;
    });
  }

  void _handleWidgetUri(Uri? uri) {
    if (!mounted) return;
    if (!HomeWidgetService.instance.isMonitorAllUri(uri)) return;
    ref.read(tabIndexProvider.notifier).state = 0;
    unawaited(ref.read(ringControllerProvider).runAllVitals());
  }

  void _showProfileLaunchSheet() {
    if (!mounted || _profilePromptShown) return;
    _profilePromptShown = true;
    unawaited(_offerRestoreThenProfile());
  }

  /// Item 143: a new install gets the welcome tour once. It replaces the
  /// restore and "Set up profile" sheets: restore is a link on its first
  /// screen, and the profile form is its fourth step.
  Future<void> _offerRestoreThenProfile() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || (prefs.getBool(kWelcomeTourSeenKey) ?? false)) return;
    await prefs.setBool(kWelcomeTourSeenKey, true);
    if (!mounted) return;
    await runWelcomeTour(context, ref);
  }

  @override
  void dispose() {
    _widgetClickSub?.cancel();
    _ringVoice.removeListener(_openChatForRing);
    for (final sub in _ringSubs) {
      sub.cancel();
    }
    if (Platform.isAndroid) {
      FlutterForegroundTask.removeTaskDataCallback(_onServiceTick);
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(ringControllerProvider).onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<UserProfile>>(userProfileProvider, (previous, next) {
      next.whenData((profile) {
        if (!_profilePromptShown && !profile.isWellnessReady) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _showProfileLaunchSheet();
          });
          return;
        }
        // §14b's cycle offer used to live here. Bug 35: from the shell it
        // opened on the root navigator *above* the profile editor that had
        // just set the gender, and the editor's own pop on save closed it
        // again at once — after which _cycleSheetShown blocked it for the
        // rest of the session. It is now offered by the editor itself, once
        // the editor has closed (see ProfileEditorScreen._save).
      });
    });

    // Push-worthy ring alerts (offline, stale, low battery, health) — evaluated
    // whenever the ring controller changes; each fires at most once per episode.
    ref.listen<RingController>(ringControllerProvider, (_, c) {
      unawaited(ref.read(ringAlertServiceProvider).evaluate(c));
      // §14: the learning phase counts from the oldest day the ring actually
      // covers, and the sleep score's duration target follows the user's own
      // nights once they have said a shorter night leaves them rested.
      final nights = c.history.sleepNights;
      if (nights.isNotEmpty) {
        final baselines = ref.read(personalBaselinesProvider.notifier);
        unawaited(baselines.noteDataStart(nights.last.day));
        final usable = averageableNights(nights, history: c.history);
        baselines.applySleepTarget([
          for (final n in usable.take(14)) n.breakdown.asleepSeconds,
        ]);
        // Bug 22 (3): readiness measures HRV against the same base the HRV
        // row does, so the score and the row can never disagree.
        final hrvPoints = vitalHistoryPoints(c.history, VitalsMetricKind.hrv);
        baselines.applyReadinessHrvRange([
          for (final n in usable.take(kBaselineWindowDays))
            ?hrvForDay(hrvPoints: hrvPoints, night: n)?.toDouble(),
        ]);
      }
    });

    // Item 129: a snack bar belongs to the screen that showed it. The
    // messenger is app-wide, so without this "Skipped for today · Undo"
    // came along to Metrics.
    ref.listen<int>(tabIndexProvider, (previous, next) {
      if (previous != next) {
        ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      }
    });

    final t = context.vyana;
    final index = ref.watch(tabIndexProvider);
    final ring = ref.watch(ringControllerProvider);
    final sessionRecording = ref.watch(sessionControllerProvider).active;
    // On Home the stale banner takes the pill's place above the nav, so the
    // user can fix the ring where they noticed it; elsewhere Nova stays.
    // Bug 48: the connecting state keeps the banner's slot, so the attempt
    // started from the banner stays visible while it runs rather than
    // snapping back to the Nova pill.
    final showHomeBanner =
        index == homeTab &&
        const {
          RingUiState.stale,
          RingUiState.disconnected,
          RingUiState.connecting,
          // The radio being off belongs here most of all: it is the one of
          // these the user can fix in a single tap, and leaving it out left
          // the banner written and never shown on the screen it was for.
          RingUiState.bluetoothOff,
        }.contains(ringUiStateOf(ring));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        unawaited(
          confirmExitVyanaApp(context, sessionRecording: sessionRecording),
        );
      },
      child: Scaffold(
        extendBody: true,
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: t.bgGradient),
          child: SafeArea(
            bottom: false,
            child: IndexedStack(index: index, children: _tabs),
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Right edge flush with the content's 16px margin; 14px of air
            // above the nav so the pill never reads as part of it.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: showHomeBanner
                  ? RingStaleBanner(controller: ring)
                  : const NovaPill(),
            ),
            const SessionResumeBar(),
            VTabBar(
              active: index,
              onTap: (i) => ref.read(tabIndexProvider.notifier).state = i,
            ),
          ],
        ),
      ),
    );
  }
}

/// Persistent "session in progress" bar shown above the tab bar whenever a
/// session is recording; tap to jump back into the live session screen.
class SessionResumeBar extends ConsumerWidget {
  const SessionResumeBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final session = ref.watch(sessionControllerProvider);
    if (!session.active) return const SizedBox.shrink();
    final a = session.activity;
    final ac = a == null ? t.green : t.vit(a.accent);
    // §5: the same trigger that fires the push shows a banner here, so the
    // question is answerable without leaving the app.
    if (session.looksForgotten) {
      final settled = session.hrSettledAt;
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: t.gold.withValues(alpha: t.isDark ? 0.16 : 0.1),
          border: Border(
            top: BorderSide(color: t.gold.withValues(alpha: 0.4)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Still on your ${(a?.name ?? 'session').toLowerCase()}?',
              style: VyanaType.label.copyWith(color: t.text),
            ),
            const SizedBox(height: 2),
            Text(
              settled == null
                  ? 'It has been running longer than usual.'
                  : 'Your heart rate settled '
                      '${DateTime.now().difference(settled).inMinutes} '
                      'minutes ago.',
              style: VyanaType.caption.copyWith(color: t.textSec, fontSize: 13),
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                BorderedPill(
                  label: settled == null
                      ? 'End it'
                      : 'End at '
                          '${settled.hour.toString().padLeft(2, '0')}:'
                          '${settled.minute.toString().padLeft(2, '0')}',
                  color: t.gold,
                  onTap: () => unawaited(session.endAtSettled()),
                ),
                BorderedPill(
                  label: 'Still going',
                  onTap: session.snoozeForgotten,
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            // Item 85 (h): named, so the post-session history button can
            // pop past it and no further.
            settings: const RouteSettings(name: kLiveSessionRouteName),
            builder: (_) => const LiveSessionScreen(),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: ac.withValues(alpha: t.isDark ? 0.18 : 0.12),
            border: Border(top: BorderSide(color: ac.withValues(alpha: 0.4))),
          ),
          child: Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: session.paused ? t.gold : ac,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${a?.name ?? 'Session'} · ${session.paused ? 'paused' : 'recording'} '
                  '${_fmtDuration(session.elapsed)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyanaType.label.copyWith(color: t.text),
                ),
              ),
              Text('Resume', style: VyanaType.label.copyWith(color: ac)),
              const SizedBox(width: 6),
              VyanaIcon('chevR', size: 16, color: ac),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabItem {
  const _TabItem(this.icon, this.label);
  final String icon;
  final String label;
}

class VTabBar extends StatelessWidget {
  const VTabBar({super.key, required this.active, required this.onTap});

  final int active;
  final ValueChanged<int> onTap;

  /// Practice glyph — the design uses the runner (`directions_run`); the
  /// meditation pose (`self_improvement`) reads as the whole catalogue rather
  /// than sport alone. Swap here.
  static const kPracticeTabIcon = 'meditate';

  static const _items = <_TabItem>[
    _TabItem('home', 'Home'),
    _TabItem('stats', 'Metrics'),
    _TabItem(kPracticeTabIcon, 'Practice'),
    _TabItem('book', 'Journal'),
    _TabItem('user', 'You'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    // Only the real bottom inset (gesture bar / home indicator) goes under the
    // items; phones with hardware buttons get the same 8px as the top.
    final inset = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.only(top: 8, bottom: 8 + inset),
      decoration: BoxDecoration(
        color: t.bg.withValues(alpha: 0.92),
        border: Border(top: BorderSide(color: t.borderSoft)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < _items.length; i++)
            Expanded(child: _buildItem(context, i, _items[i])),
        ],
      ),
    );
  }

  Widget _buildItem(BuildContext context, int i, _TabItem item) {
    final t = context.vyana;
    final on = active == i;
    // Five identical items: 36px icon box, 4px, label. Practice behaves like
    // the rest — green when selected, grey otherwise, no circle.
    return InkWell(
      onTap: () => onTap(i),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: VyanaIcon(
                  item.icon,
                  size: 24,
                  color: on ? t.green : t.textMuted,
                ),
              ),
            ),
            const SizedBox(height: 4),
            // Scales down rather than overflowing at very large text sizes.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                item.label,
                maxLines: 1,
                style: VyanaType.caption.copyWith(
                  fontSize: 12.5,
                  height: 1.1,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on ? t.green : t.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
