part of '../../main.dart';

// Item 143: the first-open tour, and You → Help. Copy is from the
// "Vyana Welcome Tour" page in the SeekNirvana Vyana design project.

const String kHelpUrl = 'https://seeknirvana.com/help?utm_source=vyana_app';

/// Set when the tour first runs, so it runs once per install.
const String kWelcomeTourSeenKey = 'vyana.welcome_tour_seen_v1';

/// How screen 1–3 was left.
enum WelcomeTourExit { profile, restore }

/// True from the first screen of the first-open flow until Home: the tour,
/// the profile, pairing and the ring's setup all show [SetupChargerNote].
final ValueNotifier<bool> firstSetupActive = ValueNotifier(false);

/// The whole first-open flow: screens 1–3, then the profile editor (4), the
/// cycle sheet for women as before, then "Let's begin!" (5).
Future<void> runWelcomeTour(BuildContext context, WidgetRef ref) async {
  firstSetupActive.value = true;
  try {
    await _runWelcomeTourSteps(context, ref);
  } finally {
    // Every way out of the flow ends on Home (the ring's setup pops to it).
    firstSetupActive.value = false;
  }
}

Future<void> _runWelcomeTourSteps(BuildContext context, WidgetRef ref) async {
  final nav = Navigator.of(context);
  final exit = await nav.push<WelcomeTourExit>(
    MaterialPageRoute(builder: (_) => const WelcomeTourScreen()),
  );
  if (!context.mounted) return;
  if (exit == WelcomeTourExit.restore) {
    // A restore brings the profile with it.
    if (await runRestoreFlow(context, ref)) return;
    if (!context.mounted) return;
  }
  final offerCycle = await nav.push<bool>(
    MaterialPageRoute(builder: (_) => const ProfileEditorScreen(inTour: true)),
  );
  if (!context.mounted) return;
  if (offerCycle == true) {
    await offerCycleTracking(context);
    if (!context.mounted) return;
  }
  final pair = await nav.push<bool>(
    MaterialPageRoute(builder: (_) => const LetsBeginScreen()),
  );
  if (pair == true && context.mounted) {
    await openScanner(context, ref.read(ringControllerProvider));
  }
}

/// You → Welcome tour: the three app screens again.
Future<void> replayWelcomeTour(BuildContext context) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const WelcomeTourScreen(replay: true)),
    );

/// You → Help: the guide on the website.
Future<void> openHelpGuide(BuildContext context) async {
  if (!await launchUrl(Uri.parse(kHelpUrl),
      mode: LaunchMode.externalApplication)) {
    if (!context.mounted) return;
    showVyanaSnackBar(context, message: 'Could not open $kHelpUrl', icon: 'alert');
  }
}

/// Screens 1–3. [replay] is the You → Welcome tour version: no restore, and
/// leaving it just closes it.
class WelcomeTourScreen extends StatefulWidget {
  const WelcomeTourScreen({super.key, this.replay = false});
  final bool replay;

  @override
  State<WelcomeTourScreen> createState() => _WelcomeTourScreenState();
}

class _WelcomeTourScreenState extends State<WelcomeTourScreen> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _leave([WelcomeTourExit exit = WelcomeTourExit.profile]) =>
      Navigator.of(context).pop(widget.replay ? null : exit);

  void _next() {
    if (_page == 2) return _leave();
    _pages.nextPage(
        duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return _TourFrame(
      step: '${_page + 1} OF ${widget.replay ? 3 : 5}',
      onSkip: _leave,
      footer: [
        Cta(label: _page == 0 ? 'Get started' : 'Next', onTap: _next),
        if (_page == 0 && !widget.replay) ...[
          const SizedBox(height: 12),
          Center(
            child: GestureDetector(
              onTap: () => _leave(WelcomeTourExit.restore),
              child: Text.rich(
                TextSpan(
                  text: 'I have a backup · ',
                  style: VyanaType.bodySm.copyWith(color: t.textSec),
                  children: [
                    TextSpan(
                      text: 'Restore',
                      style: VyanaType.label.copyWith(color: t.green),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
      child: PageView(
        controller: _pages,
        onPageChanged: (i) => setState(() => _page = i),
        children: const [_TourWelcome(), _TourRing(), _TourApp()],
      ),
    );
  }
}

class _TourWelcome extends StatelessWidget {
  const _TourWelcome();

  @override
  Widget build(BuildContext context) {
    return const _TourPage(
      eyebrow: 'WELCOME',
      title: 'Welcome to Vyana',
      body: "We're so glad you're here. Welcome to health as the new normal: "
          'living long and well, with your data in your own hands.',
      points: [
        _TourPoint('lock', [('Your data stays on this phone', true), (', not in a cloud.', false)]),
        _TourPoint('db', [('Back it up in ', false), ('You → Your data', true), ('. Deleting the app deletes it.', false)]),
        _TourPoint('info', [('This tour and the full guide are always in ', false), ('You → Help', true), ('.', false)]),
      ],
    );
  }
}

class _TourRing extends StatelessWidget {
  const _TourRing();

  @override
  Widget build(BuildContext context) {
    return _TourPage(
      top: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Image.asset('assets/ring_images/ring_case.png',
            height: 180, width: double.infinity, fit: BoxFit.cover),
      ),
      eyebrow: 'YOUR RING',
      title: 'Wear it snug, day and night',
      body: 'The ring can only read what it can feel.',
      points: const [
        _TourPoint('ring', [('Snug, so it can read you well. The ', false), ('index finger', true), (' usually fits best.', false)]),
        _TourPoint('moon', [('Keep it on', true), (' in bed, the shower and the pool: sleep is half your morning read.', false)]),
        _TourPoint('batteryCharging', [
          ('To charge', true),
          (' (about an hour, every few days): metal contacts facing down, '
              'centred on the charger, then close the lid. Check that Home says '
              '“on the charger”.', false),
        ]),
      ],
    );
  }
}

class _TourApp extends StatelessWidget {
  const _TourApp();

  static const _rows = [
    ('home', 'Home', 'Your readiness each morning and one suggested practice'),
    ('stats', 'Metrics', 'Every reading and its trend, against your normal'),
    ('lotus', 'Practice', 'Movement, mindfulness and wellness'),
    ('book', 'Journal', 'Dreams, reflections, ideas and meals'),
    ('user', 'You', 'Settings, backup and help'),
    ('sparkles', 'Ask Nova', 'Your private guide, on every screen'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return _TourPage(
      eyebrow: 'THE APP',
      title: 'Five tabs and a guide',
      body: 'Everything has one place. And your private guide, Nova, is on '
          'every screen: download her once (2.6 GB) from the Ask Nova button.',
      extra: [
        for (final (icon, name, line) in _rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                VyanaIcon(icon, size: 20, color: t.green),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(TextSpan(
                    text: '$name  ',
                    style: VyanaType.label.copyWith(color: t.text),
                    children: [
                      TextSpan(
                          text: line,
                          style: VyanaType.bodySm.copyWith(color: t.textSec)),
                    ],
                  )),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Screen 5. Pops true for Pair my ring, so the flow opens pairing from a
/// context that is still there.
class LetsBeginScreen extends StatelessWidget {
  const LetsBeginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return _TourFrame(
      step: '5 OF 5',
      footer: [
        Cta(label: 'Pair my ring', icon: 'bluetooth',
            onTap: () => Navigator.of(context).pop(true)),
        const SizedBox(height: 10),
        Cta(label: 'Later', solid: false,
            onTap: () => Navigator.of(context).pop(false)),
        const SizedBox(height: 12),
        Center(
          child: GestureDetector(
            onTap: () => openRingOrder(context),
            child: Text.rich(TextSpan(
              text: 'No ring yet? ',
              style: VyanaType.bodySm.copyWith(color: t.textSec),
              children: [
                TextSpan(
                    text: 'Order one',
                    style: VyanaType.label.copyWith(color: t.green)),
              ],
            )),
          ),
        ),
      ],
      child: const _TourPage(
        eyebrow: 'LAST STEP',
        title: "Let's begin!",
        body: 'Pair your ring and wear it tonight. Tomorrow morning, your '
            'first read is waiting for you.',
        points: [
          _TourPoint('bluetooth', [('Put your ring on its charger', true), (' and keep it there while you pair. Bluetooth on, ring close to your phone.', false)]),
          _TourPoint('settings', [('Name it.', true), (' If it can check your vitals by itself, Vyana turns that on.', false)]),
          _TourPoint('repeat', [('See this tour again in ', false), ('You → Help', true), ('.', false)]),
        ],
      ),
    );
  }
}

/// "Keep your ring on its charger" at the top of every first-open screen,
/// and nothing anywhere else (not on the You → Welcome tour replay either).
class SetupChargerNote extends StatelessWidget {
  const SetupChargerNote({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return ValueListenableBuilder<bool>(
      valueListenable: firstSetupActive,
      builder: (context, active, _) => !active
          ? const SizedBox.shrink()
          : Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: t.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  VyanaIcon('batteryCharging', size: 18, color: t.green),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Keep your ring on its charger until setup is done.',
                      style: VyanaType.bodySm.copyWith(color: t.text),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Step counter and Skip on top, the page, the buttons at the bottom.
class _TourFrame extends StatelessWidget {
  const _TourFrame({
    required this.step,
    required this.child,
    required this.footer,
    this.onSkip,
  });

  final String step;
  final Widget child;
  final List<Widget> footer;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Row(
                  children: [
                    Text(step, style: VyanaType.mono10.copyWith(color: t.textMuted)),
                    const Spacer(),
                    if (onSkip != null)
                      GestureDetector(
                        onTap: onSkip,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text('Skip',
                              style: VyanaType.label.copyWith(color: t.textSec)),
                        ),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: SetupChargerNote(),
              ),
              Expanded(child: child),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: footer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TourPage extends StatelessWidget {
  const _TourPage({
    required this.eyebrow,
    required this.title,
    required this.body,
    this.points = const [],
    this.extra = const [],
    this.top,
  });

  final String eyebrow;
  final String title;
  final String body;
  final List<_TourPoint> points;
  final List<Widget> extra;
  final Widget? top;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      children: [
        if (top != null) ...[top!, const SizedBox(height: 20)],
        Text(eyebrow, style: VyanaType.eyebrow.copyWith(color: t.gold)),
        const SizedBox(height: 6),
        Text(title,
            style: VyanaType.titleSerif.copyWith(color: t.text, fontSize: 28)),
        const SizedBox(height: 10),
        Text(body,
            style: VyanaType.body.copyWith(color: t.textSec, height: 1.45)),
        const SizedBox(height: 20),
        ...points,
        ...extra,
      ],
    );
  }
}

/// One line with an icon; each part is (text, bold).
class _TourPoint extends StatelessWidget {
  const _TourPoint(this.icon, this.parts);
  final String icon;
  final List<(String, bool)> parts;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final base = VyanaType.bodySm.copyWith(color: t.textSec, height: 1.45);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VyanaIcon(icon, size: 20, color: t.green),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(TextSpan(children: [
              for (final (text, bold) in parts)
                TextSpan(
                  text: text,
                  style: bold
                      ? base.copyWith(color: t.text, fontWeight: FontWeight.w700)
                      : base,
                ),
            ])),
          ),
        ],
      ),
    );
  }
}
