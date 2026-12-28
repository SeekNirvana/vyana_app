part of '../../main.dart';

/// Item 53 — Your data: back up, restore, and say where history lives.
///
/// The screen exists because of a sentence nobody had been told: everything
/// Vyana holds is on this phone, so deleting the app deletes it, and
/// neither Android nor iOS gives an app any warning at uninstall. There is
/// no moment at which to ask. So it has to be said in advance, somewhere a
/// person will pass, and it has to come with the thing that answers it.
Future<void> openYourData(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => const YourDataScreen()),
  );
}

/// Asks for a passphrase, and says the one thing that must be said.
///
/// Returns null if the person backed out.
Future<String?> askForBackupPassphrase(
  BuildContext context, {
  required bool creating,
}) {
  final controller = TextEditingController();
  var hidden = true;

  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final t = sheetContext.vyana;
      return StatefulBuilder(
        builder: (builderContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            16 + MediaQuery.of(builderContext).viewInsets.bottom,
          ),
          child: Panel(
            pad: 20,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  creating ? 'Choose a passphrase' : 'Enter the passphrase',
                  style: VyanaType.titleSerif.copyWith(color: t.text),
                ),
                const SizedBox(height: 10),
                Text(
                  creating
                      // Said once, plainly, before it can matter. There is
                      // no reset, no recovery and no copy held anywhere —
                      // which is the point, and is useless as a surprise.
                      ? 'This locks the backup. Without this passphrase the '
                          'backup cannot be opened — not by anyone, and not '
                          'by us.'
                      : 'The passphrase this backup was made with.',
                  style: VyanaType.bodySm
                      .copyWith(color: t.textSec, height: 1.5),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  obscureText: hidden,
                  autofocus: true,
                  style: VyanaType.body.copyWith(color: t.text),
                  decoration: InputDecoration(
                    hintText: 'Passphrase',
                    suffixIcon: IconButton(
                      icon: VyanaIcon(hidden ? 'eye' : 'eyeOff',
                          size: 18, color: t.textSec),
                      onPressed: () => setSheetState(() => hidden = !hidden),
                    ),
                  ),
                  onSubmitted: (value) =>
                      Navigator.of(sheetContext).pop(value.trim()),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Cta(
                        label: 'Cancel',
                        solid: false,
                        onTap: () => Navigator.of(sheetContext).pop(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Cta(
                        label: creating ? 'Back up' : 'Restore',
                        onTap: () => Navigator.of(sheetContext)
                            .pop(controller.text.trim()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class YourDataScreen extends ConsumerStatefulWidget {
  const YourDataScreen({super.key});

  @override
  ConsumerState<YourDataScreen> createState() => _YourDataScreenState();
}

class _YourDataScreenState extends ConsumerState<YourDataScreen> {
  DateTime? _lastBackup;
  AutoBackupStatus _auto = const AutoBackupStatus(enabled: false);
  bool _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    unawaited(_readLastBackup());
  }

  Future<void> _readLastBackup() async {
    final service = ref.read(backupServiceProvider);
    final at = await service.lastBackupAt();
    final auto = await service.autoBackupStatus();
    if (mounted) {
      setState(() {
        _lastBackup = at;
        _auto = auto;
      });
    }
  }

  Future<void> _toggleAuto(bool on) async {
    final service = ref.read(backupServiceProvider);
    if (!on) {
      await service.disableAutoBackup();
      await _readLastBackup();
      return;
    }

    // A folder first, because choosing one is the part someone can change
    // their mind about without having typed a secret.
    final folder = await service.chooseFolder();
    if (folder == null || !mounted) return;

    final passphrase = await askForBackupPassphrase(context, creating: true);
    if (passphrase == null || passphrase.isEmpty || !mounted) return;

    await service.enableAutoBackup(folder: folder, passphrase: passphrase);
    if (!mounted) return;
    await _readLastBackup();
    if (!mounted) return;
    showVyanaSnackBar(
      context,
      message: 'Vyana will back up here every week.',
      icon: 'check',
    );
  }

  Future<void> _backUp() async {
    setState(() => _note = null);
    final attempt = await runBackupFlow(
      context,
      ref,
      onStart: () => setState(() => _busy = true),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (attempt == null) return;
    switch (attempt.outcome) {
      case BackupOutcome.saved:
        await _readLastBackup();
        if (!mounted) return;
        showVyanaSnackBar(
          context,
          message: 'Backup saved. Keep the passphrase somewhere safe.',
          icon: 'check',
        );
      case BackupOutcome.dismissed:
        // Not an error, and not a backup either — so the date is not
        // recorded and the row keeps telling the truth.
        setState(() => _note = 'Nothing was saved.');
      case BackupOutcome.failed:
        setState(() => _note = attempt.message);
    }
  }

  Future<void> _restore() async {
    // Here, unlike the first-launch offer, there is something to lose —
    // so it is named before anything is chosen.
    final confirmed = await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'Replace everything on this phone?',
      message: 'Restoring puts a backup back as it was. Anything recorded '
          'since then — readings, entries, meals — is replaced by what the '
          'backup holds.\n\n'
          'If the backup was made with a different ring, your own entries '
          'come back and that ring\'s readings are left out.',
      confirmLabel: 'Choose backup',
      cancelLabel: 'Cancel',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _note = null;
    });
    await runRestoreFlow(context, ref);
    if (!mounted) return;
    setState(() => _busy = false);
    await _readLastBackup();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            VAppBar(
              title: 'Your data',
              sub: lastBackupLine(_lastBackup),
              leading: IconBtn(
                icon: 'chevL',
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
            const SizedBox(height: 14),
            Panel(
              pad: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your history lives only on this phone.',
                    style: VyanaType.titleSerif.copyWith(color: t.text),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Deleting Vyana deletes it. Neither Android nor iPhone '
                    'warns an app that it is being removed, so there is no '
                    'moment at which we could ask — which is why this says '
                    'so now.',
                    style: VyanaType.bodySm
                        .copyWith(color: t.textSec, height: 1.5),
                  ),
                  const SizedBox(height: 16),
                  Cta(
                    label: _busy ? 'Working…' : 'Back up now',
                    icon: 'download',
                    onTap: _busy ? null : _backUp,
                  ),
                ],
              ),
            ),
            if (_note != null) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  _note!,
                  style: VyanaType.caption
                      .copyWith(color: t.gold, height: 1.4),
                ),
              ),
            ],
            const SizedBox(height: 18),
            const MonoEyebrow('RESTORE', size: 11, spacing: 0.9),
            const SizedBox(height: 8),
            SettingsGroup(
              rows: [
                SettingsRow(
                  icon: 'db',
                  iconColor: t.heading,
                  label: 'Restore from a backup',
                  subtitle: 'Replaces everything on this phone',
                  onTap: _busy ? null : _restore,
                ),
              ],
            ),
            const SizedBox(height: 18),
            const MonoEyebrow('AUTOMATIC', size: 11, spacing: 0.9),
            const SizedBox(height: 8),
            SettingsGroup(
              rows: [
                SettingsRow(
                  icon: 'refresh',
                  iconColor: t.heading,
                  label: 'Back up automatically every week',
                  subtitle: _auto.line,
                  chevron: false,
                  trailing: VSwitch(
                    on: _auto.enabled,
                    color: t.green,
                    onTap: () => unawaited(_toggleAuto(!_auto.enabled)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Off unless you turn it on. Vyana writes the same encrypted '
                'file to a folder you choose — which can be one your phone '
                'syncs to Drive or iCloud — and keeps the last four.',
                style: VyanaType.caption
                    .copyWith(color: t.textMuted, height: 1.4),
              ),
            ),
            const SizedBox(height: 18),
            const MonoEyebrow('EXPORTS', size: 11, spacing: 0.9),
            const SizedBox(height: 8),
            SettingsGroup(
              rows: [
                if (ref.watch(ringControllerProvider).takesReadings)
                SettingsRow(
                  icon: 'download',
                  iconColor: t.heading,
                  label: 'Export health data',
                  subtitle:
                      healthExportLine(ref.watch(ringControllerProvider)),
                  onTap: () =>
                      openExports(context, ref, section: ExportSection.health),
                ),
                SettingsRow(
                  icon: 'download',
                  iconColor: t.heading,
                  label: 'Export your journal',
                  subtitle: 'Entries, dreams, reflections, ideas, meals',
                  onTap: () =>
                      openExports(context, ref, section: ExportSection.journal),
                ),
                SettingsRow(
                  icon: 'db',
                  iconColor: t.heading,
                  label: 'Export everything',
                  subtitle: 'Machine-readable archive',
                  onTap: () =>
                      openExports(context, ref, section: ExportSection.archive),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'An export is for reading elsewhere — a spreadsheet, another '
                'app. A backup is the one that comes back.',
                style: VyanaType.caption
                    .copyWith(color: t.textMuted, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Item 108: Back up now, from anywhere it is offered (Your data, the You
/// row, the card after the first sync). Asks for the passphrase, makes
/// the backup, and refreshes the You row whatever happened, so its "Last
/// backup" line is never a backup behind. Returns null if the person
/// backed out before anything started. [onStart] runs once the passphrase
/// is in, for a screen that shows it is busy.
Future<BackupAttempt?> runBackupFlow(
  BuildContext context,
  WidgetRef ref, {
  VoidCallback? onStart,
}) async {
  final passphrase = await askForBackupPassphrase(context, creating: true);
  if (passphrase == null || !context.mounted) return null;
  if (passphrase.isEmpty) {
    return const BackupAttempt(
      BackupOutcome.failed,
      message: 'A backup needs a passphrase.',
    );
  }
  onStart?.call();
  final info = await PackageInfo.fromPlatform();
  final attempt = await ref.read(backupServiceProvider).backUpNow(
        passphrase: passphrase,
        appVersion: info.version,
      );
  ref.invalidate(backupRowSubtitleProvider);
  return attempt;
}

/// "Back up now" as text, for the places that have no screen of their own to
/// show that one is being made.
class BackUpNowButton extends ConsumerWidget {
  const BackUpNowButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    return ValueListenableBuilder(
      valueListenable: ref.watch(backupServiceProvider).working,
      builder: (context, working, _) => TextButton(
        onPressed: working ? null : onPressed,
        child: Text(
          working ? 'One moment…' : 'Back up now',
          style: VyanaType.label.copyWith(
            color: working ? t.textMuted : t.green,
          ),
        ),
      ),
    );
  }
}

/// The snack bar for a finished [runBackupFlow], for the places that have
/// no line of their own to put it on.
void showBackupOutcome(BuildContext context, BackupAttempt? attempt) {
  if (attempt == null || !context.mounted) return;
  switch (attempt.outcome) {
    case BackupOutcome.saved:
      showVyanaSnackBar(
        context,
        message: 'Backup saved. Keep the passphrase somewhere safe.',
        icon: 'check',
      );
    case BackupOutcome.dismissed:
      showVyanaSnackBar(context, message: 'Nothing was saved.', icon: 'info');
    case BackupOutcome.failed:
      showVyanaSnackBar(
        context,
        message: attempt.message ?? 'The backup did not finish.',
        icon: 'alert',
      );
  }
}

/// Item 108: after a restore, everything that read its state once (from
/// preferences or the vault) reads it again, so the profile, pins and
/// screens show what was restored instead of the old state until the app
/// restarts. Streams over the vault update by themselves; these do not.
///
/// The ring controller and the database are not torn down: rebuilding them
/// would drop the ring's connection for nothing, so the ring is asked to
/// reload its stored history instead.
Future<void> refreshAfterRestore(WidgetRef ref) async {
  ref
    ..invalidate(userProfileProvider)
    ..invalidate(pinnedPracticesProvider)
    ..invalidate(voiceCuesEnabledProvider)
    ..invalidate(personalBaselinesProvider)
    ..invalidate(sleepExtensionProvider)
    ..invalidate(dayIntentProvider)
    ..invalidate(backupRowSubtitleProvider)
    ..invalidate(chatFootprintProvider)
    ..invalidate(hasRingOrdersProvider);
  try {
    await ref.read(ringControllerProvider).reloadHistoryAfterRestore();
    await ref.read(weeklyPlanReminderProvider.notifier).reschedule();
  } on Object catch (error) {
    debugPrint('[Backup] refresh after restore: $error');
  }
}

/// Asked when a backup does not say which ring made its readings. Null when
/// the person gives up, and then nothing is restored.
Future<bool?> _askSameRing(BuildContext context) async {
  if (!context.mounted) return null;
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final t = dialogContext.vyana;
      void answer(bool? same) => Navigator.of(dialogContext).pop(same);
      return _RingDialogCard(
        title: 'Which ring made this backup?',
        children: [
          Text(
            'This backup does not say, and Vyana keeps one ring\'s readings '
            'at a time.\n\n'
            'If it was the ring you use now, everything comes back. If it was '
            'another ring, your journal, meals, plans and practices come back '
            'and that ring\'s readings are left out.',
            style: VyanaType.bodySm.copyWith(color: t.textSec, height: 1.5),
          ),
          const SizedBox(height: 18),
          Cta(label: 'The ring I use now', onTap: () => answer(true)),
          const SizedBox(height: 10),
          Cta(
            label: 'Another ring, or not sure',
            solid: false,
            onTap: () => answer(false),
          ),
          const SizedBox(height: 10),
          Cta(label: 'Cancel', solid: false, onTap: () => answer(null)),
        ],
      );
    },
  );
}

/// Chooses a backup, asks for the passphrase, and restores it.
///
/// Shared by Your data and the first-launch offer so the two cannot drift
/// apart in what they ask or what they say when it fails. Returns whether
/// anything was actually restored.
Future<bool> runRestoreFlow(BuildContext context, WidgetRef ref) async {
  final service = ref.read(backupServiceProvider);
  final file = await service.chooseBackup();
  if (file == null || !context.mounted) return false;

  final passphrase = await askForBackupPassphrase(context, creating: false);
  if (passphrase == null || passphrase.isEmpty || !context.mounted) {
    return false;
  }

  try {
    final report = await service.restoreFrom(
      file: file,
      passphrase: passphrase,
      askSameRing: () => _askSameRing(context),
    );
    if (report == null) return false;
    // Item 108: what was read before the restore is reloaded now, rather
    // than on the next restart.
    await refreshAfterRestore(ref);
    if (!context.mounted) return true;
    showVyanaSnackBar(context, message: report.summary, icon: 'check');
    return true;
  } on BackupException catch (error) {
    if (!context.mounted) return false;
    showVyanaSnackBar(context, message: error.message, icon: 'alert');
    return false;
  } on BackupBusyException {
    if (!context.mounted) return false;
    showVyanaSnackBar(context, message: kBackupBusy, icon: 'info');
    return false;
  } on Object catch (error) {
    if (!context.mounted) return false;
    showVyanaSnackBar(
      context,
      message: 'The backup could not be restored. $error',
      icon: 'alert',
    );
    return false;
  }
}
