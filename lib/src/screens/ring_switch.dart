part of '../../main.dart';

/// Asks whatever has to be asked before [device] is paired, and records the
/// answer with [c]. False when the person would rather not.
///
/// Nothing is asked when this phone holds no readings from another ring, and
/// nothing is cleared here: that waits until the new ring has connected.
Future<bool> confirmRingForThisPhone(
  BuildContext context,
  RingController c,
  dynamic device,
) async {
  final check = await c.checkRing(device);
  if (!context.mounted) return false;
  final label = deviceLabel(device);
  final paired = c.pairedRing;

  if (check.match == RingMatch.same ||
      check.match == RingMatch.different && !check.hasData) {
    if (paired == null || paired.matches(device)) return true;
    final confirmed = await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'Unpair ${paired.displayName} and connect to $label?',
      message: 'Vyana pairs with one ring at a time.',
      confirmLabel: 'Switch',
    );
    return confirmed == true;
  }

  // A practice in progress is still writing the last ring's readings.
  if (c.sessionActive) {
    await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'Finish your practice first',
      message: 'A practice is still recording. End it, then pair $label.',
      confirmLabel: 'OK',
      cancelLabel: null,
    );
    if (context.mounted) await c.releaseHeldRing();
    return false;
  }

  if (check.match == RingMatch.unknown) {
    final same = await showDialog<bool>(
      context: context,
      builder: (_) => _WhichRingDialog(label: label),
    );
    if (same == null) {
      await c.releaseHeldRing();
      return false;
    }
    if (same) {
      c.confirmSameRing(device);
      return true;
    }
    if (!context.mounted) return false;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => RingSwitchDialog(
      label: label,
      ecgs: check.ecgs,
      voiceNotes: check.voiceNotes,
    ),
  );
  if (confirmed != true) {
    await c.releaseHeldRing();
    return false;
  }
  c.confirmRingSwitch(device);
  return true;
}

/// Unpairs the ring, and says what is left to do when the ring or the phone
/// will not let go. True once Vyana has no ring paired, null if the person
/// changed their mind.
Future<bool?> unpairWithHelp(BuildContext context, RingController c) async {
  final kind = c.ringKind;
  // Unpairing clears the synced vitals, and the ring may not have the older
  // ones any more.
  final agreed = await showVyanaConfirmDialog<bool>(
    context: context,
    title: 'Unpair your ${kind.ringName}?',
    message: kind == RingKind.svara
        ? 'Its vitals, sleep and steps are cleared from this phone. If '
            'you pair it again it can only give back the last seven days.\n\n'
            'Your voice notes stay. Recordings that are still on the ring are '
            'not on this phone.'
        : 'Its vitals, sleep and steps are cleared from this phone. If '
            'you pair it again it can only give back what it still has '
            'stored.\n\n'
            'Your ECGs stay until you pair a different ring.',
    confirmLabel: 'Unpair',
  );
  if (agreed != true) return null;
  final result = await c.unpairCurrentRing();
  var manualStep = result.manualStepNeeded;
  if (!result.unpaired) {
    if (kind != RingKind.svara || !context.mounted) return false;
    final remove = await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'Your ${kind.ringName} did not answer',
      message: 'Bring it close and try again. If it is lost or broken, you '
          'can remove it from Vyana without it.',
      confirmLabel: 'Remove anyway',
    );
    if (remove != true) return false;
    await c.removeCurrentRing();
    manualStep = true;
  }
  if (manualStep && context.mounted) {
    await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'One step left',
      message: kForgetInBluetoothSettings,
      confirmLabel: 'OK',
      cancelLabel: null,
    );
  }
  return true;
}

/// The one warning before a different ring takes the last one's place.
class RingSwitchDialog extends ConsumerStatefulWidget {
  const RingSwitchDialog({
    super.key,
    required this.label,
    required this.ecgs,
    this.voiceNotes = 0,
    this.export,
  });

  final String label;

  /// How many ECG recordings would be cleared.
  final int ecgs;

  /// How many voice notes would be cleared, with their audio.
  final int voiceNotes;

  /// Saves the recordings and offers them to the person. Null for the real
  /// one; a test gives its own.
  final Future<FileOfferResult> Function()? export;

  @override
  ConsumerState<RingSwitchDialog> createState() => _RingSwitchDialogState();
}

class _RingSwitchDialogState extends ConsumerState<RingSwitchDialog> {
  bool _exporting = false;
  String? _exportNote;

  Future<FileOfferResult> _exportRecordings() async {
    final notes = ref.read(voiceNotesServiceProvider);
    return const FileExchangeService().offerFiles(
      files: [
        if (widget.ecgs > 0)
          File(await exportEcgRecordings(ref.read(ecgRecordServiceProvider))),
        if (widget.voiceNotes > 0) ...await exportVoiceNotes(notes),
      ],
      subject: 'Vyana recordings',
    );
  }

  String get _exportWhat => [
        if (widget.ecgs > 0)
          '${widget.ecgs} ECG '
              '${widget.ecgs == 1 ? 'recording' : 'recordings'}',
        if (widget.voiceNotes > 0)
          '${widget.voiceNotes} voice '
              '${widget.voiceNotes == 1 ? 'note' : 'notes'}',
      ].join(' and ');

  Future<void> _export() async {
    if (_exporting) return;
    setState(() {
      _exporting = true;
      _exportNote = null;
    });
    String note;
    try {
      note = switch (await (widget.export ?? _exportRecordings)()) {
        FileOfferResult.shared => 'Exported. You can switch now.',
        // Not a failure, but not outside Vyana either, and what comes next
        // cannot be undone.
        FileOfferResult.dismissed =>
          'Not exported yet. Choose where to save the file.',
        FileOfferResult.unavailable =>
          'This phone could not open the save sheet. Nothing was exported.',
      };
    } on Object catch (error) {
      note = 'The export did not work. $error';
    }
    if (!mounted) return;
    setState(() {
      _exporting = false;
      _exportNote = note;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final body = VyanaType.bodySm.copyWith(color: t.textSec, height: 1.5);
    return _RingDialogCard(
      title: 'Switch to ${widget.label}?',
      children: [
        Text(
          'Vyana keeps one ring\'s readings at a time, and this is a '
          'different ring. Once it connects, everything the last ring '
          'recorded is cleared from this phone:',
          style: body,
        ),
        const SizedBox(height: 10),
        Text(
          '• Vitals, sleep and steps\n'
          '• ECG recordings and patterns\n'
          '${widget.voiceNotes > 0 ? '• Voice notes, with their sound\n' : ''}'
          '• Your personal baselines and sleep corrections\n'
          '• The ring\'s readings inside past practices',
          style: body,
        ),
        const SizedBox(height: 10),
        Text(
          'This cannot be undone.',
          style: body.copyWith(color: t.text, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Text(
          'Your journal, meals, cycle, plans, chats, profile and wallet stay. '
          'So do your practices, with their time and route, and any backups '
          'you have made.',
          style: body,
        ),
        const SizedBox(height: 18),
        if (_exportWhat.isNotEmpty) ...[
          Cta(
            label: _exporting ? 'Exporting…' : 'Export first',
            icon: 'download',
            solid: false,
            disabled: _exporting,
            onTap: () => unawaited(_export()),
          ),
          const SizedBox(height: 6),
          Text(
            _exportNote ??
                'Saves your $_exportWhat '
                    '${widget.voiceNotes > 0 ? 'as files' : 'as a file'} '
                    'outside Vyana.',
            style: VyanaType.caption.copyWith(color: t.textSec, height: 1.4),
          ),
          const SizedBox(height: 14),
        ],
        Row(
          children: [
            Expanded(
              child: Cta(
                label: 'Cancel',
                solid: false,
                disabled: _exporting,
                onTap: () => Navigator.of(context).pop(false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Cta(
                label: 'Switch',
                disabled: _exporting,
                onTap: () => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Asked when the readings here do not say which ring made them.
class _WhichRingDialog extends StatelessWidget {
  const _WhichRingDialog({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return _RingDialogCard(
      title: 'Is this the ring you used before?',
      children: [
        Text(
          'This phone holds readings from a ring, and Vyana cannot tell '
          'whether it was $label. If it was, they stay. If this is a '
          'different ring, they have to be cleared first.',
          style: VyanaType.bodySm.copyWith(color: t.textSec, height: 1.5),
        ),
        const SizedBox(height: 18),
        Cta(
          label: 'Yes, the same ring',
          onTap: () => Navigator.of(context).pop(true),
        ),
        const SizedBox(height: 10),
        Cta(
          label: 'No, a different ring',
          solid: false,
          onTap: () => Navigator.of(context).pop(false),
        ),
        const SizedBox(height: 10),
        Cta(
          label: 'Cancel',
          solid: false,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _RingDialogCard extends StatelessWidget {
  const _RingDialogCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Panel(
        pad: 20,
        // Scrolls: at the Large display size this is taller than a small
        // phone.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: VyanaType.titleSerif.copyWith(color: t.text)),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
