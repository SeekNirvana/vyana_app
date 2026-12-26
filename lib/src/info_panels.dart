part of '../main.dart';

const _kSeekNirvanaUrl = 'https://seeknirvana.com';

Future<void> _openSeekNirvanaSite(BuildContext context) async {
  final uri = Uri.parse(_kSeekNirvanaUrl);
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    if (!context.mounted) return;
    showVyanaSnackBar(
      context,
      message: 'Could not open seeknirvana.com',
      icon: 'alert',
    );
  }
}

class _InfoScreenHeader extends StatelessWidget {
  const _InfoScreenHeader({required this.eyebrow, required this.title});

  final String eyebrow;
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Row(
      children: [
        IconBtn(icon: 'chevL', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow.toUpperCase(),
                style: VyanaType.eyebrow.copyWith(color: t.gold),
              ),
              Text(title, style: VyanaType.appBarSerif.copyWith(color: t.text)),
            ],
          ),
        ),
      ],
    );
  }
}

class AppAboutScreen extends StatefulWidget {
  const AppAboutScreen({
    required this.features,
    this.hasMic = false,
    super.key,
  });

  /// The SDK's feature list has no word for the mic.
  final bool hasMic;

  final DeviceFeatureSnapshot? features;

  @override
  State<AppAboutScreen> createState() => _AppAboutScreenState();
}

class _AppAboutScreenState extends State<AppAboutScreen> {
  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: [
              const _InfoScreenHeader(
                eyebrow: 'SeekNirvana',
                title: 'About Vyana',
              ),
              const SizedBox(height: 14),
              Panel(
                grad: true,
                pad: 22,
                child: Column(
                  children: [
                    const Seal(size: 72, glow: true),
                    const SizedBox(height: 16),
                    Text(
                      'Vyana App',
                      style: VyanaType.titleSerif.copyWith(
                        color: t.text,
                        fontSize: 28,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Your wellness operating system',
                      style: VyanaType.bodySm.copyWith(color: t.textSec),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Join the mission',
                      style: VyanaType.label.copyWith(
                        color: t.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Most wearables lock your biometrics in someone else\'s cloud. '
                      'Vyana is different — your signals, your AI, your guidance, '
                      'all under your rules. We built this for people who want to '
                      'feel better without giving away the story their body tells.',
                      style: VyanaType.bodySm.copyWith(
                        color: t.textSec,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Sense your rhythm. Understand the pattern. Practice with '
                      'intention — one breath, one session, one kinder day at a time.',
                      style: VyanaType.bodySm.copyWith(
                        color: t.textSec,
                        height: 1.55,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const SectionHead(
                eyebrow: 'Our ethos',
                title: 'Own your wellness',
              ),
              Panel(
                child: Column(
                  children: [
                    _EthosPillar(
                      step: '01',
                      title: 'Your data',
                      // Item 96: the text must match the release it ships
                      // in. "stay on your device" was true but thin: it did
                      // not say where, it predated Nova's saved
                      // conversations, and it offered export without saying
                      // a backup exists.
                      body:
                          'Ring biometrics, practice history, journal and '
                          'Nova\'s conversations stay on your phone, in '
                          'Vyana\'s private storage. Back them up or export '
                          'them whenever you want. Never a platform-owned '
                          'dataset.',
                      icon: 'shield',
                      accent: t.vit('hr'),
                    ),
                    const SizedBox(height: 12),
                    _EthosPillar(
                      step: '02',
                      title: 'Private AI',
                      // Item 96: "entirely on your phone" is not true for
                      // anyone using their own AI server — which is also
                      // the route offered to phones with under 6 GB, so it
                      // is not a rare case.
                      body:
                          'Nova, your one guide, runs on your phone, and '
                          'nothing is sent to analytics. If you connect your '
                          'own AI server, your messages and a summary of '
                          'your ring data go to that server, and only there.',
                      icon: 'sparkles',
                      accent: t.vit('breath'),
                    ),
                    const SizedBox(height: 12),
                    _EthosPillar(
                      step: '03',
                      title: 'Your call',
                      body:
                          'Readiness, intent and practice are suggestions grounded in '
                          'your own signals — you decide, not an algorithm.',
                      icon: 'lotus',
                      accent: t.vit('sleep'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Cta(
                label: 'Explore SeekNirvana',
                icon: 'arrowR',
                onTap: () => _openSeekNirvanaSite(context),
              ),
              const SizedBox(height: 22),
              const SectionHead(
                eyebrow: 'Hardware',
                title: 'Ring capabilities',
              ),
              FeaturePanel(features: widget.features, hasMic: widget.hasMic),
              const SizedBox(height: 22),
              const SectionHead(
                eyebrow: 'Open source',
                title: 'Licences',
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      // Item 96: named, and "binaries" was wrong — the
                      // notices ship with the app, the voice is downloaded.
                      'Nova speaks with an open neural voice (Kokoro) that '
                      'runs on this phone. Their notices travel with the app.',
                      style: VyanaType.bodySm.copyWith(
                        color: t.textSec,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final notice in kNovaVoiceLicences)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${notice.name} — ${notice.licence}',
                              style: VyanaType.label.copyWith(
                                color: t.text,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              notice.url,
                              style: VyanaType.caption.copyWith(
                                color: t.textMuted,
                                fontFamily: VyanaType.mono,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    BorderedPill(
                      label: 'All open-source licences',
                      onTap: () => showLicensePage(
                        context: context,
                        applicationName: 'Vyana',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const SectionHead(
                eyebrow: 'For testers',
                title: 'Diagnostics',
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Every background heartbeat, with the gaps. A gap much '
                      'larger than the sync interval means your phone stopped '
                      'Vyana when it should have been watching the ring.',
                      style: VyanaType.bodySm.copyWith(
                        color: t.textSec,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Cta(
                      label: 'Open Diagnostics',
                      icon: 'arrowR',
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => const RingDiagnosticsScreen(),
                        ),
                      ),
                    ),
                    // Item 119: the sync log existed and had no way in —
                    // openHistory was never called.
                    const SizedBox(height: 10),
                    Consumer(
                      builder: (context, ref, _) => Cta(
                        label: 'Sync log',
                        icon: 'sync',
                        solid: false,
                        onTap: () => openHistory(
                          context,
                          ref.read(ringControllerProvider),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              FutureBuilder<PackageInfo>(
                future: _packageInfo,
                builder: (context, snapshot) {
                  final versionText = snapshot.hasData
                      ? 'Version ${snapshot.data!.version} (${snapshot.data!.buildNumber})'
                      : null;
                  if (versionText == null) return const SizedBox.shrink();
                  return Center(
                    child: Text(
                      versionText,
                      style: VyanaType.caption.copyWith(color: t.textMuted),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EthosPillar extends StatelessWidget {
  const _EthosPillar({
    required this.step,
    required this.title,
    required this.body,
    required this.icon,
    required this.accent,
  });

  final String step;
  final String title;
  final String body;
  final String icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: accent.withValues(alpha: t.isDark ? 0.18 : 0.12),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Center(child: VyanaIcon(icon, size: 18, color: accent)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$step · $title',
                style: VyanaType.label.copyWith(
                  color: t.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                body,
                style: VyanaType.bodySm.copyWith(
                  color: t.textSec,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Bug 44 (1): the heartbeat log, so a tester can see with their own eyes
/// whether the foreground service ran all night or was stopped by the OS.
/// Nothing here is a setting — it is evidence.
class RingDiagnosticsScreen extends ConsumerStatefulWidget {
  const RingDiagnosticsScreen({super.key});

  @override
  ConsumerState<RingDiagnosticsScreen> createState() =>
      _RingDiagnosticsScreenState();
}

class _RingDiagnosticsScreenState
    extends ConsumerState<RingDiagnosticsScreen> {
  List<DateTime> _beats = const [];
  bool _serviceRunning = false;
  bool _exempt = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final beats = await RingForegroundService.heartbeatLog();
    final running = await RingForegroundService.isServiceRunning();
    final exempt = await RingForegroundService.isExemptFromBatteryOptimisation();
    if (!mounted) return;
    setState(() {
      _beats = beats.reversed.toList();
      _serviceRunning = running;
      _exempt = exempt;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final c = ref.watch(ringControllerProvider);
    final interval = c.periodicSyncIntervalMinutes;
    final tolerance = Duration(minutes: interval * 2);

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: [
              const _InfoScreenHeader(
                eyebrow: 'For testers',
                title: 'Diagnostics',
              ),
              const SizedBox(height: 14),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _DiagLine(
                      label: 'Background service',
                      value: _serviceRunning ? 'Running' : 'Not running',
                      good: _serviceRunning,
                    ),
                    _DiagLine(
                      label: 'Heartbeat every',
                      value: '$interval min',
                    ),
                    _DiagLine(
                      label: 'Battery exemption',
                      value: _exempt ? 'Granted' : 'Not granted',
                      good: _exempt,
                    ),
                    _DiagLine(
                      label: 'Ring paired',
                      value: c.pairedRing == null ? 'No' : 'Yes',
                    ),
                    _DiagLine(
                      label: 'Last sync',
                      value: c.lastSyncedAt == null
                          ? 'Never'
                          : timeLabel(c.lastSyncedAt!),
                    ),
                    _DiagLine(
                      label: 'Battery read',
                      value: c.batteryReadAt == null
                          ? 'Never'
                          : '${c.batteryPercent ?? '—'}% at '
                              '${timeOfDayLabel(c.batteryReadAt!)}',
                    ),
                    // Bug 36: the reason a night is missing, in the same words
                    // Nova is given.
                    _DiagLine(
                      label: 'Last night',
                      value: c.missingNightReason.phrase,
                    ),
                    // Bug 49 (3): the raw SDK value, so the next model's
                    // device type is known before it ships.
                    _DiagLine(
                      label: 'SDK device type',
                      value: c.pairedRing?.rawDeviceType ?? '—',
                    ),
                    // Bug 42: which voice build is installed, and whether it
                    // verified — a tester should not have to dig in storage.
                    _DiagLine(
                      label: "Nova's voice",
                      value: ref.watch(guideVoiceServiceProvider).novaVoiceReady
                          ? kNovaVoiceVersion
                          : novaVoiceFingerprint(),
                    ),

                  ],
                ),
              ),
              const SizedBox(height: 14),
              const SectionHead(
                eyebrow: 'Heartbeats',
                title: 'Did it keep watching?',
              ),
              Panel(
                child: _loading
                    ? Text(
                        'Reading the log…',
                        style: VyanaType.bodySm.copyWith(color: t.textSec),
                      )
                    : _beats.isEmpty
                        ? Text(
                            'No heartbeats recorded yet. They start once the '
                            'background service runs with a paired ring.',
                            style: VyanaType.bodySm.copyWith(
                              color: t.textSec,
                              height: 1.5,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < _beats.length; i++)
                                _HeartbeatLine(
                                  at: _beats[i],
                                  // The log is newest first, so the previous
                                  // beat in time is the next one along.
                                  gap: i + 1 < _beats.length
                                      ? _beats[i]
                                          .difference(_beats[i + 1])
                                      : null,
                                  tolerance: tolerance,
                                ),
                            ],
                          ),
              ),
              const SizedBox(height: 14),
              Cta(
                label: 'Refresh',
                icon: 'refresh',
                onTap: () => unawaited(_load()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiagLine extends StatelessWidget {
  const _DiagLine({required this.label, required this.value, this.good});

  final String label;
  final String value;
  final bool? good;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final ink = good == null ? t.text : (good! ? t.qGood : t.qPoor);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: VyanaType.bodySm.copyWith(color: t.textSec),
            ),
          ),
          Text(
            value,
            style: VyanaType.caption.copyWith(
              color: ink,
              fontFamily: VyanaType.mono,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeartbeatLine extends StatelessWidget {
  const _HeartbeatLine({
    required this.at,
    required this.gap,
    required this.tolerance,
  });

  final DateTime at;
  final Duration? gap;
  final Duration tolerance;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final missed = gap != null && gap! > tolerance;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              timeLabel(at),
              style: VyanaType.caption.copyWith(
                color: t.text,
                fontFamily: VyanaType.mono,
                fontSize: 12,
              ),
            ),
          ),
          if (gap != null)
            Text(
              missed
                  ? '+${gap!.inMinutes} min — gap'
                  : '+${gap!.inMinutes} min',
              style: VyanaType.caption.copyWith(
                color: missed ? t.qPoor : t.mutedInk,
                fontFamily: VyanaType.mono,
                fontSize: 12,
              ),
            ),
        ],
      ),
    );
  }
}

class AppPrivacyScreen extends StatelessWidget {
  const AppPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: [
              const _InfoScreenHeader(
                eyebrow: 'Sovereignty',
                title: 'Privacy & sovereignty',
              ),
              const SizedBox(height: 14),
              Panel(
                grad: true,
                pad: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: t.green.withValues(
                              alpha: t.isDark ? 0.2 : 0.13,
                            ),
                          ),
                          child: Center(
                            child: VyanaIcon(
                              'shield',
                              size: 20,
                              color: t.green,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Your body, your rules',
                            style: VyanaType.titleSerif.copyWith(
                              color: t.text,
                              fontSize: 22,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Vyana is built on data sovereignty. We do not collect, sell, '
                      'or profile you. This is a plain-language summary of how your '
                      'information is handled.',
                      style: VyanaType.bodySm.copyWith(
                        color: t.textSec,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _PrivacySection(
                title: 'What we do not collect',
                body:
                    'Vyana does not require an account for core use. We do not upload '
                    'your ring biometrics, journal entries, session recordings, or '
                    'on-device AI conversations to SeekNirvana servers. There is no '
                    'hidden analytics pipeline watching how you practice.',
                bullets: const [
                  'No sale of personal or health data',
                  'No advertising identifiers or cross-app tracking',
                  'No cloud account needed to breathe, move, or sync your ring',
                ],
              ),
              _PrivacySection(
                title: 'What stays on your phone',
                // Item 96: "the vault on your device" said nothing about
                // where, and this list predated Nova's saved conversations
                // and the backup exclusion. The last bullet is the one that
                // matters most and was missing: nothing here is in a Google
                // or iCloud backup, so uninstalling without a backup loses
                // it.
                body:
                    'Your wellness story lives locally — in Vyana\'s own '
                    'private storage on this phone.',
                bullets: const [
                  'Practice sessions, routes, journal and voice notes',
                  'Ring history',
                  'Nova\'s conversations',
                  'Nova\'s model, and the listening and voice models, if you install them',
                  'Theme, profile and app preferences',
                  'None of it is included in Google or iCloud backups. To keep your history, use Back up in You → Your data.',
                ],
              ),
              _PrivacySection(
                title: 'Optional connections you control',
                body: 'Some features reach outward only when you turn them on:',
                bullets: const [
                  // Item 96: your own AI server was not listed at all, and
                  // it is the one connection that carries health data.
                  'Your own AI server — if you set one, your messages and a summary of your ring data go to that server only',
                  // Item 96: backups and exports, which item 53 and item 65
                  // added and nothing here mentioned.
                  // Item 121: one line for backups. A second said "Vyana
                  // never sends it anywhere", which repeated this and stops
                  // being true once the weekly backup writes to a Drive or
                  // iCloud folder.
                  'Backups go only where you save them — encrypted with your passphrase; the weekly automatic backup is off unless you turn it on',
                  'Exports — saved or shared where you choose',
                  // Item 96: WalletConnect used to start at launch, so
                  // "only if you connect" was untrue. Item 66 made it true.
                  'Wallet — connects only when you open Wallet; keys stay in your wallet app',
                  // Item 96: ordering moved to the website (item 61), so
                  // the app no longer takes a payment at all.
                  'Ordering a ring — happens on seeknirvana.com; the website\'s privacy policy covers your order details',
                  'Downloads — Nova and the listening model from Hugging Face, Nova\'s voice from SeekNirvana; nothing about you is sent',
                  // Item 82: this was happening and was not written down.
                  // The tiles were fetched automatically from the moment a
                  // GPS session started; now they wait for "Show map", and
                  // the person reading this can see what that tap does.
                  'Session map — only if you tap "Show map"; tiles come from OpenStreetMap, which means sending them roughly where you are',
                ],
              ),
              _PrivacySection(
                title: 'Your rights',
                body: 'You remain in charge at every step.',
                bullets: const [
                  // Item 96: "removes local Vyana data" was true and
                  // incomplete — it is the only copy, which is the part
                  // somebody needs to know before they uninstall.
                  // Item 121: on iPhone, Keychain items (the backup
                  // passphrase, an AI server key) usually outlive an
                  // uninstall, so "all" was not true there.
                  'Uninstalling deletes Vyana\'s data on this phone (on iPhone, a saved passphrase may stay in the Keychain). Back up first if you want to keep it.',
                  'Disconnect or unpair your ring at any time',
                  'Revoke wallet connections in the wallet app',
                  'Export your health report, journal or everything from You at any time',
                  'Back up and restore your whole vault from an encrypted file only your passphrase opens',
                ],
              ),
              const SizedBox(height: 6),
              Panel(
                onTap: () => _openSeekNirvanaSite(context),
                child: Row(
                  children: [
                    VyanaIcon('arrowR', size: 18, color: t.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Questions or feedback',
                            style: VyanaType.label.copyWith(
                              color: t.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'seeknirvana.com',
                            style: VyanaType.caption.copyWith(color: t.green),
                          ),
                        ],
                      ),
                    ),
                    VyanaIcon('chevR', size: 16, color: t.textMuted),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  'Last updated November 2026',
                  style: VyanaType.caption.copyWith(color: t.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacySection extends StatelessWidget {
  const _PrivacySection({
    required this.title,
    required this.body,
    required this.bullets,
  });

  final String title;
  final String body;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: VyanaType.label.copyWith(
                color: t.text,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: VyanaType.bodySm.copyWith(color: t.textSec, height: 1.45),
            ),
            const SizedBox(height: 10),
            for (final bullet in bullets) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: t.green,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      bullet,
                      style: VyanaType.bodySm.copyWith(
                        color: t.textSec,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
              if (bullet != bullets.last) const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }
}

class FeaturePanel extends StatelessWidget {
  const FeaturePanel({required this.features, this.hasMic = false, super.key});

  final bool hasMic;

  final DeviceFeatureSnapshot? features;

  @override
  Widget build(BuildContext context) {
    final feature = features;
    final capabilities = [
      if (hasMic)
        const _RingCapability(
          title: 'Microphone',
          subtitle: 'Hold to talk + recordings on the ring',
          icon: Icons.mic,
        ),
      if (feature != null) ..._ringCapabilities(feature),
    ];

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasMic && capabilities.isNotEmpty)
            _CapabilityGrid(capabilities: capabilities)
          else if (feature == null)
            const EmptyState(
              icon: Icons.fact_check,
              text: 'Connect and sync your ring to see supported sensors.',
            )
          else if (capabilities.isEmpty)
            const EmptyState(
              icon: Icons.fact_check,
              text: 'This ring has not reported anything it can measure.',
            )
          else
            _CapabilityGrid(capabilities: capabilities),
        ],
      ),
    );
  }
}

class _CapabilityGrid extends StatelessWidget {
  const _CapabilityGrid({required this.capabilities});

  final List<_RingCapability> capabilities;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 700
            ? 3
            : constraints.maxWidth >= 430
            ? 2
            : 1;
        const spacing = 8.0;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: capabilities
              .map(
                (capability) => SizedBox(
                  width: width,
                  child: _CapabilityCard(capability: capability),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _CapabilityCard extends StatelessWidget {
  const _CapabilityCard({required this.capability});

  final _RingCapability capability;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      height: 88,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: t.card,
        border: Border.all(color: t.border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: t.green.withValues(alpha: t.isDark ? 0.2 : 0.13),
            ),
            child: Icon(capability.icon, size: 20, color: t.green),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  capability.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  capability.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RingCapability {
  const _RingCapability({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;
}

/// Only the capabilities Vyana actually surfaces. The SDK also reports uric
/// acid, blood ketone, blood lipids, HR alarms and anti-lost; the app does
/// not use them, so listing them would promise features it does not have.
List<_RingCapability> _ringCapabilities(DeviceFeatureSnapshot feature) {
  final items = <_RingCapability>[];

  void addIf(bool supported, String title, String subtitle, IconData icon) {
    if (!supported) return;
    items.add(_RingCapability(title: title, subtitle: subtitle, icon: icon));
  }

  addIf(
    feature.supportsAny(const [
      'isSupportHeartRate',
      'isSupportStartHeartRateMeasurement',
    ]),
    'Heart rate',
    _historyTestSubtitle(
      feature,
      historyKey: 'isSupportHeartRate',
      testKey: 'isSupportStartHeartRateMeasurement',
    ),
    Icons.favorite,
  );
  addIf(
    feature.supportsAny(const [
      'isSupportBloodOxygen',
      'isSupportStartBloodOxygenMeasurement',
    ]),
    'SpO2',
    _historyTestSubtitle(
      feature,
      historyKey: 'isSupportBloodOxygen',
      testKey: 'isSupportStartBloodOxygenMeasurement',
    ),
    Icons.bloodtype,
  );
  addIf(
    feature.supportsAny(const [
      'isSupportBloodPressure',
      'isSupportStartBloodPressureMeasurement',
    ]),
    'Blood pressure',
    _historyTestSubtitle(
      feature,
      historyKey: 'isSupportBloodPressure',
      testKey: 'isSupportStartBloodPressureMeasurement',
    ),
    Icons.speed,
  );
  addIf(
    feature.supportsAny(const [
      'isSupportTemperature',
      'isSupportStartBodyTemperatureMeasurement',
    ]),
    'Temperature',
    _historyTestSubtitle(
      feature,
      historyKey: 'isSupportTemperature',
      testKey: 'isSupportStartBodyTemperatureMeasurement',
    ),
    Icons.thermostat,
  );
  addIf(
    feature.supportsAny(const ['isSupportHRV', 'isSupportStartHRVMeasurement']),
    'HRV',
    _historyTestSubtitle(
      feature,
      historyKey: 'isSupportHRV',
      testKey: 'isSupportStartHRVMeasurement',
    ),
    Icons.timeline,
  );
  addIf(
    feature.supports('isSupportHRV'),
    'Stress',
    'Worked out from HRV',
    Icons.psychology,
  );
  addIf(
    feature.supportsAny(const [
      'isSupportBloodGlucose',
      'isSupportStartBloodGlucoseMeasurement',
    ]),
    'Glucose',
    _historyTestSubtitle(
      feature,
      historyKey: 'isSupportBloodGlucose',
      testKey: 'isSupportStartBloodGlucoseMeasurement',
    ),
    Icons.water_drop,
  );
  addIf(
    feature.supports('isSupportSleep'),
    'Sleep stages',
    'Deep, light, REM, awake',
    Icons.airline_seat_individual_suite_rounded,
  );
  addIf(
    feature.supports('isSupportStep'),
    'Steps',
    'Daily activity history',
    Icons.directions_walk,
  );
  addIf(
    feature.supports('isSupportSport'),
    'Sport sessions',
    'Workout history',
    Icons.fitness_center,
  );
  addIf(
    feature.supportsAny(const [
      'isSupportRealTimeECG',
      'isSupportHistoricalECG',
      'isSupportECGDiagnosis',
    ]),
    'ECG',
    _ecgSubtitle(feature),
    Icons.monitor_heart,
  );
  addIf(
    feature.supports('isSupportRealTimeDataUpload'),
    'Live stream',
    'Realtime SDK upload',
    Icons.sensors,
  );
  addIf(
    feature.supports('isSupportFindDevice'),
    'Find ring',
    'Ring locator command',
    Icons.ring_volume,
  );

  return items;
}

String _historyTestSubtitle(
  DeviceFeatureSnapshot feature, {
  required String historyKey,
  required String testKey,
}) {
  final history = feature.supports(historyKey);
  final test = feature.supports(testKey);
  if (history && test) return 'History + on-demand test';
  if (test) return 'On-demand test';
  return 'History records';
}

String _ecgSubtitle(DeviceFeatureSnapshot feature) {
  final modes = <String>[
    if (feature.supports('isSupportRealTimeECG')) 'live',
    if (feature.supports('isSupportHistoricalECG')) 'history',
    if (feature.supports('isSupportECGDiagnosis')) 'analysis',
  ];
  if (modes.isEmpty) return 'Supported';
  return modes.join(' + ');
}

class HistoryPanel extends StatelessWidget {
  const HistoryPanel({required this.history, super.key});

  final RingHistory history;

  @override
  Widget build(BuildContext context) {
    final rows = [
      HistoryRow(
        'Step history',
        history.steps.length,
        latestByTimestamp(history.steps),
      ),
      HistoryRow(
        'Sleep sessions',
        history.sleep.length,
        latestByTimestamp(history.sleep),
      ),
      HistoryRow(
        'Heart rate',
        history.heartRate.length,
        latestByTimestamp(history.heartRate),
      ),
      HistoryRow(
        'Blood pressure',
        history.bloodPressure.length,
        latestByTimestamp(history.bloodPressure),
      ),
      HistoryRow(
        'Combined vitals',
        history.combined.length,
        latestByTimestamp(history.combined),
      ),
      HistoryRow(
        'Biomarkers',
        history.invasive.length,
        latestByTimestamp(history.invasive),
      ),
      HistoryRow(
        'Sport sessions',
        history.sport.length,
        latestByTimestamp(history.sport),
      ),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'History Pull',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'The SDK returns historical records from the ring. Sleep is derived from ring-provided stages and durations here, without a cloud call.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            ...rows.map((row) => HistoryListTile(row: row)),
          ],
        ),
      ),
    );
  }
}

class HistoryRow {
  const HistoryRow(this.label, this.count, this.latest);

  final String label;
  final int count;
  final dynamic latest;
}

class HistoryListTile extends StatelessWidget {
  const HistoryListTile({required this.row, super.key});

  final HistoryRow row;

  @override
  Widget build(BuildContext context) {
    final ts = timestampOf(row.latest);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(row.label),
      subtitle: Text(
        ts == null
            ? 'No records'
            : 'Latest ${timeLabel(DateTime.fromMillisecondsSinceEpoch(ts * 1000))}',
      ),
      trailing: Text('${row.count}'),
    );
  }
}

class ExternalServicesPanel extends StatelessWidget {
  const ExternalServicesPanel({super.key});

  final List<String> items = const [
    'No third-party server is required for detection, connection, vitals sync, or sleep summaries in this app.',
    'Weather push needs an external weather feed only if you choose to send today/tomorrow weather to the ring.',
    'Android notification forwarding requires local notification-listener access; it does not need a vendor server.',
    'OTA/DFU uses the SDK service path; firmware package hosting should be self-hosted before production.',
    'Sleep is calculated locally from ring records: deep, light, REM, awake, and duration fields supplied by the SDK.',
  ];

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Third-party and Sovereignty Notes',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            ...items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.arrow_right, size: 20),
                    const SizedBox(width: 4),
                    Expanded(child: Text(item)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HistoryLogStatus {
  const HistoryLogStatus({
    required this.path,
    required this.batchCount,
    required this.recordCount,
    required this.lastBatchRecordCount,
    required this.lastLoggedAt,
  });

  final String path;
  final int batchCount;
  final int recordCount;
  final int lastBatchRecordCount;
  final DateTime? lastLoggedAt;

  factory HistoryLogStatus.empty() => const HistoryLogStatus(
    path: 'Not initialized',
    batchCount: 0,
    recordCount: 0,
    lastBatchRecordCount: 0,
    lastLoggedAt: null,
  );
}

/// How much of the sync log is kept.
///
/// Item 90: it was kept forever. Every sync appended the whole raw batch,
/// so the file grew without limit and every status read parsed all of it.
/// A week is what a diagnostic log is for — long enough to explain a
/// problem someone noticed, short enough to stay small. The health history
/// itself is untouched by this; it lives in the vault.
const Duration kHistoryLogKeepFor = Duration(days: 7);

class HistorySyncLogger {
  Future<HistoryLogStatus> appendSync({
    required dynamic device,
    required DeviceBasicSnapshot? basicInfo,
    required DeviceFeatureSnapshot? features,
    required RingHistory history,
  }) async {
    final file = await _logFile();
    final batch = buildCloudHistoryBatch(
      device: device,
      basicInfo: basicInfo,
      features: features,
      history: history,
      // Item 119: no MAC address standing in for a missing device ID.
      includeAddress: false,
    );
    // Item 90: the ring's MAC address is not needed to explain a sync, and
    // a diagnostic file is the last place it should be sitting in plain
    // text. buildCloudHistoryBatch keeps it for exports, where the person
    // is deliberately taking their own data; this strips it on the way in
    // here.
    final device_ = batch['device'];
    if (device_ is Map) device_.remove('address');
    await file.writeAsString('${jsonEncode(batch)}\n', mode: FileMode.append);
    await _pruneOlderThan(file, DateTime.now().subtract(kHistoryLogKeepFor));
    return status();
  }

  Future<void> clear() async {
    final file = await _logFile();
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<HistoryLogStatus> status() async {
    final file = await _logFile();
    if (!await file.exists()) {
      return HistoryLogStatus(
        path: file.path,
        batchCount: 0,
        recordCount: 0,
        lastBatchRecordCount: 0,
        lastLoggedAt: null,
      );
    }

    final lines = await file.readAsLines();
    var batchCount = 0;
    var recordCount = 0;
    var lastBatchRecordCount = 0;
    DateTime? lastLoggedAt;

    for (final line in lines.where((line) => line.trim().isNotEmpty)) {
      try {
        final decoded = jsonDecode(line) as Map<String, dynamic>;
        batchCount += 1;
        final batchRecords =
            readInt(decoded['summary'], const ['totalRecords']) ?? 0;
        recordCount += batchRecords;
        lastBatchRecordCount = batchRecords;
        final pulledAt = decoded['sync'] is Map
            ? decoded['sync']['pulledAt']?.toString()
            : null;
        lastLoggedAt = pulledAt == null ? null : DateTime.tryParse(pulledAt);
      } on Object {
        continue;
      }
    }

    return HistoryLogStatus(
      path: file.path,
      batchCount: batchCount,
      recordCount: recordCount,
      lastBatchRecordCount: lastBatchRecordCount,
      lastLoggedAt: lastLoggedAt,
    );
  }

  /// Drops batches logged before [cutoff], rewriting the file once.
  ///
  /// A line that cannot be parsed, or carries no timestamp, is kept: this
  /// is a diagnostic file, and throwing away the lines we understand least
  /// would remove exactly the ones worth reading.
  Future<void> _pruneOlderThan(File file, DateTime cutoff) async {
    try {
      if (!await file.exists()) return;
      final lines = await file.readAsLines();
      final kept = <String>[];
      var dropped = 0;
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        final at = _loggedAtOf(line);
        if (at != null && at.isBefore(cutoff)) {
          dropped += 1;
          continue;
        }
        kept.add(line);
      }
      if (dropped == 0) return;
      await file.writeAsString(kept.isEmpty ? '' : '${kept.join('\n')}\n');
    } on Object catch (error) {
      // A log that cannot be pruned is not worth failing a sync for.
      debugPrint('[HistoryLog] prune failed: $error');
    }
  }

  static DateTime? _loggedAtOf(String line) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) return null;
      final sync = decoded['sync'];
      if (sync is! Map) return null;
      final pulledAt = sync['pulledAt']?.toString();
      return pulledAt == null ? null : DateTime.tryParse(pulledAt);
    } on Object {
      return null;
    }
  }

  Future<File> _logFile() async {
    final directory = await _logDirectory();
    await directory.create(recursive: true);
    return File('${directory.path}/vyana_ring_history_sync.jsonl');
  }

  /// Item 90: asked for, not hard-coded. The Android path was written out
  /// as `/data/user/0/com.seeknirvana.vyana/files`, which is wrong for a
  /// second user profile, a work profile or a renamed package — and the iOS
  /// one was derived from the temp directory's parent, which is a guess.
  Future<Directory> _logDirectory() async {
    if (Platform.isAndroid || Platform.isIOS) {
      return getApplicationSupportDirectory();
    }
    return Directory('${Directory.current.path}/.vyana');
  }
}

class HistoryLogScreen extends StatelessWidget {
  const HistoryLogScreen({
    required this.history,
    required this.status,
    super.key,
  });

  final RingHistory history;
  final HistoryLogStatus status;

  @override
  Widget build(BuildContext context) {
    const encoder = JsonEncoder.withIndent('  ');
    final schema = encoder.convert(cloudHistorySchemaExample());

    return Scaffold(
      appBar: AppBar(title: const Text('Historical Data Log')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Local Sync Log',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Every successful sync appends one JSON line with the '
                      'SDK batch, normalized records, device identity, '
                      'feature flags, and raw SDK values needed for later '
                      'analysis.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    // Item 90: said here, because a screen reporting a
                    // batch count that quietly stops growing looks broken,
                    // and because nobody should read "the last 7 days" and
                    // wonder whether their health history was trimmed too.
                    Text(
                      'Shows the last 7 days of syncs. Your health history '
                      'is kept in full.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SmallMetric(
                          label: 'Batches',
                          value: '${status.batchCount}',
                        ),
                        SmallMetric(
                          label: 'Logged records',
                          value: '${status.recordCount}',
                        ),
                        SmallMetric(
                          label: 'Last batch',
                          value: '${status.lastBatchRecordCount}',
                        ),
                        SmallMetric(
                          label: 'Last log',
                          value: status.lastLoggedAt == null
                              ? '-'
                              : timeLabel(status.lastLoggedAt!.toLocal()),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('File', style: Theme.of(context).textTheme.labelSmall),
                    SelectableText(
                      status.path,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    // So a tester can send the log, with the ring's
                    // feature list from every sync, to whoever is debugging.
                    if (status.batchCount > 0) ...[
                      const SizedBox(height: 10),
                      Cta(
                        label: 'Share log',
                        icon: 'download',
                        solid: false,
                        onTap: () async {
                          final delivery = exportDelivery(
                            await const FileExchangeService().offerFile(
                              file: File(status.path),
                              subject: 'Vyana sync log',
                            ),
                          );
                          if (!context.mounted) return;
                          showVyanaSnackBar(
                            context,
                            message: delivery.message,
                            icon: delivery.success ? 'check' : 'alert',
                            success: delivery.success,
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            HistoryPanel(history: history),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cloud Document Shape',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Use this as the first backend collection shape: one immutable sync batch document, with typed records inside it. A cloud worker can later fan records into query-optimized tables.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: context.vyana.elevated,
                        border: Border.all(color: context.vyana.border),
                      ),
                      child: SelectableText(
                        schema,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: context.vyana.greenLight,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EventLogPanel extends StatelessWidget {
  const EventLogPanel({required this.events, super.key});

  final List<String> events;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Live Event Log',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (events.isEmpty)
              const EmptyState(
                icon: Icons.sensors,
                text:
                    'Bluetooth state and real-time vitals events will appear here.',
              )
            else
              ...events
                  .take(8)
                  .map(
                    (event) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        event,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: t.card,
        border: Border.all(color: t.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: t.green),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: VyanaType.bodySm.copyWith(color: t.textSec),
            ),
          ),
        ],
      ),
    );
  }
}

class SmallMetric extends StatelessWidget {
  const SmallMetric({required this.label, required this.value, super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      constraints: const BoxConstraints(minWidth: 92),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: t.card,
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ],
      ),
    );
  }
}
