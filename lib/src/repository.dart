part of '../main.dart';

/// Sends every command to whichever ring is paired. The SDK keeps the two
/// kinds apart and runs only one of them.
class RingRepository {
  RingRepository({RingManager? manager}) : _plugin = manager ?? RingManager();

  final RingManager _plugin;
  static const MethodChannel _permissionChannel = MethodChannel(
    'vyana/permissions',
  );
  static const MethodChannel _deviceChannel = MethodChannel(
    'vyana/ring_device',
  );

  /// [savedRing] decides which ring's SDK is started. This does not connect.
  Future<void> initialize(
    void Function(dynamic event) onEvent, {
    SavedPranaRing? savedRing,
  }) async {
    await _plugin.initialize(
      savedRing: savedRing?.toSdkRing(),
      isLogEnable: true,
    );
    _plugin.onListening((event) => onEvent(_withRingKind(event)));
  }

  /// The ring being talked to, from the moment connecting to it begins.
  RingKind get activeKind =>
      _plugin.voice == null ? RingKind.prana : RingKind.svara;

  /// The SDK reports a connected ring without saying which kind it is.
  dynamic _withRingKind(dynamic event) {
    if (event is! Map) return event;
    final device = event[NativeEventType.deviceInfo];
    if (device is! Map) return event;
    return {
      ...event,
      NativeEventType.deviceInfo: {
        for (final MapEntry(:key, :value) in device.entries)
          // The maker's name for it, which nobody has seen.
          if (key != 'name' || activeKind.storesName) key: value,
        'kind': activeKind.id,
      },
    };
  }

  /// Hold to talk and the ring's own recordings, on a ring with a mic.
  RingVoice? get voice => _plugin.voice;

  RingCapabilities get capabilities => _plugin.capabilities;

  /// Android asks to pair a SVARA in system Bluetooth just after connecting.
  Stream<SvaraPairing> get pairingPrompts => _plugin.pairingPrompts;

  /// How long a scan started now would wait first. Android allows an app only
  /// a few scan starts in half a minute.
  Duration get scanDelay => _plugin.scanDelay;

  String get sdkVersion => _plugin.sdkVersion;

  Future<bool> isConnected() async {
    final state = await bluetoothState();
    return state == BluetoothState.connected;
  }

  Future<DeviceBasicSnapshot?> probeConnectedBasicInfo() async {
    try {
      final response = await _plugin.queryDeviceBasicInfo().timeout(
        const Duration(seconds: 5),
      );
      if (response?.statusCode != PluginState.succeed) return null;
      return DeviceBasicSnapshot.fromDynamic(response?.data);
    } on Object catch (error) {
      debugPrint('PRANA_CONNECTION_PROBE_FAILED $error');
      return null;
    }
  }

  Future<int?> bluetoothState() async {
    final adapterEnabled = await _androidBluetoothEnabled();
    if (adapterEnabled == false) return BluetoothState.off;

    try {
      final state = await _plugin.getBluetoothState();
      return state;
    } on MissingPluginException {
      return null;
    }
  }

  /// Ask the system to turn Bluetooth on, returning whether anything was
  /// shown. iOS has no equivalent — no app may enable the radio or open that
  /// settings pane — so there the caller says what to do instead.
  Future<bool> requestEnableBluetooth() async {
    if (!Platform.isAndroid) return false;
    try {
      final shown = await _deviceChannel
          .invokeMethod<bool>('requestEnableBluetooth');
      return shown ?? false;
    } on MissingPluginException {
      return false;
    } on Object catch (error) {
      debugPrint('ANDROID_BLUETOOTH_ENABLE_FAILED $error');
      return false;
    }
  }

  Future<bool?> _androidBluetoothEnabled() async {
    if (!Platform.isAndroid) return null;

    try {
      return await _deviceChannel.invokeMethod<bool>('isBluetoothEnabled');
    } on MissingPluginException {
      return null;
    } on Object catch (error) {
      debugPrint('ANDROID_BLUETOOTH_STATE_FAILED $error');
      return null;
    }
  }

  Future<ScanAccess> ensureScanAccess() async {
    if (!Platform.isAndroid) return const ScanAccess.granted();

    try {
      final payload = await _permissionChannel.invokeMapMethod<String, dynamic>(
        'requestBleScanAccess',
      );
      return ScanAccess.fromMap(payload ?? const {});
    } on MissingPluginException {
      return const ScanAccess.granted();
    }
  }

  Future<List<dynamic>> scanDevices({int seconds = 6}) async {
    final devices = await _plugin.scanDevice(time: seconds);
    final list = List<dynamic>.from(devices);
    list.sort((a, b) => deviceRssi(b).compareTo(deviceRssi(a)));
    return list;
  }

  Future<bool> connect(dynamic device) async {
    if (ringKindOf(device) == RingKind.svara) return _connectSvara(device);
    if (await isConnected()) return true;

    final stateReady = _waitForConnected(timeout: const Duration(seconds: 12));
    final sdkResult = _plugin
        .connectDevice(device)
        .then((connected) => connected == true)
        .timeout(const Duration(seconds: 12), onTimeout: () => false)
        .catchError((Object _) => false);

    final ready = await stateReady;
    if (ready) return true;

    await sdkResult;
    return isConnected();
  }

  Future<bool> _connectSvara(dynamic device) async {
    if (device is! DiscoveredRing) return false;
    try {
      return await _plugin
          .connectDevice(device)
          .timeout(_svaraConnectTimeout, onTimeout: () => false);
    } on Object catch (error) {
      debugPrint('RING_CONNECT_FAILED $error');
      return false;
    }
  }

  static const _svaraConnectTimeout = Duration(seconds: 60);

  /// Connects to the saved [ring] by its address, without a scan for a PRANA.
  /// SVARA's own SDK looks for its ring. The limits are longer than the SDK's
  /// own, so they only end a call that never answers.
  Future<bool> reconnect(SavedPranaRing ring) async {
    try {
      return await _plugin.reconnect(ring.toSdkRing()).timeout(
            ring.kind == RingKind.svara
                ? _svaraConnectTimeout
                : const Duration(seconds: 25),
            onTimeout: () => false,
          );
    } on Object catch (error) {
      debugPrint('RING_RECONNECT_FAILED $error');
      return false;
    }
  }

  /// Tells the SDK that the connected PRANA is the paired ring, when it got
  /// connected some other way than [connect]: by itself, or because system
  /// Bluetooth already had it. Until then a scan would look for every kind.
  Future<void> adopt(SavedPranaRing ring) async {
    if (ring.kind != RingKind.prana || _plugin.pairedKind != null) return;
    await reconnect(ring);
  }

  /// Back to no ring paired, whether or not the ring answers.
  Future<void> forget() async {
    try {
      await _plugin.forget().timeout(const Duration(seconds: 30));
    } on Object catch (error) {
      debugPrint('RING_FORGET_FAILED $error');
    }
  }

  /// The connected ring's own MAC address, or null when it does not say.
  Future<String?> connectedRingMac() => _safePluginCall<String?>(() async {
        final response = await _plugin
            .queryDeviceMacAddress()
            .timeout(const Duration(seconds: 3));
        return response?.statusCode == PluginState.succeed
            ? response?.data
            : null;
      });

  Future<bool> _waitForConnected({
    required Duration timeout,
    Duration interval = const Duration(milliseconds: 350),
  }) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < timeout) {
      if (await isConnected()) return true;
      await Future<void>.delayed(interval);
    }
    return isConnected();
  }

  Future<bool> disconnect() async {
    final disconnected = await _plugin.disconnectDevice();
    return disconnected == true;
  }

  Future<RingUnpairResult> unpair() async {
    try {
      return await _plugin.unpair();
    } on MissingPluginException {
      return const RingUnpairResult(unpaired: true);
    } on Object catch (error) {
      debugPrint('RING_UNPAIR_FAILED $error');
      return const RingUnpairResult(unpaired: false);
    }
  }

  /// [includeSleep] is false for the overnight syncs (bug 19): asking the
  /// ring for sleep data mid-night appears to close the open sleep record,
  /// and the firmware does not reopen it, so the night ends at the time of
  /// the request. Everything else — HR, battery, steps — still syncs, so the
  /// connection and the alerts are unaffected.
  Future<RingSyncResult> sync({bool includeSleep = true}) async {
    final basic = await _safePluginCall<DeviceBasicSnapshot?>(() async {
      final response = await _plugin
          .queryDeviceBasicInfo()
          .timeout(const Duration(seconds: 8));
      return response?.statusCode == PluginState.succeed
          ? DeviceBasicSnapshot.fromDynamic(response?.data)
          : null;
    });

    final readyForFeatureQuery = await _waitForConnected(
      timeout: const Duration(seconds: 4),
      interval: const Duration(milliseconds: 250),
    );
    final features = readyForFeatureQuery ? await _resolveDeviceFeatures() : null;
    if (!readyForFeatureQuery) {
      debugPrint('RING_FEATURES skipped until Bluetooth ReadWriteOK');
    }

    final supportsInvasiveHistory =
        features?.supportsAny(const [
          'isSupportBloodGlucose',
          'isSupportUricAcid',
          'isSupportBloodKetone',
          'isSupportBloodFat',
        ]) ??
        true;
    if (activeKind == RingKind.svara) {
      final history = await _svaraHistory();
      debugPrint('RING_VOICE holdToTalk=${capabilities.holdToTalk} '
          'recordings=${capabilities.ringRecordings}');
      debugPrint('RING_HISTORY records=${history.totalRecords}');
      return RingSyncResult(
        basicInfo: basic,
        features: features,
        history: history,
        vitals: RingVitals.fromHistory(history, basic),
      );
    }

    final history = RingHistory(
      steps: await _queryHistorySafely(HealthDataType.step, 'steps'),
      sleep: await _queryHistorySafely(
        HealthDataType.sleep,
        'sleep',
        enabled: includeSleep,
      ),
      heartRate: await _queryHistorySafely(
        HealthDataType.heartRate,
        'heartRate',
      ),
      bloodPressure: await _queryHistorySafely(
        HealthDataType.bloodPressure,
        'bloodPressure',
      ),
      combined: await _queryHistorySafely(
        HealthDataType.combinedData,
        'combined',
      ),
      invasive: await _queryHistorySafely(
        HealthDataType.invasiveComprehensiveData,
        'invasive',
        enabled: supportsInvasiveHistory,
      ),
      sport: await _queryHistorySafely(
        HealthDataType.sportHistoryData,
        'sport',
        enabled: features?.supports('isSupportSport') ?? true,
      ),
    );

    debugPrint('RING_BASIC ${basic?.toLogString() ?? 'unavailable'}');
    debugPrint('RING_FEATURES ${features?.toLogString() ?? 'unavailable'}');
    debugPrint('RING_HISTORY records=${history.totalRecords}');
    return RingSyncResult(
      basicInfo: basic,
      features: features,
      history: history,
      vitals: RingVitals.fromHistory(history, basic),
    );
  }

  /// SVARA's seven days. Every type comes from one read, so if any of them
  /// failed the read did, and this throws: what is stored must stay, and an
  /// empty answer would replace it.
  Future<RingHistory> _svaraHistory() async {
    Future<List<dynamic>> records(int type) async {
      final response = await _plugin.queryDeviceHealthData(type);
      return switch (response?.statusCode) {
        PluginState.succeed => List<dynamic>.from(response?.data ?? const []),
        PluginState.unavailable => const [],
        _ => throw StateError('The ring did not hand over its history.'),
      };
    }

    return RingHistory(
      steps: await records(HealthDataType.step),
      sleep: await records(HealthDataType.sleep),
      heartRate: await records(HealthDataType.heartRate),
      combined: await records(HealthDataType.combinedData),
      bloodPressure: const [],
      invasive: const [],
      sport: const [],
    );
  }

  /// Fetches the capability bitmap, retrying when it comes back empty.
  ///
  /// Android answers from a live `isSupportFunction` query, but iOS derives the
  /// bitmap from advertisement/scan data plus the post-connect handshake. After
  /// an auto-reconnect (no fresh scan) the SDK can briefly report no
  /// capabilities, which would otherwise hide every measurement. We retry across
  /// a few seconds and, as a last resort on iOS, refresh advertisement data with
  /// a short scan before giving up.
  Future<DeviceFeatureSnapshot?> _resolveDeviceFeatures() async {
    Future<DeviceFeatureSnapshot?> query() {
      return _safePluginCall<DeviceFeatureSnapshot?>(() async {
        final feature = await _plugin.getDeviceFeature();
        return feature == null
            ? null
            : DeviceFeatureSnapshot.fromDynamic(feature);
      });
    }

    // The iOS SDK already polls the peripheral's supportItems for a few seconds
    // internally, so a null here means the bitmap is genuinely absent — most
    // often because the ring was auto-reconnected without a fresh scan. Refresh
    // advertisement data with a short scan and re-query before giving up.
    var snapshot = await query();
    if (snapshot != null) {
      final has = [
        for (final MapEntry(:key, :value) in snapshot.flags.entries)
          if (value) key.replaceFirst('isSupport', ''),
      ];
      debugPrint('RING_FEATURES ${has.join(',')}');
    }
    if (snapshot != null || !Platform.isIOS) return snapshot;
    // SVARA answers from the ring itself, and with no ring paired a scan
    // would start the other kind's SDK beside a connected PRANA.
    if (_plugin.pairedKind?.name != RingKind.prana.id) return null;

    debugPrint('RING_FEATURES empty on iOS, refreshing via scan');
    await _safePluginCall(() => _plugin.scanDevice(time: 3));
    for (var attempt = 0; snapshot == null && attempt < 2; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      snapshot = await query();
    }
    return snapshot;
  }

  Future<List<dynamic>> _queryHistorySafely(
    int type,
    String label, {
    bool enabled = true,
  }) async {
    if (!enabled) {
      debugPrint('RING_HISTORY $label skipped by feature flags');
      return const [];
    }

    final records = await _safePluginCall<List<dynamic>>(
      () => _queryHistory(type),
    );
    final safeRecords = records ?? const <dynamic>[];
    debugPrint('RING_HISTORY $label=${safeRecords.length}');
    return safeRecords;
  }

  Future<List<dynamic>> _queryHistory(int type) async {
    final response = await _plugin.queryDeviceHealthData(type);
    if (response?.statusCode != PluginState.succeed) return [];
    return List<dynamic>.from(response?.data ?? const []);
  }

  Future<HealthMonitoringApplyResult> setHealthMonitoring({
    required bool enabled,
    required int intervalMinutes,
  }) async {
    final kind = activeKind;
    final interval = clampHealthMonitoringInterval(
      intervalMinutes,
      min: kind.monitoringMinMinutes,
    );
    final response = await _safePluginCall(() {
      // The SDK call never returns when the ring does not answer — the
      // basic-info query has carried a timeout for that reason since v1.0,
      // and this one did not. In setup that left "Working…" on screen with
      // no way forward and no way back out. _safePluginCall turns the
      // TimeoutException into a null response, which already reads as
      // "Ring did not respond. Stay close and try again."
      return _plugin
          .setDeviceHealthMonitoringMode(
            isEnable: enabled,
            interval: interval,
          )
          // SVARA has a schedule for each metric, and confirms them in turn.
          .timeout(kHealthMonitoringApplyTimeout *
              (kind == RingKind.svara ? 3 : 1));
    });

    final code = readInt(response, const ['statusCode', 'code']);
    final successful = code == PluginState.succeed;
    debugPrint(
      'HEALTH_MONITORING_APPLY enabled=$enabled interval=${interval}m '
      'status=$code ok=$successful',
    );
    final message = successful
        ? enabled
            ? 'Ring confirmed · every $interval min'
            : 'Ring confirmed · monitoring off'
        : response == null
            ? 'Ring did not respond. Stay close and try again.'
            : code == PluginState.unavailable
                ? 'This ring does not measure on its own.'
                : _statusMessage(response, 'Health monitoring updated');

    return HealthMonitoringApplyResult(
      successful: successful,
      message: message,
      settings: HealthMonitoringSettings(
        enabled: enabled,
        intervalMinutes: interval,
        ringAcknowledged: successful,
        lastMessage: message,
      ),
    );
  }

  Future<String> findDevice() async {
    final response = await _safePluginCall(() {
      return _plugin.findDevice();
    });
    return _statusMessage(response, 'Find ring command sent');
  }

  Future<bool> restoreFactorySettings() async {
    final response = await _safePluginCall(() => _plugin.restoreFactorySettings());
    final ok = response?.statusCode == PluginState.succeed;
    debugPrint('PRANA_FACTORY_RESET status=${response?.statusCode} ok=$ok');
    return ok;
  }

  Future<int?> deleteRingHealthDataStatus(int type, String label) async {
    final response = await _safePluginCall(
      () => _plugin.deleteDeviceHealthData(type),
    );
    final code = response?.statusCode;
    debugPrint(
      'PRANA_DELETE_HISTORY $label status=$code '
      'ok=${code == PluginState.succeed} '
      'skipped=${code == PluginState.unavailable}',
    );
    return code;
  }

  Future<bool> deleteAllSupportedRingHealthData(
    DeviceFeatureSnapshot? features,
  ) async {
    final targets = ringHealthDeleteTargets(features);
    final results = <({String label, int? statusCode})>[];
    for (final target in targets) {
      final code = await deleteRingHealthDataStatus(target.type, target.label);
      results.add((label: target.label, statusCode: code));
    }
    final ok = ringHealthDeleteSucceeded(results);
    debugPrint('PRANA_DELETE_HISTORY ok=$ok types=${targets.length}');
    return ok;
  }

  Future<RingNameUpdateResult> renameConnectedRing(String name) async {
    final cleanName = normalizeRingName(name);
    if (cleanName == null) {
      return const RingNameUpdateResult(
        successful: false,
        name: '',
        message: 'Ring name is required',
      );
    }

    // The native call speaks PRANA's protocol, and must never reach another
    // ring.
    if (!activeKind.storesName) {
      return RingNameUpdateResult(
        successful: false,
        name: cleanName,
        message: 'Ring does not support BLE name changes',
      );
    }

    final response = await _safePluginCall<Map<dynamic, dynamic>>(() async {
      final payload = await _deviceChannel.invokeMapMethod<String, dynamic>(
        'setDeviceName',
        {'name': cleanName},
      );
      return Map<dynamic, dynamic>.from(payload ?? const {});
    });
    debugPrint('RING_RENAME_RESPONSE $response');
    final code = readInt(response, const ['statusCode', 'code']);
    if (code == PluginState.succeed) {
      return RingNameUpdateResult(
        successful: true,
        name: cleanName,
        message: 'Ring renamed to $cleanName',
      );
    }
    if (code == PluginState.unavailable) {
      return RingNameUpdateResult(
        successful: false,
        name: cleanName,
        message: 'Ring does not support BLE name changes',
      );
    }
    if (response == null) {
      return RingNameUpdateResult(
        successful: false,
        name: cleanName,
        message: 'Ring rename command is unavailable on this platform',
      );
    }
    return RingNameUpdateResult(
      successful: false,
      name: cleanName,
      message: 'Ring name change failed${_ringRenameDetails(response)}',
    );
  }

  /// Starts or stops a reading. Whether the ring took the command.
  Future<bool> measure(
    DeviceAppControlMeasureHealthDataType type,
    bool isEnable,
  ) async {
    final response = await _safePluginCall(() {
      return _plugin.appControlMeasureHealthData(isEnable, type);
    });
    return response?.statusCode == PluginState.succeed;
  }

  // ── Activity sessions (Sadhana) ──────────────────────────────────────────
  /// Drives the ring's sport mode. State is one of DeviceSportState; sportType
  /// is a DeviceSportType code.
  Future<bool> controlSport(DeviceSportState state, int sportType) async {
    final response = await _safePluginCall(
      () => _plugin.appControlSport(state, sportType),
    );
    return response?.statusCode == PluginState.succeed;
  }

  Future<bool> startSport(int sportType) =>
      controlSport(DeviceSportState.start, sportType);
  Future<bool> pauseSport(int sportType) =>
      controlSport(DeviceSportState.pause, sportType);
  Future<bool> resumeSport(int sportType) =>
      controlSport(DeviceSportState.continueSport, sportType);
  Future<bool> stopSport(int sportType) =>
      controlSport(DeviceSportState.stop, sportType);

  /// Toggles realtime data streaming (used to capture live HR during a session).
  Future<bool> setRealtimeData(
    bool enable, {
    DeviceRealTimeDataType dataType = DeviceRealTimeDataType.heartRate,
  }) async {
    final response = await _safePluginCall(
      () => _plugin.realTimeDataUpload(enable, dataType: dataType),
    );
    return response?.statusCode == PluginState.succeed;
  }

  Future<String> startEcg() async {
    final response = await _safePluginCall(() => _plugin.startECGMeasurement());
    return _statusMessage(response, 'ECG measurement started');
  }

  Future<String> stopEcg() async {
    final response = await _safePluginCall(() => _plugin.stopECGMeasurement());
    return _statusMessage(response, 'ECG measurement stopped');
  }

  Future<ParsedEcgResult?> getEcgResult({
    int? liveHeartRate,
    int? liveHrv,
  }) async {
    final response = await _safePluginCall(() => _plugin.getECGResult());
    if (response?.statusCode != PluginState.succeed || response?.data == null) {
      return null;
    }
    return ParsedEcgResult.fromDynamic(
      response!.data,
      liveHeartRate: liveHeartRate,
      liveHrv: liveHrv,
    );
  }
}

class ScanAccess {
  const ScanAccess({
    required this.granted,
    required this.permissionsGranted,
    required this.locationEnabled,
    required this.missingPermissions,
  });

  const ScanAccess.granted()
    : granted = true,
      permissionsGranted = true,
      locationEnabled = true,
      missingPermissions = const [];

  final bool granted;
  final bool permissionsGranted;
  final bool locationEnabled;
  final List<String> missingPermissions;

  factory ScanAccess.fromMap(Map<dynamic, dynamic> source) {
    return ScanAccess(
      granted: source['granted'] == true,
      permissionsGranted: source['permissionsGranted'] == true,
      locationEnabled: source['locationEnabled'] == true,
      missingPermissions: List<String>.from(
        source['missingPermissions'] ?? const [],
      ),
    );
  }

  String get message {
    if (!permissionsGranted) {
      return 'Bluetooth or Nearby Devices permission is required to discover rings.';
    }
    if (!locationEnabled) {
      return 'Turn on Location services so this phone can discover nearby BLE rings.';
    }
    return 'Bluetooth scan access is ready.';
  }

  String get denialTitle {
    if (!permissionsGranted) return 'Bluetooth access needed';
    if (!locationEnabled) return 'Location services off';
    return 'Scan access needed';
  }

  String get denialIcon {
    if (!permissionsGranted) return 'bluetooth';
    if (!locationEnabled) return 'target';
    return 'shield';
  }

  String get denialHint {
    if (!permissionsGranted) {
      return 'Allow Bluetooth and Nearby Devices for Vyana in system settings, '
          'then try scanning again.';
    }
    if (!locationEnabled) {
      return 'Turn on Location so this phone can discover nearby BLE rings, '
          'then try scanning again.';
    }
    return message;
  }

  bool get needsAppSettings => !permissionsGranted;

  bool get needsLocationSettings => permissionsGranted && !locationEnabled;
}

Future<T?> _safePluginCall<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on MissingPluginException {
    return null;
  } on Object catch (error) {
    debugPrint('RING_PLUGIN_CALL_FAILED $error');
    return null;
  }
}

String _statusMessage(dynamic response, String success) {
  final code = readInt(response, const ['statusCode', 'code']);
  if (code == PluginState.succeed || response == null) return success;
  if (code == PluginState.unavailable) {
    return 'Device does not support this command';
  }
  return 'Command failed';
}

String _ringRenameDetails(dynamic response) {
  final details = <String>[];
  final sdkCode = readInt(response, const ['sdkCode']);
  if (sdkCode != null) details.add('SDK code $sdkCode');

  final sdkState = readAny(response, const ['sdkState']);
  if (sdkState != null && sdkState.toString().isNotEmpty) {
    details.add('SDK state $sdkState');
  }

  final data = readAny(response, const ['data']);
  if (data != null && data.toString().isNotEmpty && data.toString() != '{}') {
    details.add('data $data');
  }

  return details.isEmpty ? '' : ' (${details.join(', ')})';
}
