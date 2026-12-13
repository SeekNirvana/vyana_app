part of '../../main.dart';

/// Phases of a hands-off "Monitor all vitals" run.
enum AllVitalsPhase { idle, reconnecting, running, syncing, done, failed }

/// Owns the PRANA ring connection lifecycle, live vitals, sync, measurements
/// and ECG — ported from the original `_RingDashboardState` so behaviour is
/// preserved. UI now reads it through [ringControllerProvider]; navigation and
/// dialogs live in the widgets, not here.
class RingController extends ChangeNotifier {
  RingController({
    RingHistoryCacheService? historyCache,
    EcgRecordService? ecgRecords,
  })  : _historyCache = historyCache,
        _ecgRecords = ecgRecords;

  final RingRepository _repo = RingRepository();
  final RingHistoryCacheService? _historyCache;
  final EcgRecordService? _ecgRecords;

  /// True once the current ECG capture has been written to the vault, so we
  /// persist a completed recording exactly once even if the result is re-read.
  bool _ecgPersisted = false;

  SavedPranaRing? _pairedRing;
  bool _isReady = false;
  bool _isConnecting = false;
  bool _isAutoReconnecting = false;
  bool _isUserReconnecting = false;
  Future<bool>? _reconnectInFlight;
  bool _isSyncing = false;
  bool _isMeasuring = false;
  bool _isConnected = false;
  String _status = 'Initializing SDK';
  String _testStatus = 'No measurement in progress';
  String? _activeMeasurementLabel;
  ParsedEcgResult? _ecgResult;
  Timer? _measurementTimeout;
  Timer? _connectionStateTimer;
  Timer? _ecgPreparationTimer;
  Timer? _ecgContactTimeout;
  Timer? _ecgSnapshotTicker;
  DateTime? _lastReconnectAttempt;
  Duration _reconnectBackoff = _reconnectAttemptInterval;
  bool _reconnectFailedThisLaunch = false;
  int _tonightSleepRetries = 0;
  Timer? _tonightSleepRetryTimer;
  bool _awaitingTonightSleep = false;
  DateTime? _tonightSleepGaveUpAt;
  DateTime? _lastConnectionConfirmedAt;
  DateTime? _lastBatteryPoll;
  DateTime? _batteryReadAt;
  DateTime? _lastPeriodicSync;
  bool _isBatteryPolling = false;
  int? _ecgPreStartRemainingSeconds;
  bool _ecgWaitingForContact = false;
  bool _ecgSdkStarted = false;
  bool _ecgSuccessful = false;
  bool _readingEcgResult = false;
  DateTime? _ecgStartedAt;
  DateTime? _ecgEndedAt;
  final List<double> _ecgRawSamples = [];
  final List<double> _ecgFilteredSamples = [];
  int? _ecgRr;
  int? _ecgHrv;
  int? _ecgHeartRate;
  String? _ecgBloodPressure;
  bool? _ecgContactAttached;
  String? _ecgEndReason;
  String? _ecgFailureReason;

  dynamic _selectedDevice;
  DeviceBasicSnapshot? _basicInfo;
  DeviceFeatureSnapshot? _features;
  RingVitals _vitals = RingVitals.empty();
  RingHistory _history = RingHistory.empty();
  bool _historyHydratedFromCache = false;
  DateTime? _cachedHistorySyncedAt;
  HistoryLogStatus _historyLogStatus = HistoryLogStatus.empty();
  final HistorySyncLogger _historyLogger = HistorySyncLogger();
  late final ValueNotifier<MeasurementPageSnapshot> measurementSnapshot =
      ValueNotifier(_currentMeasurementSnapshot());
  final List<String> _eventLog = [];

  // ── Monitor-all-vitals run state ──────────────────────────────────────────
  AllVitalsPhase _allVitalsPhase = AllVitalsPhase.idle;
  int _allVitalsTotal = 0;
  int _allVitalsDone = 0;
  String? _allVitalsCurrentLabel;
  String? _allVitalsMessage;
  DateTime? _allVitalsFinishedAt;
  Completer<void>? _allVitalsStepCompleter;
  final List<String> _allVitalsRetakes = [];

  /// The metric being actively measured, and whether a fresh *plausible* value
  /// arrived for it this attempt — the contact/quality signal that drives
  /// retries (batch) and the "retake" hint (single test).
  DeviceAppControlMeasureHealthDataType? _activeMeasureType;
  bool _measureCaptured = false;
  MeasurementOutcome? _lastMeasurement;

  /// Item 110: when the offline alert was last handed to the OS.
  DateTime? _offlineAlertArmedAt;

  /// Item 133: the value the ring actually sent during this measurement,
  /// and whether its raw reply has been logged yet (once per measurement).
  CapturedReading? _measuredReading;
  bool _measureReplyLogged = false;

  /// Item 133: readings taken by hand, kept so they reach the vital's list.
  /// The ring's background history does not include them.
  final List<CapturedReading> _capturedReadings = [];
  static const _capturedReadingsKey = 'vyana.ring.captured_readings_v1';
  static const _capturedReadingsKeep = Duration(days: 14);
  bool _capturedReadingsLoaded = false;
  static const _kMaxVitalRetries = 2;

  static const _healthMonitoringEnabledKey = 'health_monitoring_enabled_v1';
  static const _healthMonitoringIntervalKey = 'health_monitoring_interval_v1';
  static const _healthMonitoringAckKey = 'health_monitoring_ring_ack_v1';
  static const _periodicSyncIntervalMinutesKey = 'ring_sync_interval_minutes_v1';
  static const _ringOnboardingCompletedKey = 'ring_onboarding_completed_v1';
  static const _onboardedRingIdsKey = 'ring_onboarding_done_ids_v1';
  static const _foregroundServiceEnabledKey = 'foreground_service_enabled_v1';
  static const _foregroundServiceAllowedKey = 'foreground_service_allowed_v1';

  /// Bug 21 (3): marks that the pre-v1.1.2 `false` default has been migrated
  /// once, so a `false` the user chooses afterwards is respected.
  static const _foregroundDefaultMigratedKey =
      'foreground_service_default_migrated_v1';

  HealthMonitoringSettings _healthMonitoring = const HealthMonitoringSettings(
    enabled: true,
    intervalMinutes: kHealthMonitoringDefaultInterval,
    ringAcknowledged: false,
  );
  bool _healthMonitoringApplying = false;
  int _periodicSyncIntervalMinutes = kPeriodicSyncDefaultIntervalMinutes;
  bool _ringOnboardingCompleted = false;

  /// Rings whose setup has been done, by [SavedPranaRing.identityKey]. Setup
  /// belongs to the ring, so this survives unpairing: pair the same ring
  /// again and it is not asked for again.
  Set<String> _onboardedRingIds = <String>{};
  bool _foregroundServiceEnabled = false;
  bool _foregroundServiceAllowed = true;

  bool _disposed = false;

  /// Scheduler flag: true while an activity session owns the ring, so one-shot
  /// measurements/ECG are serialized behind it.
  bool _sessionActive = false;
  bool get sessionActive => _sessionActive;

  /// Item 141: when the last practice ended, so the sitting-still nudge
  /// holds off for half an hour after one.
  DateTime? _sessionEndedAt;
  DateTime? get sessionEndedAt => _sessionEndedAt;
  void setSessionActive(bool value) {
    if (_sessionActive && !value) _sessionEndedAt = DateTime.now();
    _sessionActive = value;
  }

  /// While set, every native ring event is also forwarded here so the active
  /// session can persist raw frames.
  void Function(Map<dynamic, dynamic> event)? sessionEventSink;

  /// Called on every background heartbeat and after every sync, whether or
  /// not it succeeded. Bug 6: alerts used to be evaluated only from a
  /// `ref.listen` in the shell, so elapsed-time alerts (the two-hour offline
  /// check) were never evaluated while the UI was gone — which is precisely
  /// when they matter. The provider wires this to RingAlertService.
  Future<void> Function()? onBackgroundTick;

  // ── Public state getters ──────────────────────────────────────────────────
  RingRepository get repo => _repo;
  SavedPranaRing? get pairedRing => _pairedRing;
  bool get isReady => _isReady;

  /// Why the ring SDK did not start, when it did not.
  ///
  /// Item 85 (i): the failure only reached [status], which nothing beside
  /// the greyed-out Pair row shows. So on a phone where the SDK will not
  /// start, Scan & pair was simply dead — no reason, no way to try again,
  /// and no way to tell it from a bug in the app.
  String? get sdkFailure => _sdkFailure;
  String? _sdkFailure;

  /// Tries the SDK again, for the Retry beside [sdkFailure].
  Future<void> retrySdkInit() async {
    if (_isReady) return;
    _set(() => _sdkFailure = null);
    await initialize();
  }
  bool get isConnecting => _isConnecting;

  /// Whether the phone's Bluetooth radio is off.
  ///
  /// The app knew this already — _applyBluetoothStateToModel has set the
  /// status string "Bluetooth is off" for a long time — but nothing read it,
  /// so the pill kept saying CONNECT, every tap started a connection that
  /// could not succeed, and the poll quietly retried forever. Nothing on
  /// screen said the one thing that would have fixed it in a tap.
  bool get bluetoothIsOff => _bluetoothIsOff;
  bool _bluetoothIsOff = false;

  /// Ask the system to turn Bluetooth on.
  ///
  /// Android shows its own "an app wants to turn on Bluetooth" dialog, or
  /// the Bluetooth settings screen where that is not permitted. iOS allows
  /// neither, so there this returns false and the caller says what to do.
  Future<bool> askToEnableBluetooth() async {
    final shown = await _repo.requestEnableBluetooth();
    if (!shown) {
      _set(() => _status = Platform.isIOS
          ? 'Turn Bluetooth on in Settings, then come back.'
          : 'Could not open Bluetooth settings.');
    }
    return shown;
  }
  bool get isSyncing => _isSyncing;
  bool get isMeasuring => _isMeasuring;
  bool get isConnected => _isConnected;
  String get status => _status;
  String get testStatus => _testStatus;
  String? get activeMeasurementLabel => _activeMeasurementLabel;
  dynamic get selectedDevice => _selectedDevice;
  DeviceBasicSnapshot? get basicInfo => _basicInfo;
  DeviceFeatureSnapshot? get features => _features;
  RingVitals get vitals => _vitals;
  RingHistory get history => _history;
  bool get historyHydratedFromCache => _historyHydratedFromCache;
  DateTime? get cachedHistorySyncedAt => _cachedHistorySyncedAt;
  HistoryLogStatus get historyLogStatus => _historyLogStatus;
  List<String> get eventLog => List.unmodifiable(_eventLog);

  /// Appends a diagnostic line to the event log. Bug 17 (4) wants it recorded
  /// whether the ring returned a night, so a delay can be pinned on the ring
  /// rather than guessed at.
  void _logEvent(String text) {
    _set(() {
      _eventLog.insert(0, '${DateTime.now().toIso8601String()}  $text');
      if (_eventLog.length > 30) _eventLog.removeLast();
    });
  }

  // ── Monitor-all-vitals getters ────────────────────────────────────────────
  AllVitalsPhase get allVitalsPhase => _allVitalsPhase;
  bool get allVitalsRunning =>
      _allVitalsPhase == AllVitalsPhase.reconnecting ||
      _allVitalsPhase == AllVitalsPhase.running ||
      _allVitalsPhase == AllVitalsPhase.syncing;
  int get allVitalsTotal => _allVitalsTotal;
  int get allVitalsDone => _allVitalsDone;
  String? get allVitalsCurrentLabel => _allVitalsCurrentLabel;
  String? get allVitalsMessage => _allVitalsMessage;
  DateTime? get allVitalsFinishedAt => _allVitalsFinishedAt;

  /// Current felt "state of being" from the latest vitals + readiness.
  WellnessState currentWellnessState() {
    final dashboard = HomeDashboard.from(this);
    return WellnessState.from(
      heartRate: _vitals.heartRate,
      bloodOxygen: _vitals.bloodOxygen,
      hrv: _vitals.hrv,
      temperature: _vitals.temperature,
      stressIndex: _vitals.pressure,
      readinessScore: dashboard.readinessScore,
      // Item 74: passed on, so a score built from HRV with no night behind
      // it reads as "Partial read" in the notification and the widget too,
      // rather than earning a verdict the screen would not give it.
      readinessIsHrvOnly: dashboard.readinessIsHrvOnly,
    );
  }

  /// Paired device, live connection, synced records, or hydrated cache.
  bool get hasRingContext =>
      _pairedRing != null ||
      _isConnected ||
      _history.totalRecords > 0 ||
      _historyHydratedFromCache;

  bool get supportsFindRing =>
      _features?.supports('isSupportFindDevice') ?? false;

  /// The ring can take an ECG. There is no `isSupportStart…` key for ECG the
  /// way the seven spot vitals have; the capability lives under these three
  /// feature flags, which is what the Record control gates on.
  bool get supportsEcg =>
      _features?.supportsAny(const [
        'isSupportRealTimeECG',
        'isSupportHistoricalECG',
        'isSupportECGDiagnosis',
      ]) ??
      false;

  /// When the ring last handed its data over — a live sync, or the sync the
  /// hydrated cache came from. Null until the first sync ever.
  DateTime? get lastSyncedAt => _cachedHistorySyncedAt;

  /// When the ring was last confirmed connected; null before the first
  /// connection this launch. Lets the UI tell a momentary drop (reconnect in
  /// progress) from a ring that is genuinely out of reach.
  DateTime? get lastConnectionConfirmedAt => _lastConnectionConfirmedAt;

  /// True once a reconnect to the paired ring has failed since launch and no
  /// connection has been confirmed since. Distinguishes "still trying to
  /// reach the ring" (first seconds after launch) from "the ring is genuinely
  /// out of reach" — the UI must not show a battery pill for a ring it has
  /// not actually spoken to.
  bool get reconnectFailedThisLaunch => _reconnectFailedThisLaunch;

  /// Bug 48: a reconnect the user asked for is running. Tapping CONNECT used
  /// to fire [reconnectSavedRing] with `unawaited` and change nothing on
  /// screen, so a ring out of reach failed silently.
  bool get isUserReconnecting => _isUserReconnecting;

  /// Stops claiming a user-driven reconnect is still being waited for.
  ///
  /// Item 84 (bug 48): reconnectWithFeedback gives up after twenty seconds,
  /// but the BLE attempt underneath can run far longer — and the pill, the
  /// eyebrow and the banner all read this flag, so they went on saying
  /// CONNECTING after the person had already been told it failed. The
  /// attempt is left to finish on its own; only the claim that we are still
  /// waiting is withdrawn.
  void giveUpUserReconnect() {
    if (!_isUserReconnecting) return;
    _set(() => _isUserReconnecting = false);
  }

  /// The outcome of the most recent one-shot measurement, kept after it ends
  /// so the detail screen can show success or failure instead of dropping
  /// back to its default subtitle (bug 15). Cleared when a new one starts.
  MeasurementOutcome? get lastMeasurement => _lastMeasurement;

  /// Item 133: readings taken by hand for [kind], oldest first.
  List<CapturedReading> capturedReadingsFor(VitalsMetricKind kind) {
    if (!_capturedReadingsLoaded) unawaited(_loadCapturedReadings());
    return [
      for (final r in _capturedReadings)
        if (r.kind == kind) r,
    ];
  }

  Future<void> _loadCapturedReadings() async {
    if (_capturedReadingsLoaded) return;
    _capturedReadingsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_capturedReadingsKey);
      if (raw == null || raw.isEmpty) return;
      final cutoff = DateTime.now().subtract(_capturedReadingsKeep);
      final loaded = [
        for (final item in jsonDecode(raw) as List)
          if (CapturedReading.fromJson(item) case final r?)
            if (r.at.isAfter(cutoff)) r,
      ];
      if (_disposed) return;
      _set(() {
        _capturedReadings
          ..insertAll(0, loaded)
          ..sort((a, b) => a.at.compareTo(b.at));
      });
    } on Object catch (error) {
      debugPrint('[Measure] could not read stored readings: $error');
    }
  }

  Future<void> _keepCapturedReading(CapturedReading reading) async {
    await _loadCapturedReadings();
    final cutoff = DateTime.now().subtract(_capturedReadingsKeep);
    _capturedReadings
      ..add(reading)
      ..removeWhere((r) => r.at.isBefore(cutoff));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _capturedReadingsKey,
        jsonEncode([for (final r in _capturedReadings) r.toJson()]),
      );
    } on Object catch (error) {
      debugPrint('[Measure] could not keep the reading: $error');
    }
  }

  /// Forgets the last result — called when the user leaves the detail screen.
  void clearLastMeasurement() {
    if (_lastMeasurement == null) return;
    _set(() => _lastMeasurement = null);
  }

  /// Whether the ring has handed over a sleep record whose sleep day is today.
  /// "Synced" means complete, so the eyebrow must not say so until this is
  /// true (bug 17).
  bool get hasTonightSleep {
    final nights = _history.sleepNights;
    return sleepNightForToday(nights) != null;
  }

  /// True while last night is still expected, so Home shows "Reading last
  /// night…" rather than a score built on no night at all.
  ///
  /// Bug 36: this used to begin only when a sync started. At launch the app
  /// is still reconnecting, so for the first minutes of every morning the
  /// flag was false and Home showed the HRV-only score — with a quality word
  /// like "Depleted" — while the ring was still handing the night over. A
  /// paired ring before noon is reason enough to wait; the retries in
  /// [_evaluateTonightSleep] decide when waiting stops.
  bool get isAwaitingTonightSleep {
    if (hasTonightSleep) return false;
    if (DateTime.now().hour >= kTonightSleepGiveUpHour) return false;
    if (_gaveUpOnTonightSleepToday) return false;
    if (_awaitingTonightSleep) return true;
    if (_pairedRing == null) return false;
    // Only while the ring might still answer. Once a reconnect has actually
    // failed there is nothing to wait for, and the stale/offline banner —
    // not a pending score — is the honest state.
    return _isConnected || _isConnecting || _isSyncing ||
        !_reconnectFailedThisLaunch;
  }

  /// Whether the retries for today's night are spent. Keyed to the day so
  /// tomorrow morning starts waiting again.
  bool get _gaveUpOnTonightSleepToday {
    final at = _tonightSleepGaveUpAt;
    if (at == null) return false;
    final now = DateTime.now();
    return DateTime(at.year, at.month, at.day) ==
        DateTime(now.year, now.month, now.day);
  }

  /// Why last night is missing or partial, for Home and for Nova (item 51).
  MissingNightReason get missingNightReason {
    final nights = _history.sleepNights;
    final night = sleepNightForToday(nights);
    return missingNightReasonFor(
      status: sleepNightStatus(night, history: _history),
      history: _history,
      pending: isAwaitingTonightSleep,
      lastSyncedAt: lastSyncedAt,
      batteryPercent: batteryPercent,
    );
  }

  /// How many of the scheduled catch-up retries have run.
  int get tonightSleepRetries => _tonightSleepRetries;

  /// Retry schedule after a sync that came back without last night. The ring
  /// often has not closed and scored the night in the first minutes after
  /// waking, so waiting for the 20-minute periodic sync looks like a failure.
  static const List<Duration> kTonightSleepRetryDelays = [
    Duration(minutes: 3),
    Duration(minutes: 10),
    Duration(minutes: 30),
  ];

  /// Only chase last night in the morning; by the afternoon a missing night
  /// is a missing night (bug 14a takes over).
  static const int kTonightSleepGiveUpHour = 12;

  /// Normalised battery status from the newest source that reported one —
  /// `normal`, `low`, `charging`, `full` or `-`. Bug 43: the pill needs this
  /// to show the ring on its charger rather than a bare percentage.
  String? get batteryStatus =>
      _basicInfo?.batteryStatus ?? _pairedRing?.batteryStatus;

  /// Whether the ring is on its charger *right now* — what the pill shows.
  bool get isCharging => _isConnected && wasChargingWhenLastSeen;

  /// Whether the ring is charging, as far as the app can know.
  ///
  /// Item 118: only while it is connected. Bug 43 kept believing
  /// "charging" for two hours after the ring went out of reach, since a
  /// ring on its charger often drops out of range; but for those two hours
  /// the low-battery and out-of-reach alerts were muted, for a ring that
  /// might as easily have been taken off the charger and left somewhere.
  /// Out of reach, the app does not know, and does not pretend to.
  bool get wasChargingWhenLastSeen {
    if (normalizedBatteryStatus(batteryStatus) != 'charging') return false;
    return _isConnected;
  }

  /// Battery percent from the newest source that reported one.
  int? get batteryPercent {
    final v = _vitals.battery;
    if (v != null && v > 0) return v;
    final b = _basicInfo?.batteryPower;
    return b != null && b > 0 ? b : null;
  }

  /// When the ring last actually reported its battery, as opposed to when the
  /// cached value was last read back. Bug 44 (3): a percentage from hours ago
  /// must not raise the low-battery alert, nor clear one that is standing.
  DateTime? get batteryReadAt => _batteryReadAt;

  void _markBatteryRead() {
    _batteryReadAt = DateTime.now();
    unawaited(_refreshScheduledBatteryAlert());
  }

  /// Bug 47: on iPhone nothing of ours runs in the background, so the evening
  /// battery check has to be handed to the OS from the newest reading and
  /// withdrawn as soon as the ring is charged. On Android the foreground
  /// service evaluates it live each heartbeat (bug 44 (4)), so scheduling it
  /// there would only duplicate it.
  Future<void> _refreshScheduledBatteryAlert() async {
    if (!Platform.isIOS) return;
    final battery = batteryPercent;
    final notify = VitalsNotificationService.instance;
    if (battery == null ||
        battery <= 0 ||
        battery > kBatteryRecoveredPercent ||
        _pairedRing == null ||
        // Item 84 (bug 47): a ring on its charger is on its way up by
        // choice. The live Android check already declines in that case;
        // the scheduled one did not, so an iPhone could be told at nine in
        // the evening about a battery that had been charging since seven.
        // Cancelling rather than skipping also withdraws one scheduled
        // before the ring went on charge.
        wasChargingWhenLastSeen) {
      await notify.cancelOvernightBattery();
      return;
    }
    if (battery >= kOvernightBatteryMin) return;
    await notify.scheduleOvernightBattery(
      battery: battery,
      at: nextEveningBatteryCheck(DateTime.now()),
    );
  }

  bool get supportsFactoryReset =>
      _features?.supports('isSupportFactorySettings') ?? false;

  bool get supportsHealthMonitoring =>
      _features?.supportsAny(const [
        'isSupportHeartRate',
        'isSupportBloodOxygen',
        'isSupportBloodPressure',
        'isSupportTemperature',
        'isSupportRealTimeDataUpload',
      ]) ??
      false;

  HealthMonitoringSettings get healthMonitoring => _healthMonitoring;

  bool get healthMonitoringApplying => _healthMonitoringApplying;

  int get periodicSyncIntervalMinutes => _periodicSyncIntervalMinutes;

  bool get ringOnboardingCompleted => _ringOnboardingCompleted;

  /// Whether the ring now paired still needs its setup run.
  ///
  /// Unpairing used to clear a single phone-wide flag, which got both cases
  /// wrong in turn: before, a *different* ring skipped setup; after, the
  /// *same* ring was dragged back through it. Keyed by the ring itself,
  /// both cases come out right.
  ///
  /// A ring the SDK gives no durable identity for falls back to asking —
  /// setup twice is a nuisance, a ring that never gets named is a bug.
  bool get currentRingNeedsOnboarding {
    final ring = _pairedRing;
    if (ring == null) return false;
    final id = ring.identityKey;
    if (id == null) return !_ringOnboardingCompleted;
    return !_onboardedRingIds.contains(id);
  }

  /// True when this ring has never been set up here *and* an earlier ring's
  /// data is still in the vault — the only case where offering to start
  /// fresh makes sense.
  bool get isReplacingAnotherRing {
    final id = _pairedRing?.identityKey;
    if (id == null) return _onboardedRingIds.isNotEmpty;
    return _onboardedRingIds.isNotEmpty && !_onboardedRingIds.contains(id);
  }

  bool get foregroundServiceEnabled => _foregroundServiceEnabled;

  bool get foregroundServiceAllowed => _foregroundServiceAllowed;

  void _set(VoidCallback fn) {
    fn();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (Platform.isAndroid) {
      FlutterForegroundTask.removeTaskDataCallback(_onForegroundTaskData);
    }
    _connectionStateTimer?.cancel();
    _measurementTimeout?.cancel();
    _ecgPreparationTimer?.cancel();
    _ecgContactTimeout?.cancel();
    _ecgSnapshotTicker?.cancel();
    _tonightSleepRetryTimer?.cancel();
    measurementSnapshot.dispose();
    super.dispose();
  }

  /// Heartbeat from the foreground-service isolate (Android). The service keeps
  /// the process alive; on each tick we make sure the ring is connected and pull
  /// fresh history so data lands even while the app is backgrounded.
  void _onForegroundTaskData(Object data) {
    if (_disposed || data != kRingForegroundSyncTick) return;
    unawaited(_backgroundSyncTick());
  }

  Future<void> _backgroundSyncTick() async {
    if (!_isReady) return;
    // Evaluate alerts first and unconditionally: a ring that is out of reach
    // produces no state change and no sync, so a change-driven evaluation
    // never fires the alert that says so.
    unawaited(_runBackgroundTickHook());
    if (!_isConnected) {
      if (_pairedRing == null) return;
      await reconnectSavedRing();
      if (_disposed || !_isConnected) return;
    }
    await _syncDeviceData();
  }

  Future<void> _runBackgroundTickHook() async {
    final hook = onBackgroundTick;
    if (hook == null) return;
    try {
      await hook();
    } on Object catch (error) {
      debugPrint('Background alert evaluation failed: $error');
    }
  }

  /// Bug 18 (3): a ring that comes back should be picked up promptly, so the
  /// grown backoff is thrown away when Bluetooth returns or the user opens
  /// the app (the closest signal we get to a screen unlock).
  void resetReconnectPacing() {
    _resetReconnectBackoff();
    _lastReconnectAttempt = null;
  }

  /// Call when the app returns to the foreground.
  void onAppResumed() {
    resetReconnectPacing();
    unawaited(_refreshConnectionState());
  }

  Future<void> initialize() async {
    try {
      if (Platform.isAndroid) {
        FlutterForegroundTask.addTaskDataCallback(_onForegroundTaskData);
      }
      final pairedRing = await PranaRingStore.load();
      await _loadHealthMonitoringPrefs();
      await _loadPeriodicSyncIntervalPrefs();
      await _loadRingOnboardingPrefs();
      await _repo.initialize(_handleNativeEvent);
      final connected = await _repo.isConnected();
      if (_disposed) return;
      _set(() {
        _pairedRing = pairedRing;
        _selectedDevice ??= pairedRing?.toDeviceMap();
        _isReady = true;
        _isConnected = connected;
        _status = connected
            ? 'PRANA ring connected'
            : pairedRing == null
            ? 'Ready to scan'
            : 'Ready to reconnect PRANA ring';
      });
      _startConnectionStateWatcher();
      _publishMeasurementSnapshot();
      _syncForegroundService();
      unawaited(_refreshHistoryLogStatus());
      await _hydrateHistoryFromCache();
      if (connected) {
        _lastConnectionConfirmedAt = DateTime.now();
        unawaited(_syncDeviceData());
      } else if (pairedRing != null) {
        unawaited(reconnectSavedRing(force: true));
      }
    } on Object catch (error) {
      if (_disposed) return;
      _set(() {
        _status = 'SDK unavailable: $error';
        // Item 85 (i): kept where a screen can read it, so the dead Pair
        // row can say why it is dead and offer another go.
        _sdkFailure = 'The ring service would not start on this phone. $error';
      });
    }
  }

  void _startConnectionStateWatcher() {
    _connectionStateTimer?.cancel();
    _connectionStateTimer = Timer.periodic(_connectionStatePollInterval, (_) {
      unawaited(_refreshConnectionState());
    });
    unawaited(_refreshConnectionState());
  }

  Future<void> _refreshConnectionState() async {
    if (!_isReady) return;
    final bluetoothState = await _repo.bluetoothState();
    if (_disposed || bluetoothState == null) return;

    var shouldSyncAfterConnection = false;
    _set(() {
      shouldSyncAfterConnection =
          _applyBluetoothStateToModel(bluetoothState, fromPoll: true);
    });
    _publishMeasurementSnapshot();
    _maybeSignalStepFromState();

    if (shouldSyncAfterConnection) {
      unawaited(_syncDeviceData());
    } else if (!_isConnected &&
        _pairedRing != null &&
        bluetoothState != BluetoothState.off) {
      unawaited(reconnectSavedRing());
    }

    unawaited(_maybeRefreshBattery());
    unawaited(_maybePeriodicSync());
  }

  /// Item 110: whether a "connected" reading should re-arm the offline
  /// alert: when the ring has just come back, or when the last arming is
  /// [every] old. Not on every poll that says what the last one said.
  @visibleForTesting
  static bool offlineAlertNeedsRearming({
    required bool wasConnected,
    required DateTime? lastArmedAt,
    required DateTime now,
    Duration every = const Duration(minutes: 5),
  }) {
    if (!wasConnected || lastArmedAt == null) return true;
    return now.difference(lastArmedAt) >= every;
  }

  /// Item 132: whether a battery poll brought anything new to store.
  @visibleForTesting
  static bool batteryPollChanged({
    required DeviceBasicSnapshot? previous,
    required int? previousVitalsBattery,
    required DeviceBasicSnapshot next,
  }) {
    if (previous == null) return true;
    if (previous.batteryPower != next.batteryPower) return true;
    if (previousVitalsBattery != next.batteryPower) return true;
    return normalizedBatteryStatus(previous.batteryStatus) !=
        normalizedBatteryStatus(next.batteryStatus);
  }

  Future<void> _maybeRefreshBattery() async {
    if (!_isReady || !_isConnected || _isSyncing || _isBatteryPolling) return;
    final now = DateTime.now();
    if (_lastBatteryPoll != null &&
        now.difference(_lastBatteryPoll!) < _batteryPollInterval) {
      return;
    }
    _isBatteryPolling = true;
    _lastBatteryPoll = now;
    try {
      final basicInfo = await _repo.probeConnectedBasicInfo();
      if (_disposed || basicInfo == null) return;
      final battery = basicInfo.batteryPower;
      // The ring answered, so the percentage is current even when unchanged.
      if (battery != null && battery > 0) _markBatteryRead();
      // Item 132: the charging status as well as the percentage. Taking the
      // ring off its charger does not change the percentage, so comparing
      // only that kept "Charging" on the pill until the battery dropped a
      // point, which can take hours.
      if (!batteryPollChanged(
        previous: _basicInfo,
        previousVitalsBattery: _vitals.battery,
        next: basicInfo,
      )) {
        return;
      }
      _set(() {
        _basicInfo = basicInfo;
        _vitals = RingVitals(battery: battery).merge(_vitals);
      });
    } on Object catch (error) {
      debugPrint('Battery poll failed: $error');
    } finally {
      _isBatteryPolling = false;
    }
  }

  /// Bug 17 (2): if a sync finishes without a record for today's night, retry
  /// at 3, 10 and 30 minutes rather than waiting for the periodic interval.
  /// Clears the waiting state as soon as the night lands, or once the retries
  /// are spent, after which bug 14a's "not recorded" takes over.
  void _evaluateTonightSleep() {
    _tonightSleepRetryTimer?.cancel();
    _tonightSleepRetryTimer = null;

    if (hasTonightSleep) {
      _tonightSleepRetries = 0;
      _awaitingTonightSleep = false;
      _tonightSleepGaveUpAt = null;
      _logEvent('tonight_sleep_present');
      return;
    }
    if (DateTime.now().hour >= kTonightSleepGiveUpHour ||
        _tonightSleepRetries >= kTonightSleepRetryDelays.length) {
      _awaitingTonightSleep = false;
      // Bug 36: waiting now stops for the rest of the day, so the HRV-only
      // score (and its "sleep not recorded" line) can take over.
      _tonightSleepGaveUpAt = DateTime.now();
      _logEvent(
        'tonight_sleep_absent_gave_up_${missingNightReason.name}',
      );
      return;
    }

    final delay = kTonightSleepRetryDelays[_tonightSleepRetries];
    _tonightSleepRetries++;
    _awaitingTonightSleep = true;
    _logEvent(
      'tonight_sleep_absent_retry_${_tonightSleepRetries}_in_'
      '${delay.inMinutes}m',
    );
    _tonightSleepRetryTimer = Timer(delay, () {
      if (_disposed) return;
      unawaited(_syncDeviceData());
    });
  }

  Future<void> _maybePeriodicSync() async {
    if (!_isReady ||
        !_isConnected ||
        _isSyncing ||
        _isAutoReconnecting ||
        _isMeasuring) {
      return;
    }
    final now = DateTime.now();
    if (_lastPeriodicSync != null &&
        now.difference(_lastPeriodicSync!) <
            Duration(minutes: _periodicSyncIntervalMinutes)) {
      return;
    }
    unawaited(_syncDeviceData());
  }

  bool _applyBluetoothStateToModel(
    int bluetoothState, {
    dynamic deviceInfo,
    bool fromPoll = false,
  }) {
    final wasConnected = _isConnected;
    final connectedEvent = bluetoothState == BluetoothState.connected;
    final failedConnectionEvent =
        bluetoothState == BluetoothState.connectFailed;
    final bluetoothOffEvent = bluetoothState == BluetoothState.off;
    _bluetoothIsOff = bluetoothOffEvent;
    final disconnectedEvent =
        bluetoothState == BluetoothState.disconnected || bluetoothOffEvent;
    final bluetoothOnEvent = bluetoothState == BluetoothState.on;
    final recentlyConfirmed = _lastConnectionConfirmedAt != null &&
        DateTime.now().difference(_lastConnectionConfirmedAt!) <
            _connectionStateGracePeriod;

    // Bluetooth coming back is the one moment a ring is most likely in reach
    // again, so the grown backoff must not hold the next attempt off.
    if (bluetoothOnEvent && !_isConnected) {
      _resetReconnectBackoff();
      _lastReconnectAttempt = null;
    }

    if (connectedEvent) {
      _isConnected = true;
      _isConnecting = false;
      _lastConnectionConfirmedAt = DateTime.now();
      _reconnectFailedThisLaunch = false;
      // Bug 6: re-arm the offline alert from this moment, so two hours out
      // of reach is announced even if the app never runs again in between.
      // Item 64: only where the schedule is the only path. On Android the
      // service checks it live, and arming both is why it arrived twice.
      // Item 110: on iPhone the 2-second poll reports "connected" every
      // time, and each one cancelled and re-scheduled this. Re-armed when
      // the connection comes back, and otherwise at most every few
      // minutes, which keeps the two-hour alert accurate to minutes.
      final now = DateTime.now();
      if (!liveChecksRunHere &&
          offlineAlertNeedsRearming(
            wasConnected: wasConnected,
            lastArmedAt: _offlineAlertArmedAt,
            now: now,
          )) {
        _offlineAlertArmedAt = now;
        unawaited(
          VitalsNotificationService.instance.scheduleRingOfflineAlert(now),
        );
      }
      _resetReconnectBackoff();
      if (deviceInfo != null) {
        _selectedDevice = deviceInfo;
      }
      if (!wasConnected ||
          _status == 'Disconnected' ||
          _status == 'Bluetooth is off' ||
          _status == 'Ready to scan' ||
          _status == 'Connection failed') {
        _status = 'Connected to ${deviceLabel(_selectedDevice)}';
      }
      return !wasConnected;
    }

    if (!bluetoothOffEvent &&
        !failedConnectionEvent &&
        wasConnected &&
        recentlyConfirmed &&
        (disconnectedEvent || bluetoothOnEvent)) {
      return false;
    }

    if (failedConnectionEvent || disconnectedEvent) {
      _isConnected = false;
      _isConnecting = false;
      _isSyncing = false;
      _measurementTimeout?.cancel();
      _isMeasuring = false;
      _activeMeasurementLabel = null;

      final message = bluetoothOffEvent
          ? 'Bluetooth is off'
          : failedConnectionEvent
          ? 'Connection failed'
          : 'Disconnected';
      final shouldReportState = bluetoothOffEvent ||
          failedConnectionEvent ||
          wasConnected ||
          fromPoll && _selectedDevice != null ||
          _status.startsWith('Connected') ||
          _status.startsWith('Connecting') ||
          _status.startsWith('Syncing');
      if (shouldReportState) {
        _status = message;
      }
      return false;
    }

    if (bluetoothOnEvent) {
      if (wasConnected && !_isConnecting) {
        _isConnected = false;
        _isSyncing = false;
        _status = 'Disconnected';
      } else if (fromPoll && _status == 'Bluetooth is off') {
        _status = 'Ready to scan';
      }
    }

    return false;
  }

  void _handleNativeEvent(dynamic event) {
    if (_disposed) return;
    final map = event is Map ? event : <dynamic, dynamic>{};
    final eventText = map.isEmpty ? event.toString() : _compactEvent(map);
    final bluetoothState =
        readInt(map, const [NativeEventType.bluetoothStateChange]);
    final deviceInfo = map[NativeEventType.deviceInfo];
    final connectedEvent = bluetoothState == BluetoothState.connected;
    final shouldSyncAfterConnection = connectedEvent && !_isConnected;
    final measureStateInfo =
        map[NativeEventType.deviceHealthDataMeasureStateChange];
    final measureState = readInt(measureStateInfo, const ['state']);
    final measureType = readInt(measureStateInfo, const ['healthDataType']);
    final ecgIsActive = _activeMeasurementLabel == 'ECG';
    final deviceEndedEcg = map.containsKey(NativeEventType.deviceEndECG);
    final ecgUpdate = _EcgEventUpdate.fromMap(map);
    var shouldStopEcgAfterEvent = false;
    var shouldReadEcgAfterEvent = false;
    // Item 144 (2): a zero or implausible value never ends a measurement. With
    // a known type, only a plausible reading of that type does (or the ring's
    // own completed/failed state below, or the timeout).
    final measuringType = _activeMeasureType;
    final hasMeasurementValue = _activeMeasurementLabel != null &&
        !ecgIsActive &&
        (measuringType != null
            ? capturedReadingFrom(map, measuringType) != null
            : containsLiveMeasurementValue(map));
    final shouldFinishMeasurement = !ecgIsActive &&
        ((measureState != null && measureState != 3) || hasMeasurementValue);
    final measurementMessage = ecgIsActive
        ? deviceEndedEcg
              ? 'ECG ended by ring'
              : ecgUpdate.statusText
        : measureState == null
        ? hasMeasurementValue
              ? '${_activeMeasurementLabel!} updated from ring'
              : null
        : 'Measurement ${measurementStateLabel(measureState)}'
              '${measureType == null ? '' : ' for ${measureTypeIndexLabel(measureType)}'}';

    _set(() {
      _eventLog.insert(0, '${DateTime.now().toIso8601String()}  $eventText');
      if (_eventLog.length > 30) {
        _eventLog.removeLast();
      }
      _vitals = _vitals.mergeLiveEvent(map);
      final measuring = _activeMeasureType;
      if (measuring != null) {
        // Item 133 (5): the ring's raw reply, once per measurement, to
        // tell "the ring sent nothing" from "the app did not read it".
        if (!_measureReplyLogged && map.isNotEmpty) {
          _measureReplyLogged = true;
          debugPrint('[Measure] raw reply for ${measuring.name}: $map');
        }
        final reading = capturedReadingFrom(map, measuring);
        if (reading != null) {
          _measureCaptured = true;
          _measuredReading = reading;
        }
      }
      if (measurementMessage != null) {
        _testStatus = measurementMessage;
      }
      if (shouldFinishMeasurement) {
        _measurementTimeout?.cancel();
        _isMeasuring = false;
        _activeMeasurementLabel = null;
        _recordMeasurementOutcome();
      }
      if (ecgIsActive) {
        _mergeEcgUpdate(ecgUpdate);
        if (_ecgStartedAt != null && ecgUpdate.contactAttached == false) {
          shouldStopEcgAfterEvent = _ecgSdkStarted;
          _finishEcgAttempt(
            'ECG contact was lost. Please try again.',
            successful: false,
          );
        } else if (deviceEndedEcg) {
          final success = _ecgRecordingIsSuccessful();
          _finishEcgAttempt(
            success
                ? 'ECG recording complete'
                : 'ECG ended before a clean recording. Please try again.',
            successful: success,
          );
          shouldReadEcgAfterEvent = success;
        }
      }
      if (bluetoothState != null) {
        _applyBluetoothStateToModel(bluetoothState, deviceInfo: deviceInfo);
      }
    });
    _publishMeasurementSnapshot();
    _maybeSignalStepFromState();
    // Single-test contact hint: the reading finished but no plausible value came
    // through (loose contact). Don't leave the user with a scary blank/zero.
    if (shouldFinishMeasurement &&
        !ecgIsActive &&
        !allVitalsRunning &&
        _activeMeasureType != null &&
        !_measureCaptured) {
      _set(() => _testStatus =
          "Couldn't get a reading. Keep the ring snug and try again.");
      _publishMeasurementSnapshot();
    }
    if (sessionEventSink != null && map.isNotEmpty) {
      sessionEventSink!(map);
    }
    if (shouldStopEcgAfterEvent) {
      unawaited(_repo.stopEcg());
    }
    if (connectedEvent && deviceInfo != null) {
      unawaited(savePairedRingFromDevice(deviceInfo));
    }
    if (shouldReadEcgAfterEvent) {
      unawaited(_readEcgResultAfterCompletion());
    }
    if (shouldSyncAfterConnection || shouldFinishMeasurement && !ecgIsActive) {
      unawaited(_syncDeviceData());
    }
  }

  /// Resets the reconnect backoff so the next drop retries promptly. Called
  /// whenever a live connection is (re)established.
  void _resetReconnectBackoff() {
    _reconnectBackoff = _reconnectAttemptInterval;
  }

  Future<bool> reconnectSavedRing({bool force = false}) {
    // Bug 48: a user-driven attempt that lands while a passive retry is
    // already running used to return false instantly — so the pill flashed
    // straight to "couldn't reach your ring" while the ring was in fact
    // being reached. It joins the attempt in flight instead, and the UI
    // shows it as the user's own.
    final inFlight = _reconnectInFlight;
    if (inFlight != null) {
      if (force && !_isUserReconnecting) {
        _set(() => _isUserReconnecting = true);
      }
      return inFlight;
    }
    final attempt = _reconnectSavedRing(force: force);
    _reconnectInFlight = attempt;
    return attempt.whenComplete(() => _reconnectInFlight = null);
  }

  Future<bool> _reconnectSavedRing({bool force = false}) async {
    final pairedRing = _pairedRing;
    if (!_isReady ||
        pairedRing == null ||
        _isConnected ||
        _isConnecting ||
        _isAutoReconnecting) {
      return _isConnected;
    }

    // With the radio off this can only fail, and failing quietly is what
    // made it look like the app was trying: the poll called it every two
    // seconds for as long as the screen was open. Record the state so the
    // pill and the banner can say so, and stop.
    if (await _repo.bluetoothState() == BluetoothState.off) {
      _set(() {
        _bluetoothIsOff = true;
        _isUserReconnecting = false;
        _status = 'Bluetooth is off';
      });
      return false;
    }

    final now = DateTime.now();
    final previousAttempt = _lastReconnectAttempt;
    // A user-driven attempt (force) always runs and resets the backoff so the
    // next passive retry starts fresh. Passive attempts respect the growing
    // backoff so we don't hammer the BLE stack while the ring is out of range.
    if (force) {
      _resetReconnectBackoff();
    } else if (previousAttempt != null &&
        now.difference(previousAttempt) < _reconnectBackoff) {
      return false;
    }

    _lastReconnectAttempt = now;
    // Stay quiet on passive retries — surfacing "Checking paired ring" every
    // cycle is noisy; only user-driven reconnects narrate progress.
    _set(() {
      _isAutoReconnecting = true;
      // Bug 48: a user-driven attempt has to be visible. The pill, the
      // eyebrow and the banner all read this, so tapping CONNECT changes
      // something the moment it is tapped.
      if (force) {
        _isUserReconnecting = true;
        _status = 'Checking paired PRANA ring';
      }
    });

    try {
      if (await _restoreResponsiveSdkConnection()) {
        _resetReconnectBackoff();
        return true;
      }
      // Bug 18 (2): a direct BLE connect by address is allowed in the
      // background, where Android throttles scanning. Try it before paying
      // for a six-second scan.
      try {
        if (await connect(pairedRing.toDeviceMap())) {
          _resetReconnectBackoff();
          return true;
        }
      } on Object catch (error) {
        debugPrint('Direct reconnect by address failed: $error');
      }
      if (_disposed) return false;
      if (_isConnected) return true;
      final scanAccess = await _repo.ensureScanAccess();
      if (!scanAccess.granted) {
        if (_disposed) return false;
        _reconnectFailedThisLaunch = true;
        if (force) _set(() => _status = scanAccess.message);
        return false;
      }
      final devices = await _repo.scanDevices(seconds: 6);
      final matchingDevice = pairedRing.matchingDevice(devices);
      if (matchingDevice == null) {
        if (_disposed) return false;
        _reconnectFailedThisLaunch = true;
        _growReconnectBackoff();
        if (force) _set(() => _status = 'Paired PRANA ring not found by scan');
        return false;
      }
      final connected = await connect(matchingDevice);
      if (connected) {
        _resetReconnectBackoff();
      } else {
        _reconnectFailedThisLaunch = true;
        _growReconnectBackoff();
      }
      return connected;
    } on Object catch (error) {
      if (_disposed) return false;
      _reconnectFailedThisLaunch = true;
      _growReconnectBackoff();
      if (force) _set(() => _status = 'Reconnect failed: $error');
      return false;
    } finally {
      if (!_disposed) {
        _set(() {
          _isAutoReconnecting = false;
          _isUserReconnecting = false;
        });
      }
    }
  }

  /// Doubles the passive reconnect interval up to [_maxReconnectBackoff].
  void _growReconnectBackoff() {
    final next = _reconnectBackoff * 2;
    _reconnectBackoff =
        next > _maxReconnectBackoff ? _maxReconnectBackoff : next;
  }

  Future<bool> _restoreResponsiveSdkConnection() async {
    final pairedRing = _pairedRing;
    if (pairedRing == null) return false;

    final basicInfo = await _repo.probeConnectedBasicInfo();
    if (basicInfo == null || _disposed) return false;
    if ((basicInfo.batteryPower ?? 0) > 0) _markBatteryRead();

    final device = _selectedDevice ?? pairedRing.toDeviceMap();
    _set(() {
      _selectedDevice = device;
      _basicInfo = basicInfo;
      _isConnected = true;
      _isConnecting = false;
      _status = 'Connected to ${deviceLabel(device)}';
      _lastConnectionConfirmedAt = DateTime.now();
    });
    _publishMeasurementSnapshot();
    await savePairedRingFromDevice(device, basicInfo: basicInfo);
    unawaited(_syncDeviceData());
    return true;
  }

  Future<bool> connect(dynamic device) async {
    if (_isConnecting) return false;
    _set(() {
      _selectedDevice = device;
      _isConnecting = true;
      _status = 'Connecting to ${deviceLabel(device)}';
    });

    try {
      final connected = await _repo.connect(device);
      if (_disposed) return false;
      _set(() {
        _isConnected = connected;
        _status = connected
            ? 'Connected to ${deviceLabel(device)}'
            : 'Connection failed';
        if (connected) {
          _lastConnectionConfirmedAt = DateTime.now();
        }
      });
      if (connected) {
        await savePairedRingFromDevice(device);
        await _syncDeviceData();
      }
      return connected;
    } on Object catch (error) {
      if (_disposed) return false;
      _set(() => _status = 'Connection failed: $error');
      return false;
    } finally {
      if (!_disposed) {
        _set(() => _isConnecting = false);
      }
    }
  }

  /// Item 111: completes once the ring is saved as paired, so the scan
  /// screen can ask [currentRingNeedsOnboarding] about a ring that exists.
  /// It used to fire the save and return, and setup asked before the save
  /// had finished — saw no ring, and skipped setup.
  Future<void> handleScannerDetectedConnection(dynamic device) async {
    if (_disposed) return;
    final shouldSync = !_isConnected;
    _set(() {
      _selectedDevice = device;
      _isConnected = true;
      _status = 'Connected to ${deviceLabel(device)}';
      _lastConnectionConfirmedAt = DateTime.now();
    });
    if (shouldSync) {
      unawaited(_syncDeviceData());
    }
    await savePairedRingFromDevice(device);
  }

  Future<void> disconnect() async {
    _set(() => _status = 'Disconnecting');
    final ok = await _repo.disconnect();
    if (_disposed) return;
    _set(() {
      _isConnected = !ok;
      _status = ok ? 'Disconnected' : 'Disconnect failed';
      if (ok) {
        _lastConnectionConfirmedAt = null;
      }
    });
  }

  Future<void> savePairedRingFromDevice(
    dynamic device, {
    DeviceBasicSnapshot? basicInfo,
    RingVitals? vitals,
  }) async {
    final next = SavedPranaRing.fromDevice(
      device,
      basicInfo: basicInfo ?? _basicInfo,
      vitals: vitals ?? _vitals,
      previous: _pairedRing,
    );
    await PranaRingStore.save(next);
    if (_disposed) return;
    // Bug 49 (3): record the raw SDK device type once per change, so the next
    // model's value is on the record before it ships. Diagnostics shows the
    // live value; this keeps the one from a ring that is later unpaired.
    final rawType = next.rawDeviceType;
    if (rawType != null && rawType != _pairedRing?.rawDeviceType) {
      _logEvent('sdk_device_type=$rawType');
    }
    _set(() {
      _pairedRing = next;
      _selectedDevice = device;
    });
  }

  Future<bool> unpairCurrentRing() async {
    _set(() => _status = 'Unpairing PRANA ring');
    final ok = await _repo.unpair();
    if (_disposed) return false;

    if (ok) {
      await _clearAllLocalRingData();
      if (_disposed) return false;
      _applyUnpairedRingState(status: 'PRANA ring unpaired');
      return true;
    }

    _set(() => _status = 'Unpair failed');
    return false;
  }

  Future<RingResetResult> resetPranaRingToFactory() async {
    if (!_isConnected) {
      return const RingResetResult(
        success: false,
        message: 'Connect your ring first.',
      );
    }
    if (_sessionActive) {
      return const RingResetResult(
        success: false,
        message: 'Finish your practice session before resetting the ring.',
      );
    }
    if (_isSyncing) {
      return const RingResetResult(
        success: false,
        message: 'Wait for the current sync to finish.',
      );
    }
    if (_isMeasuring || _activeMeasurementLabel != null) {
      return const RingResetResult(
        success: false,
        message: 'Finish the current measurement before resetting.',
      );
    }

    final useFactoryReset = supportsFactoryReset;
    _set(() => _status = useFactoryReset
        ? 'Factory-resetting PRANA ring…'
        : 'Erasing ring health data…');

    final ringOk = useFactoryReset
        ? await _repo.restoreFactorySettings()
        : await _repo.deleteAllSupportedRingHealthData(_features);
    if (_disposed) {
      return const RingResetResult(success: false, message: 'Reset cancelled.');
    }

    if (!ringOk) {
      _set(() => _status = useFactoryReset
          ? 'Factory reset failed — stay close and try again'
          : 'Ring data erase failed — stay close and try again');
      return RingResetResult(
        success: false,
        message: useFactoryReset
            ? 'The ring did not confirm factory reset. Stay nearby and try again.'
            : 'The ring did not confirm data erase. Stay nearby and try again.',
      );
    }

    await _repo.unpair();
    await _clearAllLocalRingData();
    if (_disposed) {
      return const RingResetResult(success: false, message: 'Reset cancelled.');
    }

    _applyUnpairedRingState(status: 'PRANA ring reset — pair again from You');
    return const RingResetResult(
      success: true,
      message: 'Ring and local vitals cleared. Pair again from You when ready.',
    );
  }

  void _applyUnpairedRingState({required String status}) {
    // Ring setup belongs to the ring, not to the phone. The phone-wide flag
    // used to survive unpairing, so pairing a *different* ring skipped
    // naming it with no way back to that screen; clearing it instead sent
    // the *same* ring back through setup it had already done. Neither is
    // right, so the answer is not a flag: _onboardedRingIds remembers which
    // ring was set up and is deliberately left alone here.
    _ringOnboardingCompleted = false;
    unawaited(_persistRingOnboarding());
    _set(() {
      _pairedRing = null;
      _selectedDevice = null;
      _basicInfo = null;
      _features = null;
      _vitals = RingVitals.empty();
      _history = RingHistory.empty();
      _historyHydratedFromCache = false;
      _cachedHistorySyncedAt = null;
      _historyLogStatus = HistoryLogStatus.empty();
      _isConnected = false;
      _isConnecting = false;
      _isAutoReconnecting = false;
      _status = status;
      _lastConnectionConfirmedAt = null;
      _reconnectFailedThisLaunch = false;
      _eventLog.clear();
    });
    _publishMeasurementSnapshot();
  }

  Future<void> _clearAllLocalRingData() async {
    await PranaRingStore.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_healthMonitoringEnabledKey);
    await prefs.remove(_healthMonitoringIntervalKey);
    await prefs.remove(_healthMonitoringAckKey);

    // Item 64: a removed ring must stop being watched. Two separate things
    // outlived it — notifications already handed to the OS, which arrive
    // whatever the app thinks, and the flags that decide whether to warn
    // about a ring at all. Without both, "Nothing is reading you right
    // now" turned up about a ring that had been unpaired.
    await VitalsNotificationService.instance.cancelRingAlerts();
    for (final key in kRingAlertStateKeys) {
      await prefs.remove(key);
    }
    await _historyCache?.clearAll();
    await _historyLogger.clear();
    if (_disposed) return;
    _set(() {
      _basicInfo = null;
      _features = null;
      _history = RingHistory.empty();
      _historyHydratedFromCache = false;
      _cachedHistorySyncedAt = null;
      _historyLogStatus = HistoryLogStatus.empty();
      _vitals = RingVitals.empty();
      _healthMonitoring = const HealthMonitoringSettings(
        enabled: true,
        intervalMinutes: kHealthMonitoringDefaultInterval,
        ringAcknowledged: false,
      );
    });
    _publishMeasurementSnapshot();
  }

  /// A sync the user asked for always fetches sleep: they are awake and
  /// looking at the screen, so bug 19's overnight caution does not apply.
  Future<RingSyncFeedback?> syncDeviceData() =>
      _syncDeviceData(includeSleep: true);

  String? _resolveCacheDeviceId() {
    final basicId = _basicInfo?.deviceId;
    if (basicId != null && basicId != '-') return basicId;
    final pairedId = _pairedRing?.deviceId;
    if (pairedId != null && pairedId.isNotEmpty) return pairedId;
    final address = _pairedRing?.displayAddress;
    if (address != null && address != 'Unknown address') return address;
    return null;
  }

  /// Item 108: a restore has just replaced the stored history. When this
  /// phone has nothing in memory yet (the first-launch restore), show what
  /// came back; a live sync's history is newer and is kept.
  Future<void> reloadHistoryAfterRestore() => _hydrateHistoryFromCache();

  Future<void> _hydrateHistoryFromCache() async {
    final cache = _historyCache;
    if (cache == null || _history.totalRecords > 0) return;

    final deviceId = _resolveCacheDeviceId();
    final snapshot = deviceId == null
        ? await cache.loadLatest()
        : await cache.loadForDevice(deviceId);
    if (snapshot == null || snapshot.history.totalRecords == 0 || _disposed) {
      return;
    }

    _set(() {
      _history = snapshot.history.sanitized();
      _historyHydratedFromCache = true;
      _cachedHistorySyncedAt = snapshot.syncedAt;
      if (snapshot.vitals != null) {
        _vitals = snapshot.vitals!.merge(_vitals);
      }
      if (snapshot.basicInfo != null) {
        _basicInfo = snapshot.basicInfo;
      }
      if (!_isConnected) {
        _status =
            'Showing cached ring data · connect to refresh (${snapshot.recordCount} records)';
      }
    });
    _publishMeasurementSnapshot();
  }

  Future<void> _persistHistoryToCache(RingSyncResult result) async {
    final cache = _historyCache;
    final deviceId = _resolveCacheDeviceId();
    if (cache == null || deviceId == null) return;

    try {
      await cache.save(
        deviceId: deviceId,
        // Item 83: the merged history, not this sync's. An overnight sync
        // deliberately does not ask for sleep (bug 19), so result.history
        // has none — and saving that blanked the nights the cache already
        // held. Close the app before morning, open it before the morning
        // sync, and past nights were gone; any night older than the ring
        // still keeps was gone for good. _history is the one that kept
        // them, and it is already sanitised where it is assigned.
        history: _history,
        vitals: result.vitals.merge(_vitals),
        basicInfo: result.basicInfo,
      );
    } on Object catch (error) {
      debugPrint('RING_HISTORY_CACHE save failed: $error');
    }
  }

  Future<RingSyncFeedback?> _syncDeviceData({bool? includeSleep}) async {
    if (!_isReady || !_isConnected || _isSyncing) return null;
    _lastPeriodicSync = DateTime.now();
    // Bug 19: a sleep-data request mid-night closes the ring's open sleep
    // record, so the night ends at the sync. Overnight syncs therefore ask
    // for everything except sleep; the night is fetched on the first sync
    // after wake. An explicit sync (the user tapping Sync now) always asks.
    final fetchSleep = includeSleep ??
        !isLikelyAsleep(DateTime.now(), _history.sleepNights);
    final retainedSleep = _history.sleep;
    final wantsTonight = !hasTonightSleep &&
        DateTime.now().hour < kTonightSleepGiveUpHour;
    _set(() {
      if (wantsTonight) {
        _awaitingTonightSleep = true;
        // Bug 36: a fresh attempt is a fresh wait, even if the retries for
        // today were already spent.
        _tonightSleepGaveUpAt = null;
      }
      _isSyncing = true;
      _status = _historyHydratedFromCache
          ? 'Updating ring data…'
          : 'Updating your health data…';
    });

    RingSyncFeedback? feedback;
    try {
      final result = await _repo.sync(includeSleep: fetchSleep).timeout(
        const Duration(seconds: 90),
        onTimeout: () {
          throw TimeoutException('Ring sync timed out after 90 seconds.');
        },
      );
      HistoryLogStatus? logStatus;
      Object? logError;
      try {
        logStatus = await _historyLogger.appendSync(
          device: _selectedDevice,
          basicInfo: result.basicInfo,
          features: result.features,
          history: result.history,
        );
      } on Object catch (error) {
        logError = error;
      }
      final mergedVitals = result.vitals.merge(_vitals);
      if (_disposed) return null;
      feedback = RingSyncFeedback(
        success: true,
        recordCount: result.history.totalRecords,
        logSaved: logError == null,
      );
      if ((result.basicInfo?.batteryPower ?? 0) > 0) _markBatteryRead();
      _set(() {
        _lastConnectionConfirmedAt = DateTime.now();
        _basicInfo = result.basicInfo;
        _features = result.features;
        // An overnight sync did not ask for sleep, so the nights already
        // known are kept rather than blanked by an empty list.
        _history = (fetchSleep
                ? result.history
                : result.history.withSleep(retainedSleep))
            .sanitized();
        _historyHydratedFromCache = false;
        _cachedHistorySyncedAt = DateTime.now();
        if (logStatus != null) {
          _historyLogStatus = logStatus;
        }
        _vitals = mergedVitals;
        if (_isConnected) {
          _status = logError == null
              ? 'Synced and logged ${result.history.totalRecords} records'
              : 'Synced ${result.history.totalRecords} records; log failed: $logError';
        }
      });
      _evaluateTonightSleep();
      // Bug 6 (2): the 24-hour stale alert is handed to the OS, so it arrives
      // even if the app never runs again before then. Re-armed here, which is
      // the only place a sync is known to have succeeded.
      if (!liveChecksRunHere) {
        unawaited(
          VitalsNotificationService.instance
              .scheduleStaleRingAlert(DateTime.now()),
        );
      }
      unawaited(_persistHistoryToCache(result));
      final deviceForStore = _selectedDevice ?? _pairedRing?.toDeviceMap();
      if (deviceForStore != null) {
        unawaited(
          savePairedRingFromDevice(
            deviceForStore,
            basicInfo: result.basicInfo,
            vitals: mergedVitals,
          ),
        );
      }
      _publishMeasurementSnapshot();
      unawaited(_pushWidgetState());
    } on Object catch (error) {
      if (_disposed) return null;
      feedback = RingSyncFeedback(
        success: false,
        recordCount: 0,
        errorMessage: 'We couldn’t update your ring data. Try again.',
      );
      _set(() {
        if (_isConnected) {
          _status = 'Sync failed: $error';
        }
      });
      // Item 84 (bug 36): also on the way out. Waiting for last night only
      // stops when this runs, so a failed sync left "Reading last night…"
      // on Home until noon — a spinner standing in for an error nobody was
      // told about.
      _evaluateTonightSleep();
      _publishMeasurementSnapshot();
    } finally {
      if (!_disposed) {
        _set(() => _isSyncing = false);
      }
    }
    return feedback;
  }

  Future<void> refreshHistoryLogStatus() => _refreshHistoryLogStatus();

  Future<void> _refreshHistoryLogStatus() async {
    final status = await _historyLogger.status();
    if (_disposed) return;
    _set(() => _historyLogStatus = status);
  }

  Future<void> _loadHealthMonitoringPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_healthMonitoringEnabledKey) ?? true;
    final interval = clampHealthMonitoringInterval(
      prefs.getInt(_healthMonitoringIntervalKey) ??
          kHealthMonitoringDefaultInterval,
    );
    final acked = prefs.getBool(_healthMonitoringAckKey) ?? false;
    if (_disposed) return;
    _set(() {
      _healthMonitoring = HealthMonitoringSettings(
        enabled: enabled,
        intervalMinutes: interval,
        ringAcknowledged: acked,
      );
    });
  }

  Future<void> _loadPeriodicSyncIntervalPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final interval = clampPeriodicSyncIntervalMinutes(
      prefs.getInt(_periodicSyncIntervalMinutesKey) ??
          kPeriodicSyncDefaultIntervalMinutes,
    );
    if (_disposed) return;
    _set(() => _periodicSyncIntervalMinutes = interval);
  }

  Future<void> _loadRingOnboardingPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final onboardingCompleted =
        prefs.getBool(_ringOnboardingCompletedKey) ?? false;
    final onboardedIds =
        (prefs.getStringList(_onboardedRingIdsKey) ?? const <String>[])
            .where((id) => id.isNotEmpty)
            .toSet();
    // Anyone who finished setup before v1.1.5 has the old phone-wide flag
    // and no id list. Credit the ring they have paired now, so updating does
    // not send them back through setup on the next reconnect.
    if (onboardingCompleted && onboardedIds.isEmpty) {
      final saved = await PranaRingStore.load();
      final id = saved?.identityKey;
      if (id != null) {
        onboardedIds.add(id);
        await prefs.setStringList(_onboardedRingIdsKey, onboardedIds.toList());
      }
    }
    // Bug 18 (1): on by default whenever a ring is paired. Without the
    // service Android suspends the app, the reconnect timer stops, and
    // nothing tries again until the user opens Vyana — which is the failure
    // users read as "my ring stopped working". The notification is the cost,
    // and the switch stays in You.
    final hasPairedRing = await PranaRingStore.load() != null;
    // Bug 21 (3): the default above only helps someone who never had the
    // setting. Anyone who paired a ring before v1.1.2 has a saved `false`
    // from the old default and keeps it forever after updating, so the
    // background fix never reaches the users who reported the bug. Migrate
    // that saved value once; a `false` set deliberately afterwards stands,
    // because the migration flag is then already written.
    if (hasPairedRing &&
        prefs.getBool(_foregroundServiceEnabledKey) == false &&
        !(prefs.getBool(_foregroundDefaultMigratedKey) ?? false)) {
      await prefs.setBool(_foregroundServiceEnabledKey, true);
    }
    if (!(prefs.getBool(_foregroundDefaultMigratedKey) ?? false)) {
      await prefs.setBool(_foregroundDefaultMigratedKey, true);
    }
    final foregroundEnabled =
        prefs.getBool(_foregroundServiceEnabledKey) ?? hasPairedRing;
    final foregroundAllowed =
        prefs.getBool(_foregroundServiceAllowedKey) ?? true;
    if (_disposed) return;
    _set(() {
      _ringOnboardingCompleted = onboardingCompleted;
      _onboardedRingIds = onboardedIds;
      _foregroundServiceEnabled = foregroundEnabled;
      _foregroundServiceAllowed = foregroundAllowed;
    });
  }

  Future<void> _persistRingOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_ringOnboardingCompletedKey, _ringOnboardingCompleted);
    await prefs.setBool(
        _foregroundServiceEnabledKey, _foregroundServiceEnabled);
    await prefs.setBool(
        _foregroundServiceAllowedKey, _foregroundServiceAllowed);
  }

  /// Drops the replaced ring's readings from memory and from this
  /// controller's caches, after the vault rows themselves have been deleted.
  /// The new ring's own setup (name, monitoring) is not touched.
  Future<void> forgetPreviousRingData() async {
    await _historyCache?.clearAll();
    await _historyLogger.clear();
    // Setup done for a ring that is no longer here is no longer a reason to
    // skip setup; only the ring now paired keeps its credit.
    final keep = _pairedRing?.identityKey;
    _onboardedRingIds = keep == null ? <String>{} : {keep};
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_onboardedRingIdsKey, _onboardedRingIds.toList());
    if (_disposed) return;
    _set(() {
      _history = RingHistory.empty();
      _historyHydratedFromCache = false;
      _cachedHistorySyncedAt = null;
      _historyLogStatus = HistoryLogStatus.empty();
      _vitals = RingVitals.empty();
    });
    _publishMeasurementSnapshot();
  }

  Future<void> completeRingOnboarding({
    required bool enableForegroundService,
  }) async {
    _ringOnboardingCompleted = true;
    _foregroundServiceEnabled = enableForegroundService;
    _foregroundServiceAllowed = enableForegroundService;
    final id = _pairedRing?.identityKey;
    if (id != null) {
      _onboardedRingIds = {..._onboardedRingIds, id};
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _onboardedRingIdsKey,
        _onboardedRingIds.toList(),
      );
    }
    await _persistRingOnboarding();
    _set(() {});
    // Item 62: asked here, once, and only when the person has just said
    // they want this ring watched — not from inside the service start that
    // the two-second poll reached, where "Don't allow" was answered with
    // the same question two seconds later.
    if (enableForegroundService) {
      await RingForegroundService.ensureNotificationPermission();
    } else {
      // Item 76: the alert switches are on by default on every platform, so
      // consent is owed on every platform. iOS was only ever asked on a
      // toggle or a Monitor-all run, so until someone happened to do one of
      // those, every alert the app had been told to send was dropped in
      // silence — the switches said yes and nothing arrived.
      //
      // ensureNotificationPermission above returns immediately off Android,
      // which is why this is the other branch rather than an extra call:
      // asking twice in a row on Android is a second dialog about a
      // decision already made.
      await VitalsNotificationService.instance.requestPermissions();
    }
    _syncForegroundService();
  }

  Future<void> setForegroundServiceEnabled(bool enabled) async {
    if (!_foregroundServiceAllowed) return;
    _foregroundServiceEnabled = enabled;
    await _persistRingOnboarding();
    _set(() {});
    _syncForegroundService();
  }

  Future<void> applyPeriodicSyncInterval(int minutes) async {
    final clamped = clampPeriodicSyncIntervalMinutes(minutes);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_periodicSyncIntervalMinutesKey, clamped);
    _set(() => _periodicSyncIntervalMinutes = clamped);
    // Keep the background heartbeat cadence aligned with the user's choice.
    if (Platform.isAndroid) {
      unawaited(RingForegroundService.setRepeatInterval(clamped));
    }
  }

  Future<void> _persistHealthMonitoring(HealthMonitoringSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_healthMonitoringEnabledKey, settings.enabled);
    await prefs.setInt(
      _healthMonitoringIntervalKey,
      settings.intervalMinutes,
    );
    await prefs.setBool(_healthMonitoringAckKey, settings.ringAcknowledged);
  }

  Future<HealthMonitoringApplyResult> applyHealthMonitoring({
    required bool enabled,
    required int intervalMinutes,
  }) async {
    if (!_isConnected) {
      return HealthMonitoringApplyResult(
        successful: false,
        message: 'Connect your ring first.',
        settings: _healthMonitoring,
      );
    }

    final interval = clampHealthMonitoringInterval(intervalMinutes);
    _set(() {
      _healthMonitoringApplying = true;
      _healthMonitoring = _healthMonitoring.copyWith(
        enabled: enabled,
        intervalMinutes: interval,
        ringAcknowledged: false,
        lastMessage: enabled
            ? 'Sending every $interval min to ring…'
            : 'Turning monitoring off on ring…',
      );
      _status = _healthMonitoring.lastMessage!;
    });

    final result = await _repo.setHealthMonitoring(
      enabled: enabled,
      intervalMinutes: interval,
    );
    if (_disposed) return result;

    await _persistHealthMonitoring(result.settings);
    _set(() {
      _healthMonitoring = result.settings;
      _healthMonitoringApplying = false;
      _status = result.message;
    });
    return result;
  }

  String get ringNameSuffix {
    String? id = _pairedRing?.macAddress ??
        _pairedRing?.deviceId ??
        _pairedRing?.deviceIdentifier ??
        _pairedRing?.address;
    if (id == null && _selectedDevice != null) {
      id = readAny(_selectedDevice, const [
        'mac',
        'macAddress',
        'address',
        'deviceIdentifier',
        'deviceId',
        'id',
      ])?.toString();
    }
    final clean = _cleanText(id);
    if (clean == null || clean.isEmpty) return '????';
    return clean.length > 4 ? clean.substring(clean.length - 4) : clean;
  }

  Future<RingResetResult> deleteRingHealthData() async {
    if (!_isConnected) {
      return const RingResetResult(
        success: false,
        message: 'Connect your ring first.',
      );
    }
    if (_sessionActive) {
      return const RingResetResult(
        success: false,
        message: 'Finish your practice session before erasing ring data.',
      );
    }
    if (_isSyncing) {
      return const RingResetResult(
        success: false,
        message: 'Wait for the current sync to finish.',
      );
    }
    if (_isMeasuring || _activeMeasurementLabel != null) {
      return const RingResetResult(
        success: false,
        message: 'Finish the current measurement before erasing ring data.',
      );
    }

    _set(() => _status = 'Erasing ring health data…');
    final ringOk = await _repo.deleteAllSupportedRingHealthData(_features);
    if (_disposed) {
      return const RingResetResult(success: false, message: 'Erase cancelled.');
    }

    if (!ringOk) {
      _set(() => _status = 'Ring data erase failed — stay close and try again');
      return const RingResetResult(
        success: false,
        message: 'The ring did not confirm data erase. Stay nearby and try again.',
      );
    }

    await _historyCache?.clearAll();
    await _historyLogger.clear();
    if (_disposed) {
      return const RingResetResult(success: false, message: 'Erase cancelled.');
    }

    _set(() {
      _history = RingHistory.empty();
      _historyHydratedFromCache = false;
      _cachedHistorySyncedAt = null;
      _historyLogStatus = HistoryLogStatus.empty();
    });
    _publishMeasurementSnapshot();
    return const RingResetResult(
      success: true,
      message: 'Ring data erased and local history cleared.',
    );
  }

  Future<void> findRing() async {
    _set(() => _status = 'Sending find ring command');
    final response = await _repo.findDevice();
    if (_disposed) return;
    _set(() => _status = response);
  }

  /// Renames the connected ring, and says what happened.
  ///
  /// Item 60: this used to return void and, when the ring was not connected,
  /// return having changed nothing at all — no status, no error, no signal
  /// of any kind. Setup's first step read the status string to guess whether
  /// it had worked, so a failure left the button doing nothing and a
  /// disconnected ring let it walk straight past the step it had not done.
  /// The result is the answer now; nobody has to infer it.
  Future<RingNameUpdateResult> renameRing(String name) async {
    if (!_isConnected) {
      const message =
          'Your ring is not connected, so it cannot be renamed yet.';
      _set(() => _status = message);
      return const RingNameUpdateResult(
        successful: false,
        name: '',
        message: message,
      );
    }
    final validationError = validateRingName(name);
    if (validationError != null) {
      _set(() => _status = validationError);
      return RingNameUpdateResult(
        successful: false,
        name: '',
        message: validationError,
      );
    }
    _set(() => _status = 'Updating ring name');
    final result = await _repo.renameConnectedRing(name);
    if (_disposed) {
      return const RingNameUpdateResult(
        successful: false,
        name: '',
        message: 'Renaming was cancelled.',
      );
    }
    if (result.successful && _pairedRing != null) {
      final updated = _pairedRing!.copyWith(name: result.name);
      await PranaRingStore.save(updated);
      _set(() => _pairedRing = updated);
    }
    _set(() => _status = result.message);
    return result;
  }

  // ── Measurements & ECG ────────────────────────────────────────────────────
  Future<void> runMeasurement(MeasurementAction action) async {
    if (_sessionActive) {
      _set(() => _testStatus =
          'A session is recording — finish it before a one-shot test.');
      _publishMeasurementSnapshot();
      return;
    }
    _activeMeasureType = action.type;
    _measureCaptured = false;
    _measuredReading = null;
    _measureReplyLogged = false;
    _set(() => _lastMeasurement = null);
    await _beginMeasurement(action.label, () => _repo.measure(action.type, true));
  }

  // Item 133: what a measurement event carries is read by
  // capturedReadingFrom() in vitals_quality.dart, which keeps the value the
  // ring sent rather than only whether it sent one. The old "do we already
  // hold a value" check, which let an hours-old reading pass as new, is gone.

  /// Hands-off "Monitor all vitals": reconnect if needed, then run every
  /// supported realtime measurement one after the other (ECG is intentionally
  /// excluded — it needs deliberate finger contact), sync so the readings land
  /// on the phone, and report the result as a felt state of being. Designed so
  /// the user can tap once, set the phone aside, and get a notification.
  Future<void> runAllVitals() async {
    if (allVitalsRunning) return;
    if (_sessionActive) {
      _set(() {
        _allVitalsPhase = AllVitalsPhase.failed;
        _allVitalsMessage =
            'Finish your active session before a full check-in.';
      });
      return;
    }

    // Same as the reconnect above: "Check vitals" went straight to
    // "Connecting to your ring…" and retried against a radio that was off,
    // which is the other half of the report. Ask for the one thing that
    // would let it work.
    if (await _repo.bluetoothState() == BluetoothState.off) {
      _bluetoothIsOff = true;
      _set(() {
        _allVitalsPhase = AllVitalsPhase.failed;
        _allVitalsMessage = Platform.isIOS
            ? 'Bluetooth is off. Turn it on in Settings, then try again.'
            : 'Bluetooth is off — turning it on lets your ring answer.';
      });
      unawaited(askToEnableBluetooth());
      return;
    }

    _allVitalsRetakes.clear();
    _set(() {
      _allVitalsPhase = AllVitalsPhase.reconnecting;
      _allVitalsDone = 0;
      _allVitalsTotal = 0;
      _allVitalsCurrentLabel = null;
      _allVitalsFinishedAt = null;
      _allVitalsMessage = 'Connecting to your ring…';
    });
    unawaited(VitalsNotificationService.instance.requestPermissions());
    unawaited(VitalsNotificationService.instance.showProgress(done: 0, total: 0));

    // 1) Make sure the ring is live, auto-reconnecting if it dropped.
    if (!_isConnected) {
      await reconnectSavedRing(force: true);
    }
    if (_disposed) return;
    if (!_isConnected) {
      _failAllVitals(
        'Could not reach your ring. Make sure it is worn, charged, and nearby, '
        'then try again.',
      );
      return;
    }

    // 2) Supported realtime measurements only — skip ECG.
    final feature = _features;
    final actions = realtimeMeasurementActions
        .where((a) => feature?.supportsAny(a.featureKeys) ?? false)
        .toList();

    if (actions.isEmpty) {
      // Nothing to measure on demand; still sync so Home refreshes.
      _set(() {
        _allVitalsPhase = AllVitalsPhase.syncing;
        _allVitalsMessage = 'Syncing your latest data…';
      });
      await _syncDeviceData();
      _finishAllVitals();
      return;
    }

    _set(() {
      _allVitalsPhase = AllVitalsPhase.running;
      _allVitalsTotal = actions.length;
      _allVitalsMessage = 'Reading your vitals…';
    });

    // 3) Run each measurement serially, retrying on loose contact so we never
    //    record a zero/garbage reading, and noting anything that won't settle.
    for (var i = 0; i < actions.length; i++) {
      if (_disposed) return;
      final action = actions[i];
      var captured = false;
      for (var attempt = 0; attempt <= _kMaxVitalRetries; attempt++) {
        if (_disposed) return;
        if (!_isConnected) {
          _failAllVitals(
            'Your ring disconnected partway through. Try again once it settles.',
          );
          return;
        }
        _set(() {
          _allVitalsDone = i;
          _allVitalsCurrentLabel = action.label;
          _allVitalsMessage = attempt == 0
              ? 'Reading ${action.label.toLowerCase()}…'
              : 'Retrying ${action.label.toLowerCase()} — keep the ring snug…';
        });
        unawaited(
          VitalsNotificationService.instance
              .showProgress(done: i, total: actions.length),
        );
        await _runMeasurementAndWait(action);
        // Captured a fresh reading, or we already hold a good value for it.
        // Item 133: only a value the ring sent during this attempt. An
        // older value already held used to pass, so a ring that sent
        // nothing was reported as read.
        if (_measureCaptured) {
          captured = true;
          break;
        }
      }
      if (!captured) _allVitalsRetakes.add(action.label);
    }

    if (_disposed) return;

    // 4) Persist everything and refresh Home / widgets.
    _set(() {
      _allVitalsDone = actions.length;
      _allVitalsCurrentLabel = null;
      _allVitalsPhase = AllVitalsPhase.syncing;
      _allVitalsMessage = 'Saving to your phone…';
    });
    unawaited(
      VitalsNotificationService.instance
          .showProgress(done: actions.length, total: actions.length),
    );
    await _syncDeviceData();
    _finishAllVitals();
  }

  /// Starts [action] and awaits the ring reporting completion (or a backstop
  /// timeout). Completion is signalled from the native-event/timeout paths via
  /// [_maybeSignalStepFromState].
  Future<void> _runMeasurementAndWait(MeasurementAction action) async {
    final completer = Completer<void>();
    _allVitalsStepCompleter = completer;
    await runMeasurement(action);
    // If the command never actually started measuring, don't wait on it.
    if (!_isMeasuring) {
      if (identical(_allVitalsStepCompleter, completer)) {
        _allVitalsStepCompleter = null;
      }
      return;
    }
    try {
      await completer.future.timeout(const Duration(seconds: 75));
    } on TimeoutException {
      // Keep whatever we captured and move to the next reading.
    } finally {
      if (identical(_allVitalsStepCompleter, completer)) {
        _allVitalsStepCompleter = null;
      }
    }
  }

  /// Completes the in-flight all-vitals step once the controller is no longer
  /// measuring (the reading finished, failed, or the ring disconnected).
  void _maybeSignalStepFromState() {
    if (_isMeasuring) return;
    final completer = _allVitalsStepCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _failAllVitals(String message) {
    _set(() {
      _allVitalsPhase = AllVitalsPhase.failed;
      _allVitalsCurrentLabel = null;
      _allVitalsMessage = message;
      _allVitalsFinishedAt = DateTime.now();
    });
    unawaited(VitalsNotificationService.instance.showFailure(message));
    unawaited(_pushWidgetState());
  }

  void _finishAllVitals() {
    final state = currentWellnessState();
    final retakes = List<String>.of(_allVitalsRetakes);
    final retakeNote = retakes.isEmpty
        ? null
        : '${_joinLabels(retakes)} needed a retake — keep the ring snug.';
    _set(() {
      _allVitalsPhase = AllVitalsPhase.done;
      _allVitalsCurrentLabel = null;
      _allVitalsFinishedAt = DateTime.now();
      _allVitalsMessage = state.hasData
          ? "You're feeling ${state.title.toLowerCase()}."
              '${retakeNote == null ? '' : ' $retakeNote'}'
          : retakeNote ??
              'No clean readings came through. Make sure the ring is snug and '
                  'try again.';
    });
    unawaited(
      VitalsNotificationService.instance.showResult(state, retakeNote: retakeNote),
    );
    unawaited(_pushWidgetState());
  }

  static String _joinLabels(List<String> labels) {
    if (labels.length == 1) return labels.first;
    if (labels.length == 2) return '${labels[0]} and ${labels[1]}';
    return '${labels.sublist(0, labels.length - 1).join(', ')}, '
        'and ${labels.last}';
  }

  /// Push the latest state of being + biomarker readings to the widgets.
  Future<void> _pushWidgetState() async {
    try {
      await HomeWidgetService.instance.pushState(
        state: currentWellnessState(),
        connected: _isConnected,
        updatedAt: _vitals.updatedAt ?? DateTime.now(),
        biomarkers: _widgetBiomarkers(),
      );
    } on Object catch (error) {
      debugPrint('RING_WIDGET_PUSH failed: $error');
    }
  }

  /// The biomarker readings shown as a grid on the home-screen widget.
  List<(String, String)> _widgetBiomarkers() {
    final v = _vitals;
    final out = <(String, String)>[];
    if (v.heartRate != null) out.add(('Heart', '${v.heartRate} bpm'));
    if (v.bloodOxygen != null) out.add(('Oxygen', '${v.bloodOxygen}%'));
    if (v.hrv != null) out.add(('HRV', '${v.hrv} ms'));
    if (v.pressure != null) {
      out.add((
        'Stress',
        stressZoneLabel(stressZoneForLevel((v.pressure! / 100).clamp(0.0, 1.0))),
      ));
    }
    if (v.bloodGlucose != null) {
      out.add(('Glucose', v.bloodGlucose!.toStringAsFixed(1)));
    }
    final steps = HomeDashboard.from(this).todaySteps;
    if (steps > 0) out.add(('Steps', '$steps'));
    if (v.temperature != null) {
      out.add(('Temp', '${v.temperature!.toStringAsFixed(1)}°'));
    }
    return out.take(HomeWidgetService.biomarkerSlots).toList();
  }

  Future<void> startEcg() async {
    if (_sessionActive) {
      _set(() => _testStatus =
          'A session is recording — finish it before an ECG.');
      _publishMeasurementSnapshot();
      return;
    }
    if (_isMeasuring) return;
    _cancelEcgTimers();
    _set(() {
      _isMeasuring = true;
      _activeMeasurementLabel = 'ECG';
      _resetEcgSession();
      _ecgPreStartRemainingSeconds =
          EcgSessionSnapshot.preparationDuration.inSeconds;
      _testStatus = 'Get ready for ECG';
    });
    _publishMeasurementSnapshot();

    _ecgPreparationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed || _activeMeasurementLabel != 'ECG') {
        timer.cancel();
        return;
      }
      final remaining = (_ecgPreStartRemainingSeconds ?? 0) - 1;
      _set(() {
        _ecgPreStartRemainingSeconds = remaining <= 0 ? null : remaining;
        _testStatus = remaining <= 0
            ? 'Starting ECG contact detection'
            : 'Place your finger on the ring ECG contact';
      });
      _publishMeasurementSnapshot();
      if (remaining <= 0) {
        timer.cancel();
        _ecgPreparationTimer = null;
        unawaited(_beginEcgContactDetection());
      }
    });
  }

  Future<void> _beginEcgContactDetection() async {
    if (_disposed || _activeMeasurementLabel != 'ECG') return;
    try {
      final message = await _repo.startEcg();
      if (_disposed || _activeMeasurementLabel != 'ECG') return;
      final waitingForRing = !message.toLowerCase().contains('failed') &&
          !message.toLowerCase().contains('does not support');
      _set(() {
        if (waitingForRing) {
          _ecgSdkStarted = true;
          _ecgWaitingForContact = true;
          _testStatus = 'Touch and hold the ECG contact';
        } else {
          _finishEcgAttempt(message, successful: false);
        }
      });
      _publishMeasurementSnapshot();
      if (waitingForRing) {
        _startEcgSnapshotTicker();
        _ecgContactTimeout = Timer(_ecgContactDetectionTimeout, () {
          if (_disposed ||
              _activeMeasurementLabel != 'ECG' ||
              !_ecgWaitingForContact) {
            return;
          }
          unawaited(
            _stopEcgForReason(
              'No ECG contact detected. Please try again.',
              allowResult: false,
            ),
          );
        });
      }
    } on Object catch (error) {
      if (_disposed) return;
      _set(() {
        _testStatus = 'ECG failed: $error';
        _finishEcgAttempt('Start failed. Please try again.', successful: false);
      });
      _publishMeasurementSnapshot();
    }
  }

  Future<void> stopEcg() async {
    await _stopEcgForReason(
      'ECG stopped before completion. Please try again.',
      allowResult: false,
    );
  }

  Future<void> _stopEcgForReason(
    String reason, {
    required bool allowResult,
  }) async {
    if (_activeMeasurementLabel != 'ECG') return;
    final shouldStopSdk = _ecgSdkStarted;
    _cancelEcgTimers(keepSnapshotTicker: true);
    _set(() => _testStatus = shouldStopSdk ? 'Stopping ECG' : reason);
    final message = shouldStopSdk ? await _repo.stopEcg() : reason;
    if (_disposed) return;
    final success = allowResult && _ecgRecordingIsSuccessful();
    _set(() {
      _testStatus = success ? '$message. Reading ECG result...' : reason;
      _finishEcgAttempt(
        success ? 'ECG recording complete' : reason,
        successful: success,
      );
    });
    _publishMeasurementSnapshot();
    if (success) {
      await _readEcgResultAfterCompletion();
    }
  }

  Future<void> getEcgResult() async {
    if (_isMeasuring) return;
    await _readEcgResultAfterCompletion();
  }

  Future<void> _readEcgResultAfterCompletion() async {
    if (_readingEcgResult) return;
    // Already have a good diagnosis — just surface it (e.g. tapping "Result"
    // again after an automatic read already succeeded).
    if (_ecgResult != null && _ecgResult!.isMeasurementSuccessful) {
      _set(() => _testStatus = 'ECG result ready');
      _publishMeasurementSnapshot();
      unawaited(_persistEcgRecording());
      return;
    }
    if (!_ecgSuccessful) {
      _set(() =>
          _testStatus = 'ECG was not completed successfully. Please try again.');
      _publishMeasurementSnapshot();
      return;
    }
    _readingEcgResult = true;
    _set(() => _testStatus = 'Reading ECG result');
    // The on-device AI diagnosis is computed asynchronously and is often not
    // ready the instant the recording ends — poll until a valid (non-noise)
    // diagnosis lands.
    ParsedEcgResult? result;
    for (var attempt = 0; attempt < 8; attempt++) {
      result = await _repo.getEcgResult(
        liveHeartRate: _ecgHeartRate,
        liveHrv: _ecgHrv,
      );
      if (_disposed) {
        _readingEcgResult = false;
        return;
      }
      if (result != null && result.isMeasurementSuccessful) break;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (_disposed) {
        _readingEcgResult = false;
        return;
      }
    }
    _readingEcgResult = false;
    _set(() {
      if (result != null) {
        // Surface whatever the SDK returned — even an undiagnosed (qrsType 0)
        // or noisy (qrsType 14) read still carries a heart rate and the AF
        // flag, and the raw samples are what a foundation model needs. Only
        // overwrite a previously-successful diagnosis with a better one.
        if (_ecgResult == null ||
            !_ecgResult!.isMeasurementSuccessful ||
            result.isMeasurementSuccessful) {
          _ecgResult = result;
        }
        _testStatus = _ecgResult!.isMeasurementSuccessful
            ? 'ECG result ready'
            : 'Captured — signal too noisy to classify rhythm (saved)';
      } else if (_ecgResult == null) {
        // Only report failure if we never captured a good result; never wipe a
        // previously-successful one on a late re-read.
        _testStatus = 'ECG result was unavailable or noisy. Please try again.';
      }
    });
    _publishMeasurementSnapshot();
    unawaited(_persistEcgRecording());
  }

  /// Write the finished capture (full raw + filtered samples + diagnosis) to the
  /// local vault, exactly once per recording. Persists even when the rhythm is
  /// noisy/undiagnosed — the samples are the point.
  Future<void> _persistEcgRecording() async {
    if (_ecgPersisted || !_ecgSuccessful) return;
    final records = _ecgRecords;
    if (records == null) return;
    _ecgPersisted = true;
    try {
      final id = await records.save(
        session: _currentEcgSessionSnapshot(),
        result: _ecgResult,
      );
      if (id != null) {
        debugPrint('ECG_RECORD saved locally ($id)');
      }
    } on Object catch (error) {
      _ecgPersisted = false; // allow a retry on the next read
      debugPrint('ECG_RECORD save failed: $error');
    }
  }

  Future<void> _beginMeasurement(
    String label,
    Future<String> Function() command, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (_isMeasuring) return;
    _measurementTimeout?.cancel();
    _set(() {
      _isMeasuring = true;
      _activeMeasurementLabel = label;
      _testStatus = 'Starting $label';
    });
    _publishMeasurementSnapshot();

    try {
      final message = await command();
      if (_disposed) return;
      final waitingForRing = !message.toLowerCase().contains('failed') &&
          !message.toLowerCase().contains('does not support');
      _set(() {
        _testStatus = waitingForRing
            ? '$message. Waiting for ring result...'
            : message;
        if (!waitingForRing) {
          _isMeasuring = false;
          _activeMeasurementLabel = null;
        }
      });
      _publishMeasurementSnapshot();
      if (waitingForRing) {
        _measurementTimeout = Timer(timeout, () {
          if (_disposed || !_isMeasuring) return;
          _completeMeasurement(
            '$label did not report completion within ${timeout.inSeconds}s',
            sync: true,
          );
        });
      }
    } on Object catch (error) {
      if (_disposed) return;
      _set(() {
        _isMeasuring = false;
        _activeMeasurementLabel = null;
        _testStatus = '$label failed: $error';
      });
      _publishMeasurementSnapshot();
    }
  }

  /// Captures whether the finished measurement produced a value, and which,
  /// so the UI can distinguish a clean reading from a failed one — the two
  /// used to look identical (bug 15).
  ///
  /// Item 133: a reading is new only if the ring sent a value during this
  /// measurement, and the value shown is that one, written as the top of
  /// the screen writes it. It is then kept, so it appears in the list.
  void _recordMeasurementOutcome() {
    final type = _activeMeasureType;
    if (type == null) return;
    final reading = _measureCaptured ? _measuredReading : null;
    _lastMeasurement = MeasurementOutcome(
      type: type,
      captured: reading != null,
      at: reading?.at ?? DateTime.now(),
      value: reading?.text,
    );
    if (reading != null && reading.kind != VitalsMetricKind.stress) {
      unawaited(_keepCapturedReading(reading));
    }
    _measuredReading = null;
  }

  void _completeMeasurement(String message, {required bool sync}) {
    _measurementTimeout?.cancel();
    if (_disposed) return;
    _set(() {
      _isMeasuring = false;
      _activeMeasurementLabel = null;
      _testStatus = message;
      _recordMeasurementOutcome();
    });
    _publishMeasurementSnapshot();
    _maybeSignalStepFromState();
    if (sync) {
      unawaited(_syncDeviceData());
    }
  }

  void _resetEcgSession() {
    _ecgPreStartRemainingSeconds = null;
    _ecgWaitingForContact = false;
    _ecgSdkStarted = false;
    _ecgSuccessful = false;
    _ecgPersisted = false;
    _readingEcgResult = false;
    _ecgStartedAt = null;
    _ecgEndedAt = null;
    _ecgRawSamples.clear();
    _ecgFilteredSamples.clear();
    _ecgRr = null;
    _ecgHrv = null;
    _ecgHeartRate = null;
    _ecgBloodPressure = null;
    _ecgContactAttached = null;
    _ecgEndReason = null;
    _ecgFailureReason = null;
    _ecgResult = null;
  }

  void _cancelEcgTimers({bool keepSnapshotTicker = false}) {
    _measurementTimeout?.cancel();
    _measurementTimeout = null;
    _ecgPreparationTimer?.cancel();
    _ecgPreparationTimer = null;
    _ecgContactTimeout?.cancel();
    _ecgContactTimeout = null;
    if (!keepSnapshotTicker) {
      _ecgSnapshotTicker?.cancel();
      _ecgSnapshotTicker = null;
    }
  }

  void _beginEcgRecording(DateTime startedAt) {
    _ecgContactTimeout?.cancel();
    _ecgContactTimeout = null;
    _measurementTimeout?.cancel();
    _ecgStartedAt = startedAt;
    _ecgEndedAt = null;
    _ecgWaitingForContact = false;
    _ecgPreStartRemainingSeconds = null;
    _ecgRawSamples.clear();
    _ecgFilteredSamples.clear();
    _ecgEndReason = null;
    _ecgFailureReason = null;
    _ecgSuccessful = false;
    _testStatus = 'ECG recording started. Hold still.';
    _measurementTimeout = Timer(EcgSessionSnapshot.recommendedDuration, () {
      if (_disposed || _activeMeasurementLabel != 'ECG') return;
      unawaited(
        _stopEcgForReason('60-second ECG complete.', allowResult: true),
      );
    });
  }

  void _finishEcgAttempt(String reason, {required bool successful}) {
    _cancelEcgTimers();
    _ecgEndedAt ??= DateTime.now();
    _ecgEndReason = reason;
    _ecgFailureReason = successful ? null : reason;
    _ecgSuccessful = successful;
    _ecgWaitingForContact = false;
    _ecgPreStartRemainingSeconds = null;
    _ecgSdkStarted = false;
    if (!successful) {
      _ecgResult = null;
    }
    _isMeasuring = false;
    _activeMeasurementLabel = null;
  }

  void _startEcgSnapshotTicker() {
    _ecgSnapshotTicker?.cancel();
    _ecgSnapshotTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed || _activeMeasurementLabel != 'ECG') {
        timer.cancel();
        return;
      }
      _publishMeasurementSnapshot();
    });
  }

  void _mergeEcgUpdate(_EcgEventUpdate update) {
    if (!update.hasData) return;

    if (update.contactAttached != null) {
      _ecgContactAttached = update.contactAttached;
    } else if (_ecgWaitingForContact && update.hasWaveform) {
      _ecgContactAttached = true;
    }

    if (_ecgWaitingForContact && update.detectsContact) {
      _beginEcgRecording(DateTime.now());
    }

    if (_ecgStartedAt == null) return;

    if (update.rawSamples.isNotEmpty) {
      _ecgRawSamples.addAll(update.rawSamples);
    }
    if (update.filteredSamples.isNotEmpty) {
      _ecgFilteredSamples.addAll(update.filteredSamples);
    }
    _ecgRr = update.rr ?? _ecgRr;
    _ecgHrv = update.hrv ?? _ecgHrv;
    _ecgHeartRate = update.heartRate ?? _ecgHeartRate;
    _ecgBloodPressure = update.bloodPressure ?? _ecgBloodPressure;
  }

  bool _ecgRecordingIsSuccessful() {
    final startedAt = _ecgStartedAt;
    final endedAt = _ecgEndedAt ?? DateTime.now();
    if (startedAt == null || _ecgFailureReason != null) return false;
    final elapsed = endedAt.difference(startedAt);
    return elapsed >= EcgSessionSnapshot.recommendedDuration &&
        (_ecgFilteredSamples.isNotEmpty || _ecgRawSamples.isNotEmpty);
  }

  EcgSessionSnapshot _currentEcgSessionSnapshot() {
    return EcgSessionSnapshot(
      startedAt: _ecgStartedAt,
      endedAt: _ecgEndedAt,
      capturedAt: DateTime.now(),
      preStartRemainingSeconds: _ecgPreStartRemainingSeconds,
      waitingForContact: _ecgWaitingForContact,
      rawSamples: List<double>.unmodifiable(_ecgRawSamples),
      filteredSamples: List<double>.unmodifiable(_ecgFilteredSamples),
      rr: _ecgRr,
      hrv: _ecgHrv,
      heartRate: _ecgHeartRate,
      bloodPressure: _ecgBloodPressure,
      contactAttached: _ecgContactAttached,
      endReason: _ecgEndReason,
      failureReason: _ecgFailureReason,
      successful: _ecgSuccessful,
    );
  }

  MeasurementPageSnapshot _currentMeasurementSnapshot() {
    return MeasurementPageSnapshot(
      connected: _isConnected,
      busy: _isMeasuring,
      activeMeasurement: _activeMeasurementLabel,
      status: _testStatus,
      ecgResult: _ecgResult,
      ecgSession: _currentEcgSessionSnapshot(),
      features: _features,
      history: _history,
      vitals: _vitals,
    );
  }

  void _publishMeasurementSnapshot() {
    measurementSnapshot.value = _currentMeasurementSnapshot();
    _syncForegroundService();
  }

  /// What the foreground service is being asked for, so a poll that
  /// changed nothing can be recognised as such.
  ForegroundServiceIntent? _lastForegroundIntent;

  void _syncForegroundService() {
    if (!Platform.isAndroid) return;

    // Item 62: this is reached from _publishMeasurementSnapshot, which the
    // connection poll calls every two seconds. Each call crossed to the
    // platform three times — check permission, ask if denied, read whether
    // the service runs, reset the repeat interval — for a state that had
    // almost never changed. Battery for nothing, a permission prompt on a
    // loop for anyone who said no once, and a heartbeat timer restarted
    // before it could fire.
    final intent = ForegroundServiceIntent(
      shouldRun: _foregroundServiceEnabled && _pairedRing != null,
      intervalMinutes: _periodicSyncIntervalMinutes,
    );
    if (intent == _lastForegroundIntent) {
      // The notification text still follows the ring, which is cheap and
      // is the part a person actually sees change.
      if (intent.shouldRun) _updateForegroundNotification();
      return;
    }
    _lastForegroundIntent = intent;
    // Bug 21 (2): this used to require _isConnected, so the moment the ring
    // dropped, the service whose whole job is to reconnect it was shut down
    // — and with it the alert evaluation. A disconnected ring is exactly
    // when it is needed. It runs whenever it is enabled and a ring is
    // paired, and says so in its notification.
    if (_foregroundServiceEnabled && _pairedRing != null) {
      // A new service has no text yet, whatever was sent to the last one.
      _lastForegroundNotification = null;
      unawaited(
        RingForegroundService.start(
          intervalMinutes: _periodicSyncIntervalMinutes,
        ).then((_) => _updateForegroundNotification()),
      );
    } else {
      unawaited(RingForegroundService.stop());
    }
  }

  /// Item 110: the last notification text sent to the service, so the
  /// platform is only told when it changes, not on every poll.
  ({String title, String body})? _lastForegroundNotification;

  void _sendForegroundNotification(String title, String body) {
    final next = (title: title, body: body);
    if (next == _lastForegroundNotification) return;
    _lastForegroundNotification = next;
    unawaited(RingForegroundService.update(title: title, body: body));
  }

  void _updateForegroundNotification() {
    if (!Platform.isAndroid ||
        !_foregroundServiceEnabled ||
        _pairedRing == null) {
      return;
    }
    if (!_isConnected) {
      _sendForegroundNotification(
        _pairedRing?.displayName ?? 'Vyana',
        'Reconnecting to your ring…',
      );
      return;
    }
    final battery = _vitals.battery != null && _vitals.battery! > 0
        ? _vitals.battery
        : _basicInfo?.batteryPower;
    final heartRate = _vitals.heartRate != null && _vitals.heartRate! > 0 ? _vitals.heartRate : null;
    final spO2 = _vitals.bloodOxygen != null && _vitals.bloodOxygen! > 0 ? _vitals.bloodOxygen : null;
    final hrv = _vitals.hrv != null && _vitals.hrv! > 0 ? _vitals.hrv : null;

    final parts = <String>[
      if (battery != null && battery > 0) 'Battery $battery%',
      if (heartRate != null) 'HR $heartRate',
      if (spO2 != null) 'SpO₂ $spO2%',
      if (hrv != null) 'HRV $hrv',
    ];
    final body = parts.isEmpty ? 'Ring connected' : parts.join(' · ');

    _sendForegroundNotification(_pairedRing?.displayName ?? 'Vyana', body);
  }
}

/// Single owner of the ring connection for the whole app.
final ringControllerProvider = ChangeNotifierProvider<RingController>((ref) {
  final controller = RingController(
    historyCache: ref.watch(ringHistoryCacheServiceProvider),
    ecgRecords: ref.watch(ecgRecordServiceProvider),
  );
  // Bug 6 (1): alerts are evaluated on every background heartbeat, so the
  // elapsed-time ones fire without the UI being alive.
  controller.onBackgroundTick =
      () => ref.read(ringAlertServiceProvider).evaluate(controller);
  controller.initialize();
  ref.onDispose(controller.dispose);
  return controller;
});

/// The result of one finished measurement, held so the UI can report it.
/// Bug 15: success and failure both used to leave the button on its default
/// subtitle, so a reading that worked looked exactly like one that did not.
class MeasurementOutcome {
  const MeasurementOutcome({
    required this.type,
    required this.captured,
    required this.at,
    this.value,
  });

  final DeviceAppControlMeasureHealthDataType type;

  /// Whether the ring returned a plausible value.
  final bool captured;
  final DateTime at;

  /// The value as the ring reported it, for the "New reading · 36.4 °C" line.
  final String? value;

  String get clockLabel =>
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
}
