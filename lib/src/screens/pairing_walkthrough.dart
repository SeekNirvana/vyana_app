part of '../../main.dart';

/// Shown once on the first unpaired visit to the pairing screen.
const String kPairingWalkthroughSeenKey = 'vyana.pairing_walkthrough_seen_v1';

/// The three things that make a ring show up on the first scan. Wording
/// follows the website's Help page: red and green while charging, green only
/// once full, and lights that don't stay on mean the ring is off-centre.
const List<String> kPairingSteps = [
  'Put the ring in its charger',
  "Check the ring's lights stay on",
  'Keep it near your phone, then tap Scan',
];

/// The same steps for a paired ring that won't reconnect.
const List<String> kReconnectSteps = [
  'Put the ring in its charger',
  "Check the ring's lights stay on",
  'Keep it near your phone, then tap Reconnect',
];

/// The ring's green light in ring_charger.jpg, as a fraction of the photo.
const Alignment _kLedAlignment = Alignment(-0.155, 0.307);

/// Its red charging light, beside the green one.
const Alignment _kRedLedAlignment = Alignment(-0.1, 0.29);

/// A looping, step-by-step "how to pair" in a bottom sheet. [reconnecting]
/// words it for a paired ring that won't connect.
Future<void> showPairingWalkthrough(
  BuildContext context, {
  bool reconnecting = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.fromLTRB(
        16, 0, 16, 16 + MediaQuery.paddingOf(sheetContext).bottom,
      ),
      child: Panel(
        pad: 18,
        child: PairingWalkthrough(reconnecting: reconnecting),
      ),
    ),
  );
}

/// Which step [t] (0–1 through one loop) is showing.
int pairingStepAt(double t) => (t * kPairingSteps.length).floor().clamp(0, 2);

class PairingWalkthrough extends StatefulWidget {
  const PairingWalkthrough({super.key, this.reconnecting = false});

  final bool reconnecting;

  @override
  State<PairingWalkthrough> createState() => _PairingWalkthroughState();
}

class _PairingWalkthroughState extends State<PairingWalkthrough>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 10500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion: hold on the ring in its charger with its lights on.
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _loop
        ..stop()
        ..value = 0.5;
    } else if (!_loop.isAnimating) {
      unawaited(_loop.repeat());
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final still = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final steps = widget.reconnecting ? kReconnectSteps : kPairingSteps;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MonoEyebrow(widget.reconnecting ? 'HOW TO CONNECT' : 'HOW TO PAIR',
            size: 9),
        const SizedBox(height: 6),
        Text(
          'Ring in its charger, lights on',
          style: VyanaType.titleSerif.copyWith(color: t.text, fontSize: 21),
        ),
        const SizedBox(height: 14),
        Semantics(
          image: true,
          label: 'The ring goes into its charger, its red and green lights '
              'come on, and the phone finds it.',
          child: ExcludeSemantics(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: AnimatedBuilder(
                      animation: _loop,
                      builder: (context, _) => _Stage(t: _loop.value),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        AnimatedBuilder(
          animation: _loop,
          builder: (context, _) {
            final active = still ? -1 : pairingStepAt(_loop.value);
            return Column(
              children: [
                for (var i = 0; i < steps.length; i++)
                  _StepRow(
                    number: i + 1,
                    text: steps[i],
                    active: still || i == active,
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          "Lights not staying on? Lift the ring and set it down again, "
          'centred on the charger.',
          style: VyanaType.caption.copyWith(color: t.textSec, height: 1.4),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: Cta(label: 'Got it', onTap: () => Navigator.of(context).pop()),
        ),
      ],
    );
  }
}

/// One frame of the loop: the ring drops into the charger, its lights glow,
/// then signal waves go out to the phone.
class _Stage extends StatelessWidget {
  const _Stage({required this.t});

  final double t;

  static double _seg(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final green = context.vyana.green;
    // Step 1: the ring falls and shrinks; the charger photo fades in under it.
    final drop = Curves.easeInOutCubic.transform(_seg(t, 0.03, 0.24));
    final ringIn = _seg(t, 0.0, 0.04);
    final ringOut = 1 - _seg(t, 0.22, 0.29);
    final charger = _seg(t, 0.2, 0.3) * (1 - _seg(t, 0.95, 1.0));
    // Step 2: lean in on the light. Step 3: back out for the signal.
    final zoom = 1 +
        0.35 * Curves.easeInOut.transform(_seg(t, 0.36, 0.46)) -
        0.35 * Curves.easeInOut.transform(_seg(t, 0.64, 0.72));
    final ledOn = _seg(t, 0.3, 0.36) * (1 - _seg(t, 0.95, 1.0));
    final pulse = 0.65 + 0.35 * math.sin(t * math.pi * 2 * 9);
    final redPulse = 0.75 + 0.25 * math.sin(t * math.pi * 2 * 9 + math.pi);
    final waves = t >= 0.7 && t < 0.95 ? (t - 0.7) / 0.25 : null;

    return ColoredBox(
      color: const Color(0xFF16171B),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Transform.scale(
            scale: zoom,
            alignment: _kLedAlignment,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(
                  opacity: charger,
                  child: Image.asset('assets/ring_images/ring_charger.jpg',
                      fit: BoxFit.cover),
                ),
                if (ledOn > 0) ...[
                  _Glow(
                    at: _kRedLedAlignment,
                    size: 0.12,
                    color: const Color(0xFFFF3B30),
                    alpha: 0.9 * ledOn * redPulse,
                  ),
                  // The photo only has the green dot, so the red one is drawn.
                  Align(
                    alignment: _kRedLedAlignment,
                    child: FractionallySizedBox(
                      widthFactor: 0.022,
                      heightFactor: 0.022,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFFF4A3D)
                              .withValues(alpha: ledOn),
                        ),
                      ),
                    ),
                  ),
                  _Glow(
                    at: _kLedAlignment,
                    size: 0.16,
                    color: green,
                    alpha: 0.9 * ledOn * pulse,
                  ),
                ],
              ],
            ),
          ),
          if (waves != null)
            for (var i = 0; i < 3; i++)
              _Wave(
                progress: ((waves * 1.6) - i * 0.3).clamp(0.0, 1.0),
                color: green,
              ),
          if (ringOut > 0)
            Align(
              alignment: Alignment(0, -0.9 + 1.0 * drop),
              child: Opacity(
                opacity: ringIn * ringOut,
                child: Transform.rotate(
                  angle: -0.25 * (1 - drop),
                  child: FractionallySizedBox(
                    widthFactor: 0.62 - 0.3 * drop,
                    child: Image.asset('assets/ring_images/ring_tilted.png'),
                  ),
                ),
              ),
            ),
          if (waves != null)
            Positioned(
              right: 14,
              top: 14,
              child: Opacity(
                opacity: _seg(t, 0.72, 0.78),
                child: VyanaIconBadge(
                  name: 'bluetooth',
                  color: green,
                  size: 36,
                  iconSize: 18,
                  borderRadius: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One of the ring's lights, glowing.
class _Glow extends StatelessWidget {
  const _Glow({
    required this.at,
    required this.size,
    required this.color,
    required this.alpha,
  });

  final Alignment at;
  final double size;
  final Color color;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: at,
      child: FractionallySizedBox(
        widthFactor: size,
        heightFactor: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: 0),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A ring of signal spreading out from the ring's lights.
class _Wave extends StatelessWidget {
  const _Wave({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (progress <= 0 || progress >= 1) return const SizedBox.shrink();
    return Align(
      alignment: _kLedAlignment,
      child: FractionallySizedBox(
        widthFactor: 0.15 + 0.85 * progress,
        heightFactor: 0.15 + 0.85 * progress,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: color.withValues(alpha: 0.8 * (1 - progress)),
              width: 2,
            ),
          ),
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.number,
    required this.text,
    required this.active,
  });

  final int number;
  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final c = active ? t.green : t.textMuted;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 250),
      opacity: active ? 1 : 0.55,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: c, width: 1.5),
              ),
              child: Text('$number',
                  style: VyanaType.mono10.copyWith(color: c)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text,
                  style: VyanaType.bodySm.copyWith(color: t.text)),
            ),
          ],
        ),
      ),
    );
  }
}
