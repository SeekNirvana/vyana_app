part of '../../main.dart';

/// Kind-specific live-session bodies (M4). Each reads the shared
/// [SessionController] for elapsed/HR and adds its own guidance state
/// (breath phase, set/rest FSM, pose/round, safety timer). Decorative motion is
/// gated on the platform reduced-motion preference.

Widget liveSessionBody(SessionController controller, Color accent) {
  final kind = controller.activity?.kind ?? 'indoor';
  // §5 (12f) "On my own": no pacer, no orb, no guided sequence and no audio —
  // the plain count-up body, which is exactly what the mode promises. The
  // ring, its samples and the summary are untouched.
  if (controller.onMyOwn) {
    return IndoorBody(controller: controller, accent: accent);
  }
  // §5 (mock 12d): Gym is one practice with two modes. "Start and end" is
  // the default — nothing to tap during the session — and "Track sets & rest"
  // uses the set/rest timer body.
  if (kind == 'strength' && !controller.tracksSets) {
    return IndoorBody(controller: controller, accent: accent);
  }
  switch (kind) {
    case 'breath':
      return BreathBody(controller: controller, accent: accent);
    case 'audio':
      return AudioBody(controller: controller, accent: accent);
    case 'sequence':
      return SequenceBody(controller: controller, accent: accent);
    case 'strength':
      return StrengthBody(controller: controller, accent: accent);
    case 'recovery':
      return RecoveryBody(controller: controller, accent: accent);
    case 'gps':
      return GpsBody(controller: controller, accent: accent);
    case 'indoor':
    default:
      return IndoorBody(controller: controller, accent: accent);
  }
}

// ── Shared helpers ──────────────────────────────────────────────────────────

/// HR training zone 0–4 (Z1–Z5). -1 when unknown. Item 137: with an age,
/// bands at 60/70/80/90% of max HR = 208 − 0.7 × age (Z1 is everything under
/// 60%); without one, the fixed bands.
int hrZoneIndex(int? hr, {int? age}) {
  if (hr == null || hr <= 0) return -1;
  final List<double> upper;
  if (age != null && age > 0) {
    final maxHr = 208 - 0.7 * age;
    upper = [for (final f in const [0.6, 0.7, 0.8, 0.9]) maxHr * f];
  } else {
    upper = const [100, 120, 140, 160];
  }
  for (var i = 0; i < upper.length; i++) {
    if (hr < upper[i]) return i;
  }
  return 4;
}

const kZoneLabels = ['Z1 Easy', 'Z2 Steady', 'Z3 Aerobic', 'Z4 Hard', 'Z5 Max'];

class HrZoneBar extends StatelessWidget {
  const HrZoneBar({super.key, required this.hr, this.age});
  final int? hr;
  final int? age;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final zone = hrZoneIndex(hr, age: age);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < 5; i++)
              Expanded(
                child: Container(
                  height: 8,
                  margin: EdgeInsets.only(right: i == 4 ? 0 : 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    color: i <= zone && zone >= 0
                        ? t.hrZones[i]
                        : t.hrZones[i].withValues(alpha: 0.18),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          zone < 0 ? 'Waiting for heart rate…' : kZoneLabels[zone],
          style: VyanaType.caption.copyWith(
            color: zone < 0 ? t.textMuted : t.hrZones[zone],
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// The "Now HR" figure, or the last one with its age.
(String, String) _nowHr(int? hr, ({int bpm, Duration age})? stale) {
  if (hr != null) return ('$hr', 'Now HR');
  if (stale != null) return ('${stale.bpm}', readingAgeLabel(stale.age));
  return ('—', 'Now HR');
}

class LiveHrReadout extends StatelessWidget {
  const LiveHrReadout({
    super.key,
    required this.hr,
    this.stale,
    this.big = false,
  });

  /// The live reading, or null.
  final int? hr;

  /// Shown with its age while there is no live one.
  final ({int bpm, Duration age})? stale;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final old = hr == null ? stale : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        VyanaIcon('heart', size: big ? 22 : 16, color: t.vit('hr')),
        const SizedBox(width: 8),
        Text('${hr ?? old?.bpm ?? '—'}',
            style: VyanaType.titleSerif.copyWith(
                color: old == null ? t.text : t.textMuted,
                fontSize: big ? 40 : 24)),
        const SizedBox(width: 4),
        Text(old == null ? 'bpm' : 'bpm · ${readingAgeLabel(old.age)}', style: VyanaType.caption.copyWith(color: t.textMuted)),
      ],
    );
  }
}

class MetricTrio extends StatelessWidget {
  const MetricTrio({super.key, required this.items});
  final List<(String, String)> items; // (value, label)

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Row(
      children: [
        for (final it in items)
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.border),
              ),
              child: Column(
                children: [
                  Text(it.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyanaType.titleSerif.copyWith(
                          color: t.text, fontSize: 19)),
                  const SizedBox(height: 2),
                  Text(it.$2,
                      style: VyanaType.caption.copyWith(color: t.textSec)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

// ── Indoor (generic) ────────────────────────────────────────────────────────
class IndoorBody extends StatelessWidget {
  const IndoorBody({super.key, required this.controller, required this.accent});
  final SessionController controller;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final v = controller.heartRate;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(_fmtDuration(controller.elapsed),
              style: VyanaType.displaySerif.copyWith(
                  color: t.text, fontSize: 68, height: 1)),
          const SizedBox(height: 6),
          if (controller.hasHeartRate) ...[
            LiveHrReadout(
                hr: v, stale: controller.staleHeartRate, big: true),
            const SizedBox(height: 24),
            HrZoneBar(hr: v, age: controller.userAge),
            const SizedBox(height: 20),
          ],
          if (controller.hrSeries.length > 1)
            Sparkline(
              data: controller.hrSeries.map((e) => e.toDouble()).toList(),
              color: t.vit('hr'),
              width: MediaQuery.of(context).size.width - 64,
              height: 56,
            ),
          const SizedBox(height: 16),
          Text('${controller.sampleCount} samples',
              style: VyanaType.caption.copyWith(color: t.textMuted)),
        ],
      ),
    );
  }
}

// ── GPS (outdoor) — live map, route polyline, pace & HR ─────────────────────

/// Softens OSM's light tiles into the app's twilight palette in dark mode.
const _darkTileMatrix = <double>[
  -0.86, 0, 0, 0, 238,
  0, -0.86, 0, 0, 244,
  0, 0, -0.86, 0, 240,
  0, 0, 0, 1, 0,
];

class GpsBody extends StatefulWidget {
  const GpsBody({super.key, required this.controller, required this.accent});
  final SessionController controller;
  final Color accent;

  @override
  State<GpsBody> createState() => _GpsBodyState();
}

class _GpsBodyState extends State<GpsBody> {
  final MapController _map = MapController();
  bool _mapReady = false;

  /// Item 82: the map is off until asked for. Zoom-16 tiles of the live
  /// route were fetched from tile.openstreetmap.org the moment a session
  /// started, which tells a third party where someone is, every few
  /// seconds, as they move — and the privacy screen did not mention it.
  /// The route itself is drawn from the phone's own GPS either way; this is
  /// only about the imagery underneath it.
  bool _showMap = false;
  bool _follow = true;
  int _followedLen = 0;

  void _recenter() {
    final route = widget.controller.route;
    if (!_mapReady || route.isEmpty) return;
    _map.move(LatLng(route.last.lat, route.last.lng), 16);
    setState(() => _follow = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final c = widget.controller;
    final v = c.heartRate;
    final route = c.route;
    final km = c.distanceMeters / 1000;
    final avgPace = _paceLabel(c.elapsed, c.distanceMeters);
    final livePace = _livePaceLabel(c.currentSpeed) ?? avgPace;

    // Follow the runner: glide to the newest fix after this frame renders.
    if (_mapReady &&
        _follow &&
        route.isNotEmpty &&
        route.length != _followedLen) {
      _followedLen = route.length;
      final last = route.last;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_mapReady || !_follow) return;
        _map.move(LatLng(last.lat, last.lng), _map.camera.zoom);
      });
    }

    return Column(
      children: [
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: c.gpsPermissionDenied
                ? _GpsDeniedPanel(accent: widget.accent)
                : !_showMap
                    ? _MapOffPanel(
                        accent: widget.accent,
                        onShow: () => setState(() => _showMap = true),
                      )
                    : route.isEmpty
                    ? CustomPaint(
                        painter: _StripePainter(t.border, t.surface),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              VyanaIcon('mapPin', size: 26, color: t.textMuted),
                              const SizedBox(height: 8),
                              Text(
                                  '${c.gpsState.label ?? 'Finding GPS…'}'
                                  ' · keep the sky in view',
                                  style: VyanaType.caption
                                      .copyWith(color: t.textMuted)),
                            ],
                          ),
                        ),
                      )
                    : Stack(
                        children: [
                          FlutterMap(
                            mapController: _map,
                            options: MapOptions(
                              initialCenter:
                                  LatLng(route.last.lat, route.last.lng),
                              initialZoom: 16,
                              backgroundColor: t.surface,
                              interactionOptions: const InteractionOptions(
                                flags: InteractiveFlag.all &
                                    ~InteractiveFlag.rotate,
                              ),
                              onMapReady: () =>
                                  setState(() => _mapReady = true),
                              onPositionChanged: (camera, hasGesture) {
                                if (hasGesture && _follow) {
                                  setState(() => _follow = false);
                                }
                              },
                            ),
                            children: [
                              t.isDark
                                  ? ColorFiltered(
                                      colorFilter: const ColorFilter.matrix(
                                          _darkTileMatrix),
                                      child: _osmTiles(),
                                    )
                                  : _osmTiles(),
                              if (route.length >= 2)
                                PolylineLayer(
                                  polylines: [
                                    Polyline(
                                      points: [
                                        for (final p in route)
                                          LatLng(p.lat, p.lng),
                                      ],
                                      strokeWidth: 5,
                                      color: widget.accent,
                                      borderStrokeWidth: 2,
                                      borderColor:
                                          Colors.white.withValues(alpha: 0.75),
                                    ),
                                  ],
                                ),
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: LatLng(
                                        route.first.lat, route.first.lng),
                                    width: 14,
                                    height: 14,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: widget.accent
                                            .withValues(alpha: 0.55),
                                        border: Border.all(
                                            color: Colors.white, width: 2),
                                      ),
                                    ),
                                  ),
                                  Marker(
                                    point:
                                        LatLng(route.last.lat, route.last.lng),
                                    width: 18,
                                    height: 18,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: widget.accent,
                                        border: Border.all(
                                            color: Colors.white, width: 2.5),
                                        boxShadow: [
                                          BoxShadow(
                                            color: widget.accent
                                                .withValues(alpha: 0.55),
                                            blurRadius: 10,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Positioned(
                            left: 8,
                            bottom: 6,
                            child: Text('© OpenStreetMap',
                                style: VyanaType.mono10.copyWith(
                                  color: t.isDark
                                      ? Colors.white70
                                      : Colors.black54,
                                )),
                          ),
                          Positioned(
                            right: 10,
                            top: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: t.bg.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(100),
                                border: Border.all(color: t.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: c.hasGpsFix ? t.green : t.gold,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    c.hasGpsFix
                                        ? 'GPS · ${km.toStringAsFixed(2)} km'
                                        : (c.gpsState.label ?? 'GPS'),
                                    style: VyanaType.mono10
                                        .copyWith(color: t.text),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (!_follow)
                            Positioned(
                              right: 10,
                              bottom: 10,
                              child: IconBtn(
                                icon: 'mapPin',
                                active: true,
                                onTap: _recenter,
                              ),
                            ),
                        ],
                      ),
          ),
        ),
        // Pace and heart rate lead — the two numbers a runner glances at.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              _BigStat(
                value: livePace,
                unit: '/km',
                label: c.currentSpeed != null ? 'Pace · live' : 'Pace · avg',
                icon: 'gauge',
                accent: widget.accent,
              ),
              if (c.hasHeartRate) ...[
                const SizedBox(width: 8),
                _BigStat(
                  value: '${v ?? c.staleHeartRate?.bpm ?? '—'}',
                  unit: 'bpm',
                  label: switch (v == null ? c.staleHeartRate : null) {
                    null => 'Heart rate',
                    final old => 'Heart rate · ${readingAgeLabel(old.age)}',
                  },
                  icon: 'heart',
                  accent: context.vyana.vit('hr'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          // Bug 13(b): distance stays "—" until a fix we trust has arrived,
          // so a waiting session never looks like a broken one.
          child: MetricTrio(items: [
            (c.hasGpsFix ? km.toStringAsFixed(2) : '—', 'km'),
            c.sessionSteps != null
                ? ('${c.sessionSteps}', 'steps')
                : ('${c.elevationGain.round()}', 'elev gain m'),
            (_fmtDuration(c.elapsed), 'time'),
          ]),
        ),
        if (c.hasHeartRate) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: HrZoneBar(hr: v, age: c.userAge),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  static TileLayer _osmTiles() => TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'com.seeknirvana.vyana',
      );

  static String _paceLabel(Duration elapsed, double meters) {
    if (meters < 20) return '—';
    final secPerKm = elapsed.inSeconds / (meters / 1000);
    final m = secPerKm ~/ 60;
    final s = (secPerKm % 60).round();
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// Instantaneous pace from the GPS speed; null below walking pace so we
  /// fall back to the average.
  static String? _livePaceLabel(double? speedMs) {
    if (speedMs == null || speedMs < 0.5) return null;
    final secPerKm = 1000 / speedMs;
    if (secPerKm > 30 * 60) return null;
    final m = secPerKm ~/ 60;
    final s = (secPerKm % 60).round();
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// Large glanceable stat card used for pace and heart rate on the GPS body.
class _BigStat extends StatelessWidget {
  const _BigStat({
    required this.value,
    required this.unit,
    required this.label,
    required this.icon,
    required this.accent,
  });

  final String value;
  final String unit;
  final String label;
  final String icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VyanaType.titleSerif
                          .copyWith(color: t.text, fontSize: 30)),
                ),
                const SizedBox(width: 4),
                Text(unit,
                    style: VyanaType.caption.copyWith(color: t.textMuted)),
              ],
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                VyanaIcon(icon, size: 13, color: accent),
                const SizedBox(width: 5),
                Text(label,
                    style: VyanaType.caption.copyWith(color: t.textSec)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown in the map slot when location permission was declined mid-session.
/// What stands where the map goes until someone asks for it (item 82).
///
/// The session is recorded either way — distance, pace, elevation and the
/// route all come from the phone's own GPS. The only thing waiting on this
/// tap is the imagery, and the line says where that comes from, because
/// "show map" and "tell OpenStreetMap where I am" are the same tap and a
/// person should be able to tell.
class _MapOffPanel extends StatelessWidget {
  const _MapOffPanel({required this.accent, required this.onShow});

  final Color accent;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      color: t.surface,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          VyanaIcon('mapPin', size: 28, color: accent),
          const SizedBox(height: 12),
          Text(
            'Your route is being recorded',
            style: VyanaType.label.copyWith(color: t.text),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            'Map tiles load from OpenStreetMap, which means sending them '
            'roughly where you are. Distance, pace and the route itself do '
            'not need it.',
            style: VyanaType.caption.copyWith(color: t.textSec, height: 1.45),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Cta(label: 'Show map', icon: 'mapPin', onTap: onShow),
        ],
      ),
    );
  }
}

class _GpsDeniedPanel extends StatelessWidget {
  const _GpsDeniedPanel({required this.accent});
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      color: t.surface,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          VyanaIcon('mapPin', size: 28, color: accent),
          const SizedBox(height: 12),
          Text('Location is off',
              style: VyanaType.titleSerif.copyWith(color: t.text, fontSize: 20)),
          const SizedBox(height: 6),
          Text(
            'Allow location for Vyana to see your route, pace, and elevation. '
            'Heart rate keeps recording either way.',
            textAlign: TextAlign.center,
            style: VyanaType.bodySm.copyWith(color: t.textSec, height: 1.45),
          ),
          const SizedBox(height: 16),
          Cta(
            label: 'Open settings',
            icon: 'settings',
            solid: false,
            onTap: () => unawaited(Geolocator.openAppSettings()),
          ),
        ],
      ),
    );
  }
}

class _StripePainter extends CustomPainter {
  _StripePainter(this.line, this.bg);
  final Color line;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final paint = Paint()
      ..color = line.withValues(alpha: 0.5)
      ..strokeWidth = 1.5;
    for (var x = -size.height; x < size.width; x += 16) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_StripePainter old) => false;
}

// ── Strength (work/rest FSM) ─────────────────────────────────────────────────
class StrengthBody extends StatefulWidget {
  const StrengthBody({super.key, required this.controller, required this.accent});
  final SessionController controller;
  final Color accent;

  @override
  State<StrengthBody> createState() => _StrengthBodyState();
}

class _StrengthBodyState extends State<StrengthBody> {
  static const _restSeconds = 60;
  bool _resting = false;
  int _sets = 0;
  int _restRemaining = _restSeconds;
  int? _hrAtSetEnd;
  int? _hrRecovered;
  Timer? _restTimer;

  @override
  void dispose() {
    _restTimer?.cancel();
    super.dispose();
  }

  void _logSet() {
    setState(() {
      _sets++;
      _resting = true;
      _restRemaining = _restSeconds;
      _hrAtSetEnd = widget.controller.heartRate;
      _hrRecovered = null;
    });
    widget.controller.emitCue('Set $_sets complete. Rest for one minute.');
    // Item 130: the end-of-rest line is prepared during the rest, so it is
    // heard when the rest ends rather than a second or two later.
    final restDone = 'Rest complete. Ready for set ${_sets + 1}.';
    Timer(const Duration(seconds: 5), () {
      if (mounted) unawaited(widget.controller.prepareCues([restDone]));
    });
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() {
        _restRemaining--;
        if (_restRemaining <= 0) {
          _hrRecovered = widget.controller.heartRate;
          _resting = false;
          timer.cancel();
          widget.controller.emitCue(restDone);
        }
      });
    });
  }

  void _skipRest() {
    _restTimer?.cancel();
    setState(() {
      _hrRecovered = widget.controller.heartRate;
      _resting = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final hr = widget.controller.heartRate;
    final recovery = (_hrAtSetEnd != null && _hrRecovered != null)
        ? (_hrAtSetEnd! - _hrRecovered!)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(_resting ? 'REST' : 'SET ${_sets + 1}',
              style: VyanaType.eyebrow.copyWith(color: widget.accent)),
          const SizedBox(height: 10),
          Text(
            _resting
                ? '0:${_restRemaining.toString().padLeft(2, '0')}'
                : _fmtDuration(widget.controller.elapsed),
            style: VyanaType.displaySerif.copyWith(
                color: t.text, fontSize: 64, height: 1),
          ),
          const SizedBox(height: 10),
          if (widget.controller.hasHeartRate)
            LiveHrReadout(hr: hr, stale: widget.controller.staleHeartRate),
          if (recovery != null && recovery > 0) ...[
            const SizedBox(height: 6),
            Text('Recovered $recovery bpm last rest',
                style: VyanaType.caption.copyWith(color: t.green)),
          ],
          const SizedBox(height: 24),
          if (_resting)
            Cta(label: 'Skip rest', icon: 'play', solid: false, onTap: _skipRest)
          else
            Cta(label: 'Log set · start rest', icon: 'check', onTap: _logSet),
          const SizedBox(height: 12),
          Text('$_sets sets logged',
              style: VyanaType.caption.copyWith(color: t.textMuted)),
        ],
      ),
    );
  }
}

// ── Recovery (safety timer) ──────────────────────────────────────────────────
class RecoveryBody extends StatefulWidget {
  const RecoveryBody({super.key, required this.controller, required this.accent});
  final SessionController controller;
  final Color accent;

  @override
  State<RecoveryBody> createState() => _RecoveryBodyState();
}

class _RecoveryBodyState extends State<RecoveryBody> {
  int? _baselineHr;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    // Item 142: ring off, so a running clock and nothing else.
    if (isRingOffPractice(widget.controller.activity)) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_fmtDuration(widget.controller.elapsed),
                style: VyanaType.displaySerif
                    .copyWith(color: t.text, fontSize: 56, height: 1)),
            const SizedBox(height: 8),
            Text('ring off · running clock',
                style: VyanaType.mono10.copyWith(color: t.textMuted)),
          ],
        ),
      );
    }
    final hr = widget.controller.heartRate;
    _baselineHr ??= hr;
    final isCold = widget.controller.activity?.id == 'coldPlunge';
    final threshold = isCold ? 30 : 40;
    final overThreshold =
        _baselineHr != null && hr != null && (hr - _baselineHr!) > threshold;
    final totalSec = (widget.controller.activity?.dur ?? 10) * 60;
    final progress = (widget.controller.elapsed.inSeconds / totalSec).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ProgressRing(
            value: progress * 100,
            size: 200,
            stroke: 12,
            color: overThreshold ? t.vit('hr') : widget.accent,
            track: t.border,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_fmtDuration(widget.controller.elapsed),
                    style: VyanaType.displaySerif.copyWith(
                        color: t.text, fontSize: 40, height: 1)),
                Text('safety timer',
                    style: VyanaType.mono10.copyWith(color: t.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (widget.controller.hasHeartRate)
            MetricTrio(items: [
              (_baselineHr == null ? '—' : '$_baselineHr', 'Baseline HR'),
              _nowHr(hr, widget.controller.staleHeartRate),
              (overThreshold ? 'High' : 'Steady', 'Status'),
            ]),
          const SizedBox(height: 16),
          if (overThreshold)
            Panel(
              pad: 14,
              accent: t.vit('hr'),
              child: Row(
                children: [
                  VyanaIcon('flame', size: 18, color: t.vit('hr')),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isCold
                          ? 'Heart rate climbing — breathe slow, step out if needed.'
                          : 'Heart rate high — consider stepping out to cool down.',
                      style: VyanaType.bodySm.copyWith(color: t.text),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ── Breath (animated orb) ────────────────────────────────────────────────────
const _breathPatterns = <String, List<int>>{
  // [inhale, hold-in, exhale, hold-out] seconds
  'breathwork': [4, 7, 8, 0],
  'pranayama': [4, 4, 4, 4],
  'hrvBreathing': [5, 0, 5, 0],
};
const _breathPhaseLabels = ['Breathe in', 'Hold', 'Breathe out', 'Hold'];

/// Where a breath pattern is after [elapsed]: which phase, how many whole
/// seconds of it are left (rounded up, so a phase counts 5, 4, 3, 2, 1),
/// and how many phases have begun so far.
///
/// Item 130: the pacer is timed from the clock. It used to count
/// Timer.periodic ticks, and every tick held up by the voice being
/// generated on the main isolate added drift that never came back.
/// Phases of zero seconds are skipped; a pattern of all zeros stays on
/// the first phase.
({int phase, int remaining, int phasesBegun}) breathPacerAt(
  List<int> pattern,
  Duration elapsed,
) {
  final cycleMs = pattern.fold<int>(0, (sum, s) => sum + s) * 1000;
  if (cycleMs <= 0) return (phase: 0, remaining: 0, phasesBegun: 1);
  final ms = elapsed.isNegative ? 0 : elapsed.inMilliseconds;
  final cycles = ms ~/ cycleMs;
  var position = ms % cycleMs;
  final active = [for (final s in pattern) if (s > 0) s].length;
  var begun = cycles * active;
  for (var i = 0; i < pattern.length; i++) {
    final length = pattern[i] * 1000;
    if (length == 0) continue;
    begun++;
    if (position < length) {
      final left = length - position;
      return (
        phase: i,
        remaining: (left + 999) ~/ 1000,
        phasesBegun: begun,
      );
    }
    position -= length;
  }
  return (phase: 0, remaining: pattern[0], phasesBegun: begun);
}

class BreathBody extends StatefulWidget {
  const BreathBody({super.key, required this.controller, required this.accent});
  final SessionController controller;
  final Color accent;

  @override
  State<BreathBody> createState() => _BreathBodyState();
}

class _BreathBodyState extends State<BreathBody> {
  late final List<int> _pattern =
      _breathPatterns[widget.controller.activity?.id] ?? const [4, 4, 4, 4];
  int _phase = 0;
  int _remaining = 0;
  int _coherence = 0;
  int _phasesBegun = 0;
  Timer? _timer;

  /// Item 130: where the pacer's clock starts, on the session's own clock
  /// (which already leaves out pauses). Null during the get-ready moment.
  Duration? _origin;

  @override
  void initState() {
    super.initState();
    _remaining = _pattern[0];
    unawaited(_getReady());
  }

  /// Item 130: the get-ready moment. The pacer's phrases are generated
  /// once, before the clock starts, so each phase change only plays a
  /// prepared file. After the first session they are already on disk and
  /// this takes no time at all.
  Future<void> _getReady() async {
    await widget.controller.prepareCues([
      for (var i = 0; i < _pattern.length; i++)
        if (_pattern[i] > 0) _breathPhaseLabels[i],
      if (widget.controller.plannedMinutes != null) "Time's up.",
    ]);
    if (!mounted) return;
    _origin = widget.controller.liveElapsed;
    _tick();
    // Finer than a second, so a phase change lands within a frame or two
    // of when it is due; the screen only rebuilds when a number changes.
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    final origin = _origin;
    if (!mounted || origin == null) return;
    final at = breathPacerAt(
      _pattern,
      widget.controller.liveElapsed - origin,
    );
    if (at.phasesBegun == _phasesBegun && at.remaining == _remaining) return;
    final newPhase = at.phasesBegun != _phasesBegun;
    setState(() {
      if (newPhase && _phasesBegun > 0) {
        _coherence = (_coherence + 4).clamp(0, 100);
      }
      _phase = at.phase;
      _remaining = at.remaining;
      _phasesBegun = at.phasesBegun;
    });
    if (newPhase) {
      // A cue that cannot start inside its own phase is dropped, never
      // heard late and never cutting the one before it.
      widget.controller.emitCue(
        _breathPhaseLabels[_phase],
        within: Duration(seconds: _pattern[_phase]),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final inhaling = _phase == 0;
    final exhaling = _phase == 2;
    // Orb scale: large on inhale/hold-in, small on exhale/hold-out.
    final target = inhaling ? 1.0 : (exhaling ? 0.55 : (_phase == 1 ? 1.0 : 0.55));
    final reduce = _reduceMotion(context);
    final phaseSeconds = _pattern[_phase].clamp(1, 60);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 240,
            child: Center(
              // A timed practice shows how much of the chosen length is left,
              // as a ring around the orb.
              child: _TimedRing(
                progress: widget.controller.timedProgress,
                color: widget.accent,
                child: AnimatedContainer(
                duration: reduce
                    ? const Duration(milliseconds: 200)
                    : Duration(seconds: phaseSeconds),
                curve: Curves.easeInOut,
                width: 90 + 140 * target,
                height: 90 + 140 * target,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    widget.accent.withValues(alpha: 0.45),
                    widget.accent.withValues(alpha: 0.08),
                  ]),
                  border: Border.all(color: widget.accent.withValues(alpha: 0.6)),
                ),
                child: Center(
                  child: Text(_origin == null ? '' : '$_remaining',
                      style: VyanaType.displaySerif.copyWith(
                          color: t.text, fontSize: 44)),
                ),
              ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(_origin == null ? 'Get ready' : _breathPhaseLabels[_phase],
              style: VyanaType.titleSerif.copyWith(color: t.text, fontSize: 24)),
          const SizedBox(height: 24),
          if (widget.controller.hasHeartRate)
            Row(
              children: [
                Text('Coherence',
                    style: VyanaType.caption.copyWith(color: t.textSec)),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(100),
                    child: LinearProgressIndicator(
                      value: _coherence / 100,
                      minHeight: 8,
                      backgroundColor: t.border,
                      valueColor: AlwaysStoppedAnimation(widget.accent),
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          if (widget.controller.hasHeartRate)
            LiveHrReadout(
              hr: widget.controller.heartRate,
              stale: widget.controller.staleHeartRate,
            ),
          const SizedBox(height: 10),
          Text(
            _clockLineFor(widget.controller),
            style: VyanaType.mono12.copyWith(color: t.textMuted),
          ),
        ],
      ),
    );
  }
}

// ── Audio (guided script) ────────────────────────────────────────────────────
const _audioScript = [
  'Settle into a comfortable position.',
  'Let your shoulders soften and your jaw release.',
  'Notice the breath, without changing it.',
  'There is nothing to do here but rest.',
  'If the mind wanders, gently return to the breath.',
  'Let each exhale carry a little more tension away.',
  'Stay with this quiet for a while longer.',
  'You are settled. You are restored.',
];

class AudioBody extends StatefulWidget {
  const AudioBody({super.key, required this.controller, required this.accent});
  final SessionController controller;
  final Color accent;

  @override
  State<AudioBody> createState() => _AudioBodyState();
}

class _AudioBodyState extends State<AudioBody> {
  int _line = 0;
  Timer? _timer;
  Timer? _prepareTimer;

  /// Prepares the line after [line] a few seconds into this one, once it
  /// is playing, so the generation does not delay the line being spoken.
  void _prepareAfter(int line) {
    _prepareTimer?.cancel();
    _prepareTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      final next = (line + 1) % _audioScript.length;
      unawaited(widget.controller.prepareCues([_audioScript[next]]));
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Item 130: the first line is prepared before it is spoken, and each
      // later one while the line before it plays, so a line starts when it
      // is shown rather than a second or two after.
      await widget.controller.prepareCues([_audioScript[_line]]);
      if (!mounted) return;
      widget.controller.emitCue(_audioScript[_line]);
      _prepareAfter(_line);
    });
    _timer = Timer.periodic(const Duration(seconds: 18), (_) {
      if (!mounted) return;
      final next = (_line + 1) % _audioScript.length;
      setState(() => _line = next);
      widget.controller.emitCue(_audioScript[next]);
      _prepareAfter(next);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _prepareTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final totalSec = (widget.controller.activity?.dur ?? 15) * 60;
    final progress =
        (widget.controller.elapsed.inSeconds / totalSec).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 180,
            height: 180,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                widget.accent.withValues(alpha: 0.4),
                widget.accent.withValues(alpha: 0.05),
              ]),
            ),
            child: Center(
              child: VyanaIcon('speaker', size: 40, color: widget.accent),
            ),
          ),
          const SizedBox(height: 32),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            child: Text(
              _audioScript[_line],
              key: ValueKey(_line),
              textAlign: TextAlign.center,
              style: VyanaType.titleSerif.copyWith(
                  color: t.text, fontSize: 22, height: 1.3),
            ),
          ),
          const SizedBox(height: 32),
          ClipRRect(
            borderRadius: BorderRadius.circular(100),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: t.border,
              valueColor: AlwaysStoppedAnimation(widget.accent),
            ),
          ),
          const SizedBox(height: 10),
          Text(_fmtDuration(widget.controller.elapsed),
              style: VyanaType.caption.copyWith(color: t.textMuted)),
        ],
      ),
    );
  }
}

// ── Sequence (pose-by-pose) ──────────────────────────────────────────────────
const _sunPoses = [
  'Mountain', 'Upward Salute', 'Forward Fold', 'Half Lift', 'Plank',
  'Low Plank', 'Upward Dog', 'Downward Dog', 'Half Lift', 'Forward Fold',
  'Upward Salute', 'Mountain',
];
const _flowPoses = [
  'Child\'s Pose', 'Cat–Cow', 'Downward Dog', 'Low Lunge', 'Warrior II',
  'Triangle', 'Forward Fold', 'Bridge',
];

class SequenceBody extends StatefulWidget {
  const SequenceBody({super.key, required this.controller, required this.accent});
  final SessionController controller;
  final Color accent;

  @override
  State<SequenceBody> createState() => _SequenceBodyState();
}

class _SequenceBodyState extends State<SequenceBody> {
  static const _poseSeconds = 6;
  late final List<String> _poses =
      widget.controller.activity?.id == 'sunSalutation' ? _sunPoses : _flowPoses;
  int _pose = 0;
  int _round = 1;
  int _remaining = _poseSeconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    setState(() {
      _remaining--;
      if (_remaining <= 0) {
        _remaining = _poseSeconds;
        _pose++;
        if (_pose >= _poses.length) {
          _pose = 0;
          _round++;
          HapticFeedback.lightImpact();
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('ROUND $_round',
              style: VyanaType.eyebrow.copyWith(color: widget.accent)),
          const SizedBox(height: 16),
          ProgressRing(
            value: (_poseSeconds - _remaining) / _poseSeconds * 100,
            size: 190,
            stroke: 10,
            color: widget.accent,
            track: t.border,
            child: Text('$_remaining',
                style: VyanaType.displaySerif.copyWith(
                    color: t.text, fontSize: 48)),
          ),
          const SizedBox(height: 18),
          Text(_poses[_pose],
              style: VyanaType.titleSerif.copyWith(color: t.text, fontSize: 24)),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _poses.length; i++)
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == _pose
                        ? widget.accent
                        : t.border,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (widget.controller.hasHeartRate)
            LiveHrReadout(
              hr: widget.controller.heartRate,
              stale: widget.controller.staleHeartRate,
            ),
          const SizedBox(height: 10),
          Text('Elapsed ${_fmtDuration(widget.controller.elapsed)}',
              style: VyanaType.mono12.copyWith(color: t.textMuted)),
        ],
      ),
    );
  }
}

/// "Elapsed 4:12" for an open-ended session, "2:48 left" while a timed
/// practice counts down, "Time's up" once it is complete (bug 12).
String _clockLineFor(SessionController c) {
  final left = c.remaining;
  if (left == null) return 'Elapsed ${_fmtDuration(c.elapsed)}';
  if (left == Duration.zero) {
    return "Time's up · ${_fmtDuration(c.elapsed)}";
  }
  return '${_fmtDuration(left)} left';
}

/// Thin progress ring drawn around a child, for the chosen length. Renders
/// nothing when the session is open-ended.
class _TimedRing extends StatelessWidget {
  const _TimedRing({
    required this.progress,
    required this.color,
    required this.child,
  });

  final double? progress;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final value = progress;
    if (value == null) return child;
    return SizedBox(
      width: 236,
      height: 236,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 236,
            height: 236,
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: 3,
              backgroundColor: t.border,
              valueColor: AlwaysStoppedAnimation(color.withValues(alpha: 0.7)),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
