part of '../main.dart';

class DeviceScanScreen extends StatefulWidget {
  const DeviceScanScreen({
    required this.repo,
    required this.selectedDevice,
    required this.pairedRing,
    required this.connected,
    required this.basicInfo,
    required this.vitals,
    required this.onConnect,
    required this.onReconnectPaired,
    required this.onUnpair,
    required this.onConnectedDeviceDetected,
    this.onBeforePair,
    this.lastSyncedAt,
    this.onRename,
    this.onFirstConnected,
    this.onSyncWithFeedback,
    super.key,
  });

  final RingRepository repo;
  final dynamic selectedDevice;
  final SavedPranaRing? pairedRing;
  final bool connected;
  final DeviceBasicSnapshot? basicInfo;
  final RingVitals vitals;
  final Future<bool> Function(dynamic device) onConnect;
  final Future<bool> Function() onReconnectPaired;
  /// Null when the person changed their mind.
  final Future<bool?> Function(BuildContext context) onUnpair;

  /// Asks what has to be asked before a ring is paired: a different ring
  /// clears what the last one recorded. False when the person says no.
  final Future<bool> Function(BuildContext context, dynamic device)?
      onBeforePair;

  /// Completes once the ring is saved as paired (item 111).
  final Future<void> Function(dynamic device) onConnectedDeviceDetected;

  /// Bug 37: the app's own last sync, so "Last synced 06:41" is true the
  /// moment this screen opens. [_lastSyncedAt] used to be local to the
  /// screen, so until you synced *here* there was nothing to show — and the
  /// status line fell back to the scan hint instead.
  final DateTime? lastSyncedAt;

  /// Item 85 (b): returns the result rather than void. renameRing already
  /// reports whether it worked and why not; this threw that away, so the
  /// screen showed the new name whatever happened — including when the ring
  /// was not connected and nothing had been renamed at all.
  final Future<RingNameUpdateResult> Function(String name)? onRename;
  final VoidCallback? onFirstConnected;

  /// Item 111: Sync now through the app's own sync, which says when it
  /// fails and offers Retry. Returns when the sync ended, with the time it
  /// finished, or null when it did not. Without it the screen synced the
  /// repository directly and a failure showed nothing at all.
  final Future<DateTime?> Function(BuildContext context)? onSyncWithFeedback;

  @override
  State<DeviceScanScreen> createState() => _DeviceScanScreenState();
}

class _DeviceScanScreenState extends State<DeviceScanScreen> {
  bool _isScanning = false;
  bool _isConnecting = false;
  bool _isUnpairing = false;
  bool _isReconnecting = false;
  String _status = 'Ready to scan';
  String _scanHint = 'SDK scan results will appear here.';
  ScanAccess? _scanAccess;
  List<dynamic> _devices = [];
  dynamic _selectedDevice;
  SavedPranaRing? _pairedRing;
  late bool _connected;
  dynamic _busyDevice;
  DeviceBasicSnapshot? _basicInfo;
  late RingVitals _vitals;
  bool _isSyncing = false;
  DateTime? _lastSyncedAt;
  bool _syncUpToDate = false;

  @override
  void initState() {
    super.initState();
    _selectedDevice = widget.selectedDevice;
    _pairedRing = widget.pairedRing;
    _lastSyncedAt = widget.lastSyncedAt;
    _connected = widget.connected;
    _basicInfo = widget.basicInfo;
    _vitals = widget.vitals;
    if (_pairedRing == null) {
      unawaited(_scan());
      unawaited(_showWalkthroughOnce());
    } else {
      _status = _connected
          ? 'Connected to ${_pairedRing!.displayName}'
          : 'Paired with ${_pairedRing!.displayName}';
      _scanHint = 'Unpair this ${_pairedRing!.kind.ringName} before scanning '
          'for another one.';
    }
  }

  /// The first time someone pairs, show how before they wonder why nothing
  /// was found: Help says to pair with the ring on its charger, lights on.
  Future<void> _showWalkthroughOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || (prefs.getBool(kPairingWalkthroughSeenKey) ?? false)) return;
    await prefs.setBool(kPairingWalkthroughSeenKey, true);
    if (mounted) await showPairingWalkthrough(context);
  }

  Future<void> _scan() async {
    if (_isScanning) return;
    if (_pairedRing != null) {
      setState(() {
        _status = 'Unpair ${_pairedRing!.displayName} before scanning';
        _scanHint = 'Other rings stay hidden until unpair succeeds.';
        _scanAccess = null;
      });
      return;
    }

    _bluetoothWatch?.cancel();
    setState(() {
      _isScanning = true;
      _status = 'Preparing to scan';
      _scanHint = 'Checking Bluetooth scan access';
      _devices = [];
      _scanAccess = null;
    });

    try {
      // Before permissions: with the radio off the scan returns nothing and
      // the screen said "Scanning" until it gave up, which
      // reads as "no ring found" rather than "turn Bluetooth on".
      if (await widget.repo.bluetoothState() == BluetoothState.off) {
        final shown = await widget.repo.requestEnableBluetooth();
        if (!mounted) return;
        setState(() {
          _status = 'Bluetooth is off';
          _scanHint = shown
              ? 'Turn it on and scan again.'
              : 'Turn Bluetooth on in Settings, then scan again.';
        });
        _scanOnceBluetoothIsOn();
        return;
      }

      final scanAccess = await widget.repo.ensureScanAccess();
      if (!scanAccess.granted) {
        if (!mounted) return;
        setState(() {
          _scanAccess = scanAccess;
          _status = scanAccess.denialTitle;
          _scanHint = scanAccess.denialHint;
        });
        return;
      }

      if (!mounted) return;
      setState(() {
        _scanAccess = scanAccess;
        _status = 'Scanning for ${RingKind.allNames} rings';
        _scanHint = _scanningHint;
      });

      _countDownToScan(widget.repo.scanDelay);
      final devices = await widget.repo.scanDevices(
        seconds: _scanSeconds,
      );
      _scanCountdown?.cancel();
      // With no ring paired, "connected" is about a PRANA: only its SDK takes
      // over a ring that system Bluetooth has connected.
      final pranas = [
        for (final device in devices)
          if (ringKindOf(device) != RingKind.svara) device,
      ];
      dynamic connectedScanDevice;
      for (final device in pranas) {
        if (deviceLooksSystemConnected(device)) {
          connectedScanDevice = device;
          break;
        }
      }
      final alreadyConnected =
          pranas.isNotEmpty && await widget.repo.isConnected();
      connectedScanDevice = alreadyConnected
          ? connectedScanDevice ?? pranas.first
          : null;
      if (!mounted) return;
      setState(() {
        _devices = devices;
        if (connectedScanDevice != null) {
          _selectedDevice = connectedScanDevice;
        }
        _status = connectedScanDevice != null
            ? 'Connected to ${deviceLabel(connectedScanDevice)}'
            : devices.isEmpty
            ? 'No rings found'
            : 'Found ${devices.length} ring${devices.length == 1 ? '' : 's'}';
        _scanHint = connectedScanDevice != null
            ? 'Ring connected. You can go back to the home screen.'
            : devices.isEmpty
            ? 'Keep the ring awake and close to the phone. Bluetooth, Nearby Devices, and Location access may need to be enabled depending on the phone. If the ring is connected in system Bluetooth settings, disconnect it there and scan again here.'
            : 'Tap a ring to connect.';
      });
      if (connectedScanDevice != null) {
        if (!await _mayPair(connectedScanDevice)) return;
        // Item 111: awaited, so setup is decided about a ring that has been
        // saved rather than one still being written.
        await widget.onConnectedDeviceDetected(connectedScanDevice);
        if (!mounted) return;
        unawaited(_syncConnectedDeviceDetails());
        // Item 85 (a): a ring already connected in system Bluetooth arrives
        // here rather than through _connect, and only that path announced a
        // first connection — so setup was skipped entirely for anyone whose
        // ring was paired in Android's own settings first. The handler
        // checks currentRingNeedsOnboarding, so a ring already set up still
        // goes straight back.
        widget.onFirstConnected?.call();
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _status = 'SDK scan failed: $error';
        _scanHint = 'SDK scan failed: $error';
      });
    } finally {
      _scanCountdown?.cancel();
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  /// A PRANA calls out only once every 3 seconds, and the phone misses some of
  /// those calls. 15 seconds gives it five chances; 8 gave two or three, and a
  /// ring beside the phone was often not listed.
  static const _scanSeconds = 15;
  static const _scanningHint =
      'Looking for rings nearby. This takes $_scanSeconds seconds.';

  Timer? _scanCountdown;
  Timer? _bluetoothWatch;

  /// Scans by itself once Bluetooth comes on, from Android's question or from
  /// Settings, so the screen never says it is off when it is not.
  void _scanOnceBluetoothIsOn() {
    _bluetoothWatch?.cancel();
    var asking = false;
    _bluetoothWatch = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (asking) return;
      asking = true;
      final state = await widget.repo.bluetoothState();
      asking = false;
      if (!mounted || !timer.isActive || state == BluetoothState.off) return;
      timer.cancel();
      unawaited(_scan());
    });
  }

  /// Android lets an app start only a few scans in half a minute, so one asked
  /// for soon after others begins with a [wait].
  void _countDownToScan(Duration wait) {
    _scanCountdown?.cancel();
    if (wait <= Duration.zero || !mounted) return;
    final begins = DateTime.now().add(wait);
    void show() {
      final left = begins.difference(DateTime.now());
      final seconds = (left.inMilliseconds / 1000).ceil();
      setState(() {
        _status = seconds > 0
            ? 'Scanning in $seconds s'
            : 'Scanning for ${RingKind.allNames} rings';
        _scanHint = seconds > 0
            ? 'Android allows only a few scans in a row. This one starts by '
                'itself.'
            : _scanningHint;
      });
      if (seconds <= 0) _scanCountdown?.cancel();
    }

    _scanCountdown = Timer.periodic(const Duration(seconds: 1), (_) => show());
    show();
  }

  @override
  void dispose() {
    _scanCountdown?.cancel();
    _bluetoothWatch?.cancel();
    super.dispose();
  }

  Future<void> _openScanSettings() async {
    final access = _scanAccess;
    if (access == null) return;
    if (access.needsLocationSettings) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  Future<bool> _mayPair(dynamic device) async {
    final ask = widget.onBeforePair;
    final agreed = ask == null || await ask(context, device);
    if (!mounted) return false;
    if (!agreed) {
      setState(() {
        _selectedDevice = null;
        _status = 'Not paired';
        _scanHint = 'Nothing was cleared. Tap a ring to pair it.';
      });
    }
    return agreed;
  }

  Future<void> _connect(dynamic device) async {
    if (_isConnecting || !await _mayPair(device)) return;
    await _connectAgreed(device);
  }

  Future<void> _connectAgreed(dynamic device) async {
    if (_isConnecting) return;
    setState(() {
      _isConnecting = true;
      _busyDevice = device;
      _selectedDevice = device;
      _status = 'Connecting to ${deviceLabel(device)}';
    });

    // Connecting includes the first sync. Someone who goes back meanwhile
    // still has a new ring to set up.
    final onFirstConnected = widget.onFirstConnected;
    final connected = await widget.onConnect(device);
    if (!mounted) {
      if (connected) onFirstConnected?.call();
      return;
    }
    setState(() {
      _status = connected
          ? 'Connected to ${deviceLabel(device)}'
          : 'Connection failed';
      _scanHint = connected
          ? 'Ring connected. You can go back to the home screen.'
          : 'Connection failed. Try scanning again with the ring nearby.';
      _isConnecting = false;
      _busyDevice = null;
    });
    if (connected) {
      setState(() {
        _connected = true;
        _pairedRing = SavedPranaRing.fromDevice(
          device,
          basicInfo: _basicInfo,
          vitals: _vitals,
          previous: _pairedRing,
        );
      });
      await _syncConnectedDeviceDetails();
      onFirstConnected?.call();
    }
  }

  Future<void> _reconnectPaired() async {
    if (_isReconnecting || _isUnpairing) return;
    setState(() {
      _isReconnecting = true;
      _status = 'Reconnecting to ${_pairedRing?.displayName ?? 'your ring'}';
    });

    final connected = await widget.onReconnectPaired();
    if (!mounted) return;
    setState(() {
      _connected = connected;
      _status = connected
          ? 'Connected to ${_pairedRing?.displayName ?? 'your ring'}'
          : 'Reconnect failed';
      _isReconnecting = false;
    });
    // Item 111: a failed Reconnect said only "Reconnect failed" in small
    // type. It now says what to do, as every other Reconnect does.
    if (!connected) {
      showVyanaSnackBar(
        context,
        message: "Couldn't reach your ring. Keep it close, on its charger "
            'with the lights on, and try again.',
        success: false,
        duration: const Duration(seconds: 8),
        // Reconnect is still on the ring card; the snack bar shows how.
        action: SnackBarAction(
          label: 'Show me',
          onPressed: () => unawaited(
              showPairingWalkthrough(context, reconnecting: true)),
        ),
      );
    }
    if (connected) {
      unawaited(_syncConnectedDeviceDetails());
    }
  }

  Future<void> _unpair() async {
    if (_isUnpairing || _isScanning) return;
    setState(() {
      _isUnpairing = true;
      _status = 'Unpairing ${_pairedRing?.displayName ?? 'your ring'}';
      _scanHint = 'Waiting for the ring to unpair';
    });

    final unpaired = await widget.onUnpair(context);
    if (!mounted) return;
    setState(() {
      _isUnpairing = false;
      if (unpaired == null) {
        _status = '${_pairedRing?.displayName ?? 'Your ring'} is paired';
      } else if (unpaired) {
        _pairedRing = null;
        _connected = false;
        _selectedDevice = null;
        _devices = [];
        // The next ring is not shown with this one's battery and firmware.
        _basicInfo = null;
        _vitals = RingVitals.empty();
        _status = 'Ring unpaired';
        _scanHint = 'Scanning for available rings.';
      } else {
        _status = 'Unpair failed';
        _scanHint = 'Other rings stay hidden until unpair succeeds.';
      }
    });

    if (unpaired ?? false) {
      unawaited(_scan());
    }
  }


  /// Bug 26: "Last synced 06:41" under the status, so the Sync now button
  /// beside it has something to be about.
  String _syncLine() {
    if (_isSyncing) return 'Syncing your ring…';
    final at = _lastSyncedAt;
    if (at != null) return 'Last synced ${timeOfDayLabel(at)}';
    if (_syncUpToDate) return 'Up to date';
    // Bug 37: never the scan hint. With a ring paired the hint is "Unpair
    // this PRANA ring before scanning for another one." — which sat directly
    // under the heading, reading as an instruction about this screen. The
    // "Rings near me" section already explains unpairing. With no ring
    // paired the hint is the full "Keep the ring awake…" paragraph, which
    // the Nearby rings panel carries and which mono10 is not a style for.
    return '';
  }

  Future<void> _syncNow() async {
    if (_isSyncing) return;
    setState(() {
      _isSyncing = true;
      _syncUpToDate = false;
    });
    final withFeedback = widget.onSyncWithFeedback;
    if (withFeedback != null) {
      try {
        final at = await withFeedback(context);
        if (!mounted) return;
        setState(() {
          if (at != null) _lastSyncedAt = at;
          _syncUpToDate = at != null;
        });
      } finally {
        if (mounted) setState(() => _isSyncing = false);
      }
      return;
    }
    try {
      // A sync the user asked for always fetches sleep (bug 19).
      final result = await widget.repo.sync();
      if (!mounted) return;
      setState(() {
        _basicInfo = result.basicInfo ?? _basicInfo;
        _vitals = result.vitals.merge(_vitals);
        _lastSyncedAt = DateTime.now();
        _syncUpToDate = true;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _syncUpToDate = false);
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  /// Bug 26: switching rings. Scanning while a ring is paired is blocked on
  /// purpose today, and the SDK may only handle one ring at a time — that
  /// needs checking on a device before it is turned on, so until then the
  /// section says what to do instead of listing nothing.
  Future<void> _switchToRing(dynamic device) async {
    // Asked while the old ring is still paired, so Cancel leaves it so.
    if (!await _mayPair(device)) return;
    if (_pairedRing != null) await _unpair();
    if (!mounted || _pairedRing != null) return;
    await _connectAgreed(device);
  }

  /// Bug 26: renaming lives beside the name it changes.
  Future<void> _rename() async {
    final rename = widget.onRename;
    final paired = _pairedRing;
    if (rename == null || paired == null) return;
    var edited = paired.kind.storesName
        ? ringNameWithoutEnding(paired.displayName, paired.macAddress)
        : paired.displayName;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename ring'),
        content: TextFormField(
          initialValue: edited,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Ring name'),
          textInputAction: TextInputAction.done,
          onChanged: (value) => edited = value,
          onFieldSubmitted: (value) =>
              Navigator.of(dialogContext).pop(normalizeRingName(value)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(normalizeRingName(edited)),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final result = await rename(name);
    if (!mounted) return;
    if (!result.successful) {
      showVyanaSnackBar(
        context,
        message: result.message,
        icon: 'alert',
      );
      return;
    }
    // The name the ring accepted, which is not always the one typed — it
    // trims and may shorten.
    setState(() => _pairedRing = _pairedRing?.copyWith(
          name: result.name.isEmpty ? name : result.name,
        ));
  }

  Future<void> _syncConnectedDeviceDetails() async {
    try {
      // The app's own sync is reading the ring's history by now, and a SVARA
      // would have to be read all over again.
      if (_pairedRing?.kind == RingKind.svara) {
        final info = await widget.repo.probeConnectedBasicInfo();
        if (!mounted || info == null) return;
        setState(() {
          _basicInfo = info;
          _vitals = RingVitals(battery: info.batteryPower).merge(_vitals);
        });
        return;
      }
      final result = await widget.repo.sync();
      if (!mounted) return;
      setState(() {
        _basicInfo = result.basicInfo ?? _basicInfo;
        _vitals = result.vitals.merge(_vitals);
      });
    } on Object {
      // The dashboard still owns the main sync status; this detail refresh is best-effort.
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final accessDenied = _scanAccess != null && !_scanAccess!.granted;
    final syncLine = _syncLine();

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
            children: [
              Row(
                children: [
                  IconBtn(icon: 'chevL', onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Bug 26: the title says which of the two things
                        // this screen is. The model name comes from the
                        // paired ring, so a future model shows its own.
                        Text(
                          _pairedRing == null ? 'PAIR A RING' : 'YOUR RING',
                          style: VyanaType.eyebrow.copyWith(color: t.gold),
                        ),
                        Text(
                          // Bug 49 (2): Vyana is the app; the ring is PRANA.
                          _pairedRing == null
                              ? '${RingKind.allNames} rings'
                              : '${_pairedRing!.modelName} ring',
                          style: VyanaType.appBarSerif.copyWith(color: t.text),
                        ),
                      ],
                    ),
                  ),
                  // Always here: a paired ring that won't reconnect needs the
                  // same charger-and-lights check as a new one.
                  BorderedPill(
                    label: _pairedRing == null ? 'How to pair' : 'Connection help',
                    icon: 'info',
                    color: t.green,
                    onTap: () => unawaited(showPairingWalkthrough(
                      context,
                      reconnecting: _pairedRing != null,
                    )),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const SetupChargerNote(),
              if (accessDenied)
                AccessDeniedPanel(
                  title: _scanAccess!.denialTitle,
                  message: _scanAccess!.message,
                  icon: _scanAccess!.denialIcon,
                  hint: _scanAccess!.denialHint,
                  primaryLabel: _scanAccess!.needsLocationSettings
                      ? 'Open location settings'
                      : 'Open app settings',
                  onPrimary: () => unawaited(_openScanSettings()),
                  secondaryLabel: 'Try again',
                  onSecondary: _scan,
                )
              else
                Panel(
                  pad: 14,
                  grad: true,
                  child: Row(
                    children: [
                      VyanaIconBadge(
                        name: _isScanning ? 'refresh' : 'bluetooth',
                        color: t.green,
                        size: 40,
                        iconSize: 20,
                        borderRadius: 13,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _status,
                              style: VyanaType.label.copyWith(color: t.text),
                            ),
                            // Bug 26: "Sync now" existed only inside the
                            // stale banner, so when everything looked fine
                            // but the user doubted it there was nothing to
                            // tap. It belongs beside the sync time.
                            if (syncLine.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                syncLine,
                                style: VyanaType.mono10
                                    .copyWith(color: t.textMuted),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (_isScanning)
                        SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: t.green,
                          ),
                        )
                      else if (_pairedRing != null)
                        BorderedPill(
                          label: _isSyncing ? 'Syncing…' : 'Sync now',
                          color: t.green,
                          onTap: _isSyncing ? null : _syncNow,
                        ),
                    ],
                  ),
                ),
              // Mock 16a: the ring floats between the status panel and the
              // ring card — rotated, with no box or background behind it.
              // Bug 37: the photo carries the mock's own 22 / 18 margins, so
              // the gap below it is not doubled.
              // The photo is of a PRANA, with its ECG mark on it.
              if (_pairedRing?.kind == RingKind.prana)
                const _FloatingRingPhoto()
              else
                const SizedBox(height: 16),
              if (_pairedRing != null)
                PairedPranaPanel(
                  ring: _pairedRing!,
                  connected: _connected,
                  basicInfo: _basicInfo,
                  vitals: _vitals,
                  busy: _isUnpairing || _isReconnecting,
                  reconnecting: _isReconnecting,
                  onReconnect: _reconnectPaired,
                  onUnpair: _unpair,
                  onRename: _rename,
                )
              else if (!accessDenied)
                DevicePanel(
                  devices: _devices,
                  selectedDevice: _busyDevice ?? _selectedDevice,
                  basicInfo: _basicInfo,
                  vitals: _vitals,
                  isConnecting: _isConnecting,
                  isScanning: _isScanning,
                  scanHint: _scanHint,
                  onScan: _scan,
                  onConnect: _connect,
                ),
              if (_pairedRing != null) ...[
                const SizedBox(height: 18),
                _NearbyRings(
                  devices: _devices,
                  pairedAddress: _pairedRing!.displayAddress,
                  pairedName: _pairedRing!.displayName,
                  scanning: _isScanning,
                  // Scanning while paired is blocked until the device check
                  // in bug 26 confirms it does not disturb the connection.
                  scanAllowed: kScanWhilePairedVerified,
                  onScan: _scan,
                  onUnpair: _unpair,
                  onPick: _switchToRing,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
/// Bug 26: whether scanning while a ring is paired has been confirmed safe
/// on a device.
///
/// Today `_scan` returns early while paired, and the code never said why.
/// The reason is that the SDK may only handle one ring at a time, so a scan
/// could disturb the live connection, the vitals stream or a sync. That has
/// to be checked on real hardware, not reasoned about — so until someone
/// does, "Rings near me" explains how to switch rings instead of
/// listing them. Flip this to true once the check passes; nothing else needs
/// to change.
const bool kScanWhilePairedVerified = false;

/// "Rings near me" (mock 16a), under the ring card.
class _NearbyRings extends StatelessWidget {
  const _NearbyRings({
    required this.devices,
    required this.pairedAddress,
    required this.pairedName,
    required this.scanning,
    required this.scanAllowed,
    required this.onScan,
    required this.onUnpair,
    required this.onPick,
  });

  final List<dynamic> devices;
  final String pairedAddress;
  final String pairedName;
  final bool scanning;
  final bool scanAllowed;
  final VoidCallback onScan;
  final VoidCallback onUnpair;
  final ValueChanged<dynamic> onPick;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final others = [
      for (final d in devices)
        if (deviceAddress(d) != pairedAddress) d,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: MonoEyebrow('RINGS NEAR ME', size: 10.5),
            ),
            if (scanAllowed)
              BorderedPill(
                label: scanning ? 'Scanning…' : 'Scan',
                onTap: scanning ? null : onScan,
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (!scanAllowed)
          Panel(
            pad: 14,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unpair $pairedName to look for other rings.',
                  style: VyanaType.caption
                      .copyWith(color: t.textSec, height: 1.45),
                ),
                const SizedBox(height: 12),
                Cta(
                  label: 'Unpair',
                  icon: 'x',
                  solid: false,
                  onTap: onUnpair,
                ),
              ],
            ),
          )
        else if (others.isEmpty)
          Text(
            scanning
                ? 'Looking for rings nearby…'
                : 'No other rings found. Tap Scan to look again.',
            style: VyanaType.caption.copyWith(color: t.textMuted, height: 1.45),
          )
        else
          for (final d in others)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: HairlineCard(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                onTap: () => onPick(d),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            deviceLabel(d),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VyanaType.caption
                                .copyWith(color: t.text, fontSize: 14.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            deviceAddress(d),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                VyanaType.mono10.copyWith(color: t.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Signal as a word: a dBm figure means nothing to
                    // someone deciding which ring is theirs. No reading says
                    // so — it used to say "Weak", because the absent value
                    // is -999 and that is below every threshold.
                    Text(
                      signalWord(deviceRssi(d)) ?? '—',
                      style: VyanaType.mono12.copyWith(color: t.textSec),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

/// Mock 16a: the ring photographed from the inside, floating between the
/// status panel and the ring card — rotated about -28°, with no box or
/// background, so it reads as the object itself rather than an illustration
/// of one.
///
/// The art is `assets/ring_images/ring_inside.png`, a transparent cut-out.
/// It is not in the repo yet (the other two ring images are JPEGs with their
/// own backgrounds, which cannot float), so this renders nothing until the
/// file is dropped into that folder — which is already declared in pubspec,
/// so no code or config change is needed when it arrives.
class _FloatingRingPhoto extends StatelessWidget {
  const _FloatingRingPhoto();

  /// Mock 16a: 66% of the content width, never more than 240 px, with 22 px
  /// above and 18 px below. Bug 37: it was a fixed 132 px tall, which on
  /// every phone read as a thumbnail rather than the ring itself.
  static const double kWidthFraction = 0.66;
  static const double kMaxWidth = 240;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          constraints.maxWidth * kWidthFraction,
          kMaxWidth,
        );
        return Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 18),
          child: Center(
            child: Transform.rotate(
              angle: -28 * math.pi / 180,
              child: Image.asset(
                'assets/ring_images/ring_inside.png',
                width: width,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
    );
  }
}
