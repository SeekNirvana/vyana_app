part of '../main.dart';

class RingSyncResult {
  const RingSyncResult({
    required this.basicInfo,
    required this.features,
    required this.history,
    required this.vitals,
  });

  final DeviceBasicSnapshot? basicInfo;
  final DeviceFeatureSnapshot? features;
  final RingHistory history;
  final RingVitals vitals;
}

class RingNameUpdateResult {
  const RingNameUpdateResult({
    required this.successful,
    required this.name,
    required this.message,
  });

  final bool successful;
  final String name;
  final String message;
}

class RingResetResult {
  const RingResetResult({
    required this.success,
    required this.message,
  });

  final bool success;
  final String message;
}

class RingHealthDeleteTarget {
  const RingHealthDeleteTarget({
    required this.type,
    required this.label,
  });

  final int type;
  final String label;
}

/// Health history types to wipe on the ring when factory reset is unavailable.
/// Mirrors the history types Vyana syncs, gated on the same feature flags.
List<RingHealthDeleteTarget> ringHealthDeleteTargets(
  DeviceFeatureSnapshot? features,
) {
  final supportsInvasive =
      features?.supportsAny(const [
        'isSupportBloodGlucose',
        'isSupportUricAcid',
        'isSupportBloodKetone',
        'isSupportBloodFat',
      ]) ??
      true;
  final supportsSport = features?.supports('isSupportSport') ?? true;

  return [
    const RingHealthDeleteTarget(type: HealthDataType.step, label: 'step'),
    const RingHealthDeleteTarget(type: HealthDataType.sleep, label: 'sleep'),
    const RingHealthDeleteTarget(
      type: HealthDataType.heartRate,
      label: 'heartRate',
    ),
    const RingHealthDeleteTarget(
      type: HealthDataType.bloodPressure,
      label: 'bloodPressure',
    ),
    const RingHealthDeleteTarget(
      type: HealthDataType.combinedData,
      label: 'combined',
    ),
    if (supportsInvasive)
      const RingHealthDeleteTarget(
        type: HealthDataType.invasiveComprehensiveData,
        label: 'invasive',
      ),
    if (supportsSport)
      const RingHealthDeleteTarget(
        type: HealthDataType.sportHistoryData,
        label: 'sport',
      ),
  ];
}

const _coreRingHealthDeleteLabels = {
  'step',
  'sleep',
  'heartRate',
  'bloodPressure',
  'combined',
};

bool isCoreRingHealthDeleteLabel(String label) =>
    _coreRingHealthDeleteLabels.contains(label);

/// True when every core delete succeeded and no core delete hard-failed.
/// Optional types (sport, invasive) may return [PluginState.unavailable] — that
/// is normal on rings that sync sport but do not expose a delete command.
bool ringHealthDeleteSucceeded(
  Iterable<({String label, int? statusCode})> results,
) {
  var anyCoreSuccess = false;
  var anyCoreFailure = false;

  for (final result in results) {
    final isCore = isCoreRingHealthDeleteLabel(result.label);
    switch (result.statusCode) {
      case PluginState.succeed:
        if (isCore) anyCoreSuccess = true;
      case PluginState.unavailable:
        break;
      default:
        if (isCore) anyCoreFailure = true;
    }
  }

  return !anyCoreFailure && anyCoreSuccess;
}

/// SDK-allowed automatic health monitoring interval (minutes).
const kHealthMonitoringMinInterval = 1;
const kHealthMonitoringMaxInterval = 60;

/// How long to wait for the ring to confirm a health-monitoring change
/// before giving up. The SDK call itself never times out.
const kHealthMonitoringApplyTimeout = Duration(seconds: 12);
const kHealthMonitoringDefaultInterval = 15;
const kHealthMonitoringPresetIntervals = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60];

int clampHealthMonitoringInterval(
  int minutes, {
  int min = kHealthMonitoringMinInterval,
}) {
  return minutes.clamp(min, kHealthMonitoringMaxInterval);
}

/// App-side periodic ring sync interval (minutes).
const kPeriodicSyncMinIntervalMinutes = 5;
const kPeriodicSyncMaxIntervalMinutes = 60;
const kPeriodicSyncDefaultIntervalMinutes = 20;
const kPeriodicSyncPresetIntervals = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60];

int clampPeriodicSyncIntervalMinutes(int minutes) {
  return minutes.clamp(kPeriodicSyncMinIntervalMinutes, kPeriodicSyncMaxIntervalMinutes);
}

/// Ring name constraints.
const kRingNameMaxLength = 20;
const kRingNameAllowedPattern = r"^[\p{L}0-9 _'-]+$";
const kRingNameDisallowedCharsPattern = r"[^\p{L}0-9 _'-]";

class HealthMonitoringSettings {
  const HealthMonitoringSettings({
    required this.enabled,
    required this.intervalMinutes,
    required this.ringAcknowledged,
    this.lastMessage,
  });

  final bool enabled;
  final int intervalMinutes;
  final bool ringAcknowledged;
  final String? lastMessage;

  String get summaryLabel {
    if (!enabled) return 'Off';
    return '${intervalMinutes}m';
  }

  HealthMonitoringSettings copyWith({
    bool? enabled,
    int? intervalMinutes,
    bool? ringAcknowledged,
    String? lastMessage,
  }) {
    return HealthMonitoringSettings(
      enabled: enabled ?? this.enabled,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      ringAcknowledged: ringAcknowledged ?? this.ringAcknowledged,
      lastMessage: lastMessage ?? this.lastMessage,
    );
  }
}

class HealthMonitoringApplyResult {
  const HealthMonitoringApplyResult({
    required this.successful,
    required this.message,
    required this.settings,
  });

  final bool successful;
  final String message;
  final HealthMonitoringSettings settings;
}

class EcgSessionSnapshot {
  const EcgSessionSnapshot({
    required this.startedAt,
    required this.endedAt,
    required this.capturedAt,
    required this.preStartRemainingSeconds,
    required this.waitingForContact,
    required this.rawSamples,
    required this.filteredSamples,
    required this.rr,
    required this.hrv,
    required this.heartRate,
    required this.bloodPressure,
    required this.contactAttached,
    required this.endReason,
    required this.failureReason,
    required this.successful,
  });

  static const recommendedDuration = Duration(seconds: 60);
  static const preparationDuration = Duration(seconds: 5);

  factory EcgSessionSnapshot.empty() {
    final now = DateTime.now();
    return EcgSessionSnapshot(
      startedAt: null,
      endedAt: null,
      capturedAt: now,
      preStartRemainingSeconds: null,
      waitingForContact: false,
      rawSamples: const [],
      filteredSamples: const [],
      rr: null,
      hrv: null,
      heartRate: null,
      bloodPressure: null,
      contactAttached: null,
      endReason: null,
      failureReason: null,
      successful: false,
    );
  }

  final DateTime? startedAt;
  final DateTime? endedAt;
  final DateTime capturedAt;
  final int? preStartRemainingSeconds;
  final bool waitingForContact;
  final List<double> rawSamples;
  final List<double> filteredSamples;
  final int? rr;
  final int? hrv;
  final int? heartRate;
  final String? bloodPressure;
  final bool? contactAttached;
  final String? endReason;
  final String? failureReason;
  final bool successful;

  bool get hasSession =>
      isPreparing ||
      waitingForContact ||
      startedAt != null ||
      endedAt != null ||
      failureReason != null;

  bool get isPreparing => preStartRemainingSeconds != null;

  bool get isActive =>
      isPreparing || waitingForContact || startedAt != null && endedAt == null;

  bool get isRecording => startedAt != null && endedAt == null;

  bool get canReadResult => successful && failureReason == null;

  List<double> get displaySamples =>
      filteredSamples.isNotEmpty ? filteredSamples : rawSamples;

  int get sampleCount => rawSamples.length > filteredSamples.length
      ? rawSamples.length
      : filteredSamples.length;

  Duration get elapsed {
    final start = startedAt;
    if (start == null) return Duration.zero;
    final end = endedAt ?? capturedAt;
    final value = end.difference(start);
    return value.isNegative ? Duration.zero : value;
  }

  Duration get remaining {
    if (!isRecording) return Duration.zero;
    final value = recommendedDuration - elapsed;
    return value.isNegative ? Duration.zero : value;
  }

  double get progress {
    final preStart = preStartRemainingSeconds;
    if (preStart != null) {
      final completed =
          preparationDuration.inSeconds - preStart.clamp(0, 999).toInt();
      return (completed / preparationDuration.inSeconds)
          .clamp(0.0, 1.0)
          .toDouble();
    }
    if (waitingForContact) return 0;
    final ratio = elapsed.inMilliseconds / recommendedDuration.inMilliseconds;
    return ratio.clamp(0.0, 1.0).toDouble();
  }

  String get contactLabel {
    final attached = contactAttached;
    if (attached == null) return 'Contact unknown';
    return attached ? 'Contact good' : 'Contact lost';
  }

  String get stateLabel {
    final preStart = preStartRemainingSeconds;
    if (preStart != null) return 'Starting in ${preStart}s';
    if (waitingForContact) return 'Waiting for contact';
    if (isRecording) return 'Recording';
    if (successful) return 'Completed';
    if (failureReason != null) return 'Try again';
    return 'Ready';
  }
}

class ParsedEcgResult {
  const ParsedEcgResult({
    required this.heartRate,
    required this.qrsType,
    required this.afFlag,
    required this.hrv,
    required this.heavyLoad,
    required this.pressure,
    required this.body,
    required this.sympatheticActivityIndex,
    required this.respiratoryRate,
    required this.interpretation,
  });

  factory ParsedEcgResult.fromDynamic(
    dynamic source, {
    int? liveHeartRate,
    int? liveHrv,
  }) {
    final heartRate =
        _positiveInt(liveHeartRate) ??
        _positiveInt(readInt(source, const ['hearRate', 'heartRate']));
    final hrv =
        _positiveDouble(liveHrv?.toDouble()) ??
        _positiveDouble(readDouble(source, const ['hrv', 'hrvNorm']));
    final qrsType = readInt(source, const ['qrsType']) ?? 0;
    final afFlag = readBool(source, const ['afFlag', 'afflag']) ?? false;

    return ParsedEcgResult(
      heartRate: heartRate,
      qrsType: qrsType,
      afFlag: afFlag,
      hrv: hrv,
      heavyLoad: _positiveDouble(readDouble(source, const ['heavyLoad'])),
      pressure: _positiveDouble(readDouble(source, const ['pressure'])),
      body: _positiveDouble(readDouble(source, const ['body'])),
      sympatheticActivityIndex: _positiveDouble(
        readDouble(source, const ['sympatheticActivityIndex']),
      ),
      respiratoryRate: _positiveInt(
        readInt(source, const ['respiratoryRate', 'respirationRate']),
      ),
      interpretation: ecgInterpretation(
        afFlag: afFlag,
        qrsType: qrsType,
        heartRate: heartRate,
        hrv: hrv,
      ),
    );
  }

  final int? heartRate;
  final int qrsType;
  final bool afFlag;
  final double? hrv;
  final double? heavyLoad;
  final double? pressure;
  final double? body;
  final double? sympatheticActivityIndex;
  final int? respiratoryRate;
  final String interpretation;

  /// A clean, classifiable rhythm diagnosis (used to decide whether to keep
  /// polling for a better read — NOT whether to show anything).
  bool get isMeasurementSuccessful => qrsType != 0 && qrsType != 14;

  /// The AI produced a rhythm classification (any code except "not-QRS").
  bool get hasDiagnosis => qrsType != 0;

  /// The AI judged the trace too noisy to classify.
  bool get isNoisy => qrsType == 14;

  /// Human label for the QRS/rhythm code (see ECGCodes.h).
  String get qrsLabel => qrsTypeLabel(qrsType);

  /// One-line plain-language description of the QRS/rhythm code.
  String get qrsDescription => qrsTypeDescription(qrsType);

  String get summaryText {
    final rate = heartRate == null ? '-' : '$heartRate bpm';
    final hrvText = hrv == null ? '-' : '${hrv!.toStringAsFixed(0)} ms';
    return '$interpretation - HR $rate - HRV $hrvText';
  }
}

int? _positiveInt(int? value) {
  if (value == null || value <= 0) return null;
  return value;
}

double? _positiveDouble(double? value) {
  if (value == null || value <= 0) return null;
  return value;
}

String ecgInterpretation({
  required bool afFlag,
  required int qrsType,
  required int? heartRate,
  required double? hrv,
}) {
  if (afFlag) return 'Atrial fibrillation flag';

  switch (qrsType) {
    case 0:
      return 'No rhythm classification';
    case 14:
      return 'Signal too noisy to classify';
    case 1:
      if (heartRate != null && heartRate <= 50) {
        return 'Suspected bradycardia';
      }
      if (heartRate != null && heartRate >= 120) {
        return 'Suspected tachycardia';
      }
      if (hrv != null && hrv >= 125) {
        return 'Suspected sinus arrhythmia';
      }
      return 'Normal sinus rhythm';
    default:
      return qrsTypeLabel(qrsType);
  }
}

/// Human-readable name for an MIT-BIH QRS/rhythm annotation code (ECGCodes.h).
String qrsTypeLabel(int qrsType) {
  switch (qrsType) {
    case 0:
      return 'No rhythm classification';
    case 1:
      return 'Normal beat';
    case 2:
      return 'Left bundle branch block';
    case 3:
      return 'Right bundle branch block';
    case 4:
      return 'Aberrated atrial premature beat';
    case 5:
      return 'Ventricular premature beat';
    case 6:
      return 'Fusion beat';
    case 7:
      return 'Nodal (junctional) premature beat';
    case 8:
      return 'Atrial premature beat';
    case 9:
      return 'Supraventricular premature beat';
    case 10:
      return 'Ventricular escape beat';
    case 11:
      return 'Nodal (junctional) escape beat';
    case 12:
      return 'Paced beat';
    case 13:
      return 'Unclassifiable beat';
    case 14:
      return 'Noisy signal';
    case 32:
      return 'Ventricular flutter/fibrillation onset';
    case 34:
      return 'Atrial escape beat';
    case 35:
      return 'Supraventricular escape beat';
    case 41:
      return 'R-on-T premature ventricular beat';
    default:
      return 'QRS type $qrsType';
  }
}

/// One-line, non-alarming explanation of a QRS/rhythm code.
String qrsTypeDescription(int qrsType) {
  switch (qrsType) {
    case 0:
      return 'The algorithm could not settle on a rhythm type for this trace.';
    case 1:
      return 'Beats look regular and normally conducted.';
    case 2:
      return 'A conduction delay in the heart’s left pathway.';
    case 3:
      return 'A conduction delay in the heart’s right pathway.';
    case 4:
      return 'An early beat from the upper chambers with unusual conduction.';
    case 5:
      return 'An early beat originating from the lower chambers.';
    case 6:
      return 'A beat blending normal and ventricular activity.';
    case 7:
      return 'An early beat from the AV junction.';
    case 8:
      return 'An early beat from the upper chambers.';
    case 9:
      return 'An early beat from above the ventricles.';
    case 10:
      return 'A backup beat from the lower chambers.';
    case 11:
      return 'A backup beat from the AV junction.';
    case 12:
      return 'A beat triggered by a pacemaker.';
    case 13:
      return 'A beat the algorithm could not categorise.';
    case 14:
      return 'The trace was too noisy for a reliable rhythm read — samples saved for review.';
    case 32:
      return 'Possible ventricular flutter/fibrillation — seek medical attention if unwell.';
    case 34:
      return 'A backup beat from the upper chambers.';
    case 35:
      return 'A backup beat from above the ventricles.';
    case 41:
      return 'An early ventricular beat landing on the previous T-wave.';
    default:
      return 'Rhythm annotation code $qrsType from the on-device algorithm.';
  }
}

class DeviceBasicSnapshot {
  const DeviceBasicSnapshot({
    required this.deviceId,
    required this.deviceType,
    required this.batteryStatus,
    required this.batteryPower,
    required this.firmwareVersion,
  });

  final String deviceId;
  final String deviceType;
  final String batteryStatus;
  final int? batteryPower;
  final String firmwareVersion;

  factory DeviceBasicSnapshot.fromDynamic(dynamic source) {
    return DeviceBasicSnapshot(
      deviceId:
          readAny(source, const ['deviceID', 'deviceId', 'id'])?.toString() ??
          '-',
      deviceType:
          readAny(source, const ['deviceType'])?.toString().split('.').last ??
          '-',
      batteryStatus: normalizedBatteryStatus(
        readAny(source, const ['batteryStatus']),
      ),
      batteryPower: readInt(source, const ['batteryPower', 'power', 'battery']),
      firmwareVersion:
          readAny(source, const ['firmwareVersion'])?.toString() ??
          _firmwareFromParts(source),
    );
  }

  String toLogString() {
    return 'deviceId=$deviceId type=$deviceType battery=$batteryPower status=$batteryStatus firmware=$firmwareVersion';
  }
}

String _firmwareFromParts(dynamic source) {
  final major = readInt(source, const ['firmwareMajorVersion']);
  final sub = readInt(source, const ['firmwareSubVersion']);
  if (major == null || sub == null) return '-';
  return '$major.$sub';
}

/// The ring models Vyana ships, upper case. Bug 49: the screen title is
/// built from this rather than from whatever the SDK puts in `deviceType` —
/// which on this SDK is the device category "Ring", not a model.
final Set<String> kRingModels = {
  for (final kind in RingKind.values) kind.modelName,
};

class SavedPranaRing {
  const SavedPranaRing({
    required this.name,
    required this.address,
    required this.macAddress,
    required this.deviceIdentifier,
    required this.deviceId,
    required this.deviceType,
    required this.rssi,
    required this.batteryPower,
    required this.batteryStatus,
    required this.firmwareVersion,
    required this.lastSeenAt,
    required this.lastConnectedAt,
    this.kind = RingKind.prana,
    this.tracksBody,
    this.takesReadings,
    this.hasMic,
  });

  /// Which ring this is. One saved before v1.2.0 has no kind and is a PRANA.
  final RingKind kind;

  /// What the ring last said about [DeviceFeatureSnapshot.tracksBody]. Null
  /// until it has said.
  final bool? tracksBody;

  /// The same for [DeviceFeatureSnapshot.takesReadings].
  final bool? takesReadings;

  /// Whether the ring last said it has a mic to use. Null until it has said.
  final bool? hasMic;
  final String? name;
  final String? address;
  final String? macAddress;
  final String? deviceIdentifier;
  final String? deviceId;
  final String? deviceType;
  final int? rssi;
  final int? batteryPower;
  final String? batteryStatus;
  final String? firmwareVersion;
  final DateTime? lastSeenAt;
  final DateTime? lastConnectedAt;

  String get displayName => _cleanText(name) ?? kind.ringName;

  /// The ring's model, for the screen title (bug 26). From the kind, never
  /// from `deviceType`: bug 49, this SDK reports the category "Ring" there,
  /// and the title became "Ring ring".
  String get modelName => kind.modelName;

  /// What tells this ring from another one.
  RingIdentity get identity => RingIdentity(
        kind: kind,
        mac: macAddress,
        handle: deviceIdentifier ?? address ?? macAddress,
      );

  /// The raw `deviceType` the SDK reported, for Diagnostics (bug 49 (3)) —
  /// so the next model's value is known before it ships.
  String? get rawDeviceType => _cleanText(deviceType);

  String get displayAddress =>
      _cleanText(address) ??
      _cleanText(macAddress) ??
      _cleanText(deviceIdentifier) ??
      _cleanText(deviceId) ??
      'Unknown address';

  /// A stable key for *this* ring across pairings — the MAC first, since the
  /// scanner's `address` is a per-session handle on iOS. Null when the SDK
  /// gave us nothing durable, in which case callers must not assume two
  /// pairings are the same ring.
  ///
  /// Setup is remembered against this, not against the phone: re-pairing the
  /// ring you already named should not walk you through naming it again,
  /// while a *different* ring must still get its own setup.
  String? get identityKey {
    final raw = _cleanText(macAddress) ??
        _cleanText(deviceId) ??
        _cleanText(deviceIdentifier) ??
        _cleanText(address);
    if (raw == null) return null;
    final clean = raw.toUpperCase().replaceAll(RegExp('[^0-9A-Z]'), '');
    return clean.isEmpty ? null : clean;
  }

  factory SavedPranaRing.fromDevice(
    dynamic device, {
    DeviceBasicSnapshot? basicInfo,
    RingVitals? vitals,
    SavedPranaRing? previous,
    RingKind? kind,
    bool? tracksBody,
    bool? takesReadings,
    bool? hasMic,
  }) {
    final now = DateTime.now();
    final address = _knownDeviceAddress(device);
    final macAddress = _cleanText(
      readAny(device, const ['mac', 'macAddress', 'address']),
    );
    final deviceIdentifier = _cleanText(
      readAny(device, const ['deviceIdentifier', 'id']),
    );
    final deviceId = _cleanText(
      basicInfo?.deviceId == '-' ? null : basicInfo?.deviceId,
    );
    final rssi = deviceRssi(device);
    final batteryStatus = deviceBatteryStatus(device, basicInfo);
    final firmware = deviceFirmware(device, basicInfo);
    final ringKind =
        kind ?? ringKindOf(device) ?? previous?.kind ?? RingKind.prana;
    final name = _cleanText(deviceName(device));

    return SavedPranaRing(
      kind: ringKind,
      tracksBody: tracksBody ?? previous?.tracksBody,
      takesReadings: takesReadings ?? previous?.takesReadings,
      hasMic: hasMic ?? previous?.hasMic,
      // A name kept in the app is only ever changed there.
      name: ringKind.storesName
          ? name ?? previous?.name
          : _cleanText(previous?.name) ?? name,
      address: address ?? previous?.address,
      macAddress: macAddress ?? previous?.macAddress,
      deviceIdentifier: deviceIdentifier ?? previous?.deviceIdentifier,
      deviceId: deviceId ?? previous?.deviceId,
      deviceType: _cleanText(basicInfo?.deviceType) ?? previous?.deviceType,
      // Only a real reading replaces the last one. The SDK reports 0 for a
      // ring that is already connected, and taking that at face value threw
      // away the genuine reading taken moments earlier at scan time — so the
      // ring panel showed "—" for a ring whose signal we had actually
      // measured. There is no live RSSI read on a connected device in the
      // pinned SDK, so the scan-time value is the only one there is.
      rssi: usableRssi(rssi) ?? previous?.rssi,
      batteryPower:
          deviceBatteryLevel(device, basicInfo, vitals) ??
          previous?.batteryPower,
      batteryStatus: batteryStatus == '-'
          ? previous?.batteryStatus
          : batteryStatus,
      firmwareVersion: firmware == '-' ? previous?.firmwareVersion : firmware,
      lastSeenAt: now,
      lastConnectedAt: now,
    );
  }

  factory SavedPranaRing.fromJson(Map<String, dynamic> json) {
    return SavedPranaRing(
      kind: RingKind.fromId(json['kind']),
      tracksBody: json['tracksBody'] as bool?,
      takesReadings: json['takesReadings'] as bool?,
      hasMic: json['hasMic'] as bool?,
      name: _cleanText(json['name']),
      address: _cleanText(json['address']),
      macAddress: _cleanText(json['macAddress']),
      deviceIdentifier: _cleanText(json['deviceIdentifier']),
      deviceId: _cleanText(json['deviceId']),
      deviceType: _cleanText(json['deviceType']),
      rssi: _jsonInt(json['rssi']),
      batteryPower: _jsonInt(json['batteryPower']),
      batteryStatus: _cleanText(json['batteryStatus']),
      firmwareVersion: _cleanText(json['firmwareVersion']),
      lastSeenAt: _dateFromJson(json['lastSeenAt']),
      lastConnectedAt: _dateFromJson(json['lastConnectedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'kind': kind.id,
      if (tracksBody != null) 'tracksBody': tracksBody,
      if (takesReadings != null) 'takesReadings': takesReadings,
      if (hasMic != null) 'hasMic': hasMic,
      'name': name,
      'address': address,
      'macAddress': macAddress,
      'deviceIdentifier': deviceIdentifier,
      'deviceId': deviceId,
      'deviceType': deviceType,
      'rssi': rssi,
      'batteryPower': batteryPower,
      'batteryStatus': batteryStatus,
      'firmwareVersion': firmwareVersion,
      'lastSeenAt': lastSeenAt?.toIso8601String(),
      'lastConnectedAt': lastConnectedAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toDeviceMap() {
    return {
      'kind': kind.id,
      if (name != null) 'name': name,
      if (macAddress != null) 'macAddress': macAddress,
      if (address != null) 'address': address,
      if (deviceIdentifier != null) 'deviceIdentifier': deviceIdentifier,
      if (deviceId != null) 'deviceId': deviceId,
      if (rssi != null) 'rssiValue': rssi,
      if (batteryPower != null) 'batteryPower': batteryPower,
      if (batteryStatus != null) 'batteryStatus': batteryStatus,
      if (firmwareVersion != null) 'firmwareVersion': firmwareVersion,
    };
  }

  /// What the ring SDK needs to find this ring again.
  SavedRing toSdkRing() => SavedRing.fromJson(toJson());

  SavedPranaRing copyWith({
    String? name,
    String? address,
    String? macAddress,
    String? deviceIdentifier,
    String? deviceId,
    String? deviceType,
    int? rssi,
    int? batteryPower,
    String? batteryStatus,
    String? firmwareVersion,
    DateTime? lastSeenAt,
    DateTime? lastConnectedAt,
  }) {
    return SavedPranaRing(
      kind: kind,
      tracksBody: tracksBody,
      takesReadings: takesReadings,
      hasMic: hasMic,
      name: name ?? this.name,
      address: address ?? this.address,
      macAddress: macAddress ?? this.macAddress,
      deviceIdentifier: deviceIdentifier ?? this.deviceIdentifier,
      deviceId: deviceId ?? this.deviceId,
      deviceType: deviceType ?? this.deviceType,
      rssi: rssi ?? this.rssi,
      batteryPower: batteryPower ?? this.batteryPower,
      batteryStatus: batteryStatus ?? this.batteryStatus,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
    );
  }

  bool matches(dynamic device) {
    final saved = _identitySet([
      address,
      macAddress,
      deviceIdentifier,
      deviceId,
    ]);
    if (saved.isEmpty) return false;

    final candidate = _identitySet([
      _knownDeviceAddress(device),
      readAny(device, const ['mac', 'macAddress', 'address']),
      readAny(device, const ['deviceIdentifier', 'id', 'deviceId']),
    ]);
    return candidate.any(saved.contains);
  }

  dynamic matchingDevice(List<dynamic> devices) {
    for (final device in devices) {
      if (matches(device)) return device;
    }
    return null;
  }
}

class PranaRingStore {
  static const _key = kPairedRingKey;

  static Future<SavedPranaRing?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString(_key);
    if (encoded == null || encoded.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map) return null;
      return SavedPranaRing.fromJson(Map<String, dynamic>.from(decoded));
    } on Object {
      return null;
    }
  }

  static Future<void> save(SavedPranaRing ring) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(ring.toJson()));
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

String? _knownDeviceAddress(dynamic device) {
  final address = _cleanText(_deviceIdentity(device));
  return address == 'Unknown address' ? null : address;
}

Set<String> _identitySet(Iterable<dynamic> values) {
  return values
      .map(_cleanText)
      .whereType<String>()
      .map((value) => value.toLowerCase())
      .toSet();
}

String? _cleanText(dynamic value) {
  final text = value?.toString().trim();
  if (text == null ||
      text.isEmpty ||
      text == '-' ||
      text == '0' ||
      text == 'Unknown address') {
    return null;
  }
  return text;
}

int? _jsonInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _dateFromJson(dynamic value) {
  final text = value?.toString();
  return text == null || text.isEmpty ? null : DateTime.tryParse(text);
}

class DeviceFeatureSnapshot {
  const DeviceFeatureSnapshot(this.items, this.flags);

  final List<FeatureItem> items;
  final Map<String, bool> flags;

  factory DeviceFeatureSnapshot.fromDynamic(dynamic source) {
    const candidates = [
      ['Heart rate', 'isSupportHeartRate'],
      ['Start heart rate', 'isSupportStartHeartRateMeasurement'],
      ['Blood oxygen', 'isSupportBloodOxygen'],
      ['Start blood oxygen', 'isSupportStartBloodOxygenMeasurement'],
      ['Blood pressure', 'isSupportBloodPressure'],
      ['Start blood pressure', 'isSupportStartBloodPressureMeasurement'],
      ['Sleep', 'isSupportSleep'],
      ['Step', 'isSupportStep'],
      ['Temperature', 'isSupportTemperature'],
      ['Start temperature', 'isSupportStartBodyTemperatureMeasurement'],
      ['Respiration rate', 'isSupportRespirationRate'],
      ['Start respiration rate', 'isSupportStartRespirationRateMeasurement'],
      ['HRV', 'isSupportHRV'],
      ['Start HRV', 'isSupportStartHRVMeasurement'],
      ['Pressure', 'isSupportPressure'],
      ['Start pressure', 'isSupportStartPressureMeasurement'],
      ['Blood glucose', 'isSupportBloodGlucose'],
      ['Start blood glucose', 'isSupportStartBloodGlucoseMeasurement'],
      ['Uric acid', 'isSupportUricAcid'],
      ['Blood ketone', 'isSupportBloodKetone'],
      ['Blood fat', 'isSupportBloodFat'],
      ['Sport history', 'isSupportSport'],
      ['Real-time upload', 'isSupportRealTimeDataUpload'],
      ['OTA', 'isSupportOta'],
      ['Find device', 'isSupportFindDevice'],
      ['Anti-lost', 'isSupportAntiLostReminder'],
      ['Health alarms', 'isSupportHeartRateAlarm'],
      ['VO2 max', 'isSupportVo2max'],
      ['Real-time ECG', 'isSupportRealTimeECG'],
      ['Historical ECG', 'isSupportHistoricalECG'],
      ['ECG diagnosis', 'isSupportECGDiagnosis'],
      ['Factory reset', 'isSupportFactorySettings'],
    ];
    final flags = <String, bool>{
      for (final item in candidates)
        item[1]: readBool(source, [item[1]]) ?? false,
    };

    return DeviceFeatureSnapshot(
      candidates
          .map((item) => FeatureItem(item[0], item[1], flags[item[1]] ?? false))
          .toList(),
      flags,
    );
  }

  Iterable<FeatureItem> get supported => items.where((item) => item.supported);

  bool supports(String key) => flags[key] ?? false;

  bool supportsAny(Iterable<String> keys) => keys.any(supports);

  /// Whether the ring follows the body through the day and night: HRV or
  /// sleep. Readiness and every pattern are built on these. A ring's own
  /// stress figure is not enough for them.
  bool get tracksBody =>
      supportsAny(const ['isSupportHRV', 'isSupportSleep']);

  bool get countsSteps => supports('isSupportStep');

  /// Whether the ring measures anything, if only when it is asked.
  bool get takesReadings =>
      tracksBody ||
      supportsAny(const [
        'isSupportHeartRate',
        'isSupportBloodOxygen',
        'isSupportTemperature',
      ]);

  String toLogString() {
    final supportedKeys = flags.entries
        .where((entry) => entry.value)
        .map((entry) => entry.key)
        .join(',');
    final unsupportedKeys = flags.entries
        .where((entry) => !entry.value)
        .map((entry) => entry.key)
        .join(',');
    return 'supported=[$supportedKeys] unsupported=[$unsupportedKeys]';
  }
}

class FeatureItem {
  const FeatureItem(this.label, this.key, this.supported);

  final String label;
  final String key;
  final bool supported;
}

/// Item 122: [RingHistory.sleepNights], kept per history instance. Keyed
/// on the slept-on answers too, since those change the nights.
final Expando<
        ({Map<DateTime, DateTime> extensions, List<SleepDaySummary> nights})>
    _sleepNightsCache = Expando('sleepNights');

class RingHistory {
  const RingHistory({
    required this.steps,
    required this.sleep,
    required this.heartRate,
    required this.bloodPressure,
    required this.combined,
    required this.invasive,
    required this.sport,
  });

  /// Item 92: the nights, with every minute accounted for.
  ///
  /// Every screen reads this rather than calling sleepDaySummaries itself.
  /// There were 28 call sites, each passing `history.sleep` and none of
  /// them the heart rate needed to tell a gap the ring slept through from a
  /// gap where it was on its charger — so one of them disagreeing was a
  /// matter of time. One entry point, one answer.
  ///
  /// Item 122: computed once per history (and per set of slept-on answers)
  /// rather than on every read. It scanned every record each time, and
  /// Home and Sleep read it many times a frame with months of data.
  List<SleepDaySummary> get sleepNights {
    final cached = _sleepNightsCache[this];
    if (cached != null && identical(cached.extensions, sleepNightExtensions)) {
      return cached.nights;
    }
    final nights = sleepDaySummaries(
      sleep,
      measuring: (from, to) => ringMeasuredBetween(this, from, to),
    );
    _sleepNightsCache[this] =
        (extensions: sleepNightExtensions, nights: nights);
    return nights;
  }

  final List<dynamic> steps;
  final List<dynamic> sleep;
  final List<dynamic> heartRate;
  final List<dynamic> bloodPressure;
  final List<dynamic> combined;
  final List<dynamic> invasive;
  final List<dynamic> sport;

  /// Same history with only the records [keep] accepts.
  RingHistory where(bool Function(dynamic record) keep) => RingHistory(
        steps: steps.where(keep).toList(),
        sleep: sleep.where(keep).toList(),
        heartRate: heartRate.where(keep).toList(),
        bloodPressure: bloodPressure.where(keep).toList(),
        combined: combined.where(keep).toList(),
        invasive: invasive.where(keep).toList(),
        sport: sport.where(keep).toList(),
      );

  /// Same history with [sleep] swapped in — used after an overnight sync
  /// that deliberately did not ask the ring for sleep (bug 19).
  RingHistory withSleep(List<dynamic> sleep) => RingHistory(
        steps: steps,
        sleep: sleep,
        heartRate: heartRate,
        bloodPressure: bloodPressure,
        combined: combined,
        invasive: invasive,
        sport: sport,
      );

  factory RingHistory.empty() => const RingHistory(
    steps: [],
    sleep: [],
    heartRate: [],
    bloodPressure: [],
    combined: [],
    invasive: [],
    sport: [],
  );

  /// Physically cleans the history so garbage never persists: drops whole
  /// no-contact records (all-zero vitals), and scrubs implausible individual
  /// fields (e.g. a bogus HRV of 179 in an otherwise-good record) out of the
  /// records that remain.
  RingHistory sanitized() => RingHistory(
        steps: steps,
        sleep: sleep,
        heartRate: heartRate.map(scrubRecordFields).toList(),
        bloodPressure: bloodPressure,
        combined: combined
            .where((r) => !isNoContactRecord(r))
            .map(scrubRecordFields)
            .toList(),
        invasive: invasive.map(scrubRecordFields).toList(),
        sport: sport,
      );

  int get totalRecords =>
      steps.length +
      sleep.length +
      heartRate.length +
      bloodPressure.length +
      combined.length +
      invasive.length +
      sport.length;

  Map<String, int> get counts => {
    'steps': steps.length,
    'sleep': sleep.length,
    'heartRate': heartRate.length,
    'bloodPressure': bloodPressure.length,
    'combined': combined.length,
    'invasive': invasive.length,
    'sport': sport.length,
  };
}

/// One calendar day of ring step intervals rolled up for charts and streaks.
class StepDaySummary {
  const StepDaySummary({
    required this.day,
    required this.steps,
    required this.distanceMeters,
    required this.calories,
    required this.intervalCount,
  });

  final DateTime day;
  final int steps;
  final int distanceMeters;
  final int calories;
  final int intervalCount;
}

const kStepStreakGoal = 5000;

DateTime localDayFromEpochSeconds(int seconds) {
  final local = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal();
  return DateTime(local.year, local.month, local.day);
}

List<StepDaySummary> stepDaySummaries(List<dynamic> stepRecords) {
  final grouped = <DateTime, List<int>>{};
  final distances = <DateTime, int>{};
  final calories = <DateTime, int>{};
  final intervals = <DateTime, int>{};

  for (final record in stepRecords) {
    final ts = timestampOf(record);
    if (ts == null) continue;
    final day = localDayFromEpochSeconds(ts);
    grouped.putIfAbsent(day, () => []).add(readInt(record, const ['step', 'steps']) ?? 0);
    distances[day] = (distances[day] ?? 0) + (readInt(record, const ['distance']) ?? 0);
    calories[day] = (calories[day] ?? 0) + (readInt(record, const ['calories']) ?? 0);
    intervals[day] = (intervals[day] ?? 0) + 1;
  }

  return grouped.entries
      .map(
        (entry) => StepDaySummary(
          day: entry.key,
          steps: entry.value.fold<int>(0, (sum, value) => sum + value),
          distanceMeters: distances[entry.key] ?? 0,
          calories: calories[entry.key] ?? 0,
          intervalCount: intervals[entry.key] ?? entry.value.length,
        ),
      )
      .toList()
    ..sort((a, b) => b.day.compareTo(a.day));
}

StepDaySummary? stepDayForDate(List<dynamic> stepRecords, DateTime day) {
  final target = DateTime(day.year, day.month, day.day);
  for (final summary in stepDaySummaries(stepRecords)) {
    if (summary.day == target) return summary;
  }
  return null;
}

int computeStepStreak(List<StepDaySummary> days, {int goal = kStepStreakGoal}) {
  if (days.isEmpty) return 0;
  final byDay = {for (final day in days) day.day: day};
  var streak = 0;
  var cursor = DateTime.now();
  final today = DateTime(cursor.year, cursor.month, cursor.day);
  cursor = today;

  // Allow streak to start yesterday if today is still early / below goal.
  final todaySummary = byDay[today];
  if (todaySummary == null || todaySummary.steps < goal) {
    cursor = today.subtract(const Duration(days: 1));
  }

  while (true) {
    final summary = byDay[cursor];
    if (summary == null || summary.steps < goal) break;
    streak++;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return streak;
}

class VitalHistoryPoint {
  const VitalHistoryPoint({
    required this.time,
    required this.value,
    required this.label,
  });

  final DateTime time;
  final double value;
  final String label;
}

/// Metric keys used by the home grid and detail screens.
enum VitalsMetricKind {
  steps,
  heartRate,
  hrv,
  spo2,
  sleep,
  calories,
  distance,
  bloodPressure,
  temperature,
  glucose,
  uricAcid,
  cholesterol,
  stress,
}

List<VitalHistoryPoint> vitalHistoryPoints(
  RingHistory history,
  VitalsMetricKind kind,
) {
  switch (kind) {
    case VitalsMetricKind.steps:
      return stepDaySummaries(history.steps)
          .reversed
          .map(
            (day) => VitalHistoryPoint(
              time: day.day,
              value: day.steps.toDouble(),
              label: '${day.steps} steps',
            ),
          )
          .toList();
    case VitalsMetricKind.heartRate:
      return _pointsFromHistoryRecords(
        history.heartRate,
        const ['heartRate'],
        'bpm',
        filter: validHeartRateValue,
      );
    case VitalsMetricKind.hrv:
      return _pointsFromHistoryRecords(
        history.combined,
        const ['hrv'],
        'ms',
        filter: validHrvValue,
      );
    case VitalsMetricKind.spo2:
      return _pointsFromHistoryRecords(
        history.combined,
        const ['bloodOxygen'],
        '%',
        filter: validSpo2Value,
      );
    case VitalsMetricKind.calories:
      return stepDaySummaries(history.steps)
          .reversed
          .map(
            (day) => VitalHistoryPoint(
              time: day.day,
              value: day.calories.toDouble(),
              label: '${day.calories} cal',
            ),
          )
          .toList();
    case VitalsMetricKind.distance:
      return stepDaySummaries(history.steps)
          .reversed
          .map(
            (day) => VitalHistoryPoint(
              time: day.day,
              value: day.distanceMeters.toDouble(),
              label: formatDistanceMeters(day.distanceMeters),
            ),
          )
          .toList();
    case VitalsMetricKind.bloodPressure:
      return history.bloodPressure
          .map((record) {
            final ts = timestampOf(record);
            final text = plausibleBloodPressure(pressureText(record));
            if (ts == null || text == null) return null;
            final systolic = int.tryParse(text.split('/').first);
            if (systolic == null) return null;
            return VitalHistoryPoint(
              time: DateTime.fromMillisecondsSinceEpoch(ts * 1000),
              value: systolic.toDouble(),
              label: '$text mmHg',
            );
          })
          .whereType<VitalHistoryPoint>()
          .toList();
    case VitalsMetricKind.temperature:
      return _pointsFromHistoryRecords(
        history.combined,
        const ['temperature'],
        'C',
        filter: validTemperature,
      );
    case VitalsMetricKind.glucose:
      return [
        ..._pointsFromHistoryRecords(
          history.combined,
          const ['bloodGlucose'],
          'mmol/L',
          filter: validGlucoseValue,
        ),
        ..._pointsFromHistoryRecords(
          history.invasive,
          const ['bloodGlucose'],
          'mmol/L',
          filter: validGlucoseValue,
        ),
      ]..sort((a, b) => a.time.compareTo(b.time));
    case VitalsMetricKind.uricAcid:
      return _pointsFromHistoryRecords(
        history.invasive,
        const ['uricAcid'],
        'µmol/L',
        filter: validUricAcidValue,
      );
    case VitalsMetricKind.cholesterol:
      return _pointsFromHistoryRecords(
        history.invasive,
        const ['totalCholesterol'],
        'mmol/L',
        filter: validCholesterolValue,
      );
    case VitalsMetricKind.stress:
      // 0 = calm … 100 = stressed.
      return [
        for (final record in history.combined)
          if ((timestampOf(record), stressOfRecord(record))
              case (final int at, final double stress) when at > 0)
            VitalHistoryPoint(
              time: DateTime.fromMillisecondsSinceEpoch(at * 1000),
              value: stress,
              label: stressZoneLabel(stressZoneForLevel(stress / 100)),
            ),
      ]..sort((a, b) => a.time.compareTo(b.time));
    case VitalsMetricKind.sleep:
      return history.sleepNights
          .reversed
          .map(
            (day) => VitalHistoryPoint(
              time: day.day,
              value: day.score.toDouble(),
              label: '${day.score} score',
            ),
          )
          .toList();
  }
}

List<VitalHistoryPoint> _pointsFromHistoryRecords(
  List<dynamic> records,
  List<String> valueFields,
  String unit, {
  double? Function(double?)? filter,
}) {
  final points = <VitalHistoryPoint>[];
  for (final record in records) {
    final timestamp = timestampOf(record);
    final rawValue = readDouble(record, valueFields);
    final value = filter == null ? rawValue : filter(rawValue);
    if (timestamp == null || timestamp <= 0 || value == null || value == 0) {
      continue;
    }
    // Item 144 (3b): "92 bpm", never "92.0 bpm".
    final text = value % 1 == 0 ? '${value.toInt()}' : '$value';
    points.add(
      VitalHistoryPoint(
        time: DateTime.fromMillisecondsSinceEpoch(timestamp * 1000),
        value: value,
        label: unit.isEmpty ? text : '$text $unit',
      ),
    );
  }
  points.sort((a, b) => a.time.compareTo(b.time));
  return points;
}

String formatDistanceMeters(int meters) {
  if (meters >= 1000) {
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }
  return '$meters m';
}

/// User-facing outcome of a manual ring sync (vitals + history pull).
class RingSyncFeedback {
  const RingSyncFeedback({
    required this.success,
    required this.recordCount,
    this.logSaved = true,
    this.keepsHistory = true,
    this.errorMessage,
  });

  final bool success;
  final int recordCount;

  /// Whether this ring has records to hand over at all.
  final bool keepsHistory;
  final bool logSaved;
  final String? errorMessage;

  String get snackMessage {
    if (!success) {
      return errorMessage ?? 'We couldn’t update your ring data. Try again.';
    }
    if (!logSaved) {
      return 'Synced $recordCount records from your ring. Saving to the data log failed.';
    }
    if (recordCount == 0) {
      return keepsHistory
          ? 'Ring synced — no new history records yet.'
          : 'Ring synced.';
    }
    return 'Synced $recordCount records from your ring.';
  }
}

class SleepStageBreakdown {
  const SleepStageBreakdown({
    required this.deepSeconds,
    required this.lightSeconds,
    required this.remSeconds,
    required this.awakeSeconds,
    required this.segmentCount,
    this.unstagedSeconds = 0,
    this.notRecordedSeconds = 0,
  });

  final int deepSeconds;
  final int lightSeconds;
  final int remSeconds;
  final int awakeSeconds;
  final int segmentCount;

  /// Bug 14(d): sleep the ring did not stage, added when the user confirms
  /// they slept on past the end of the record. It is ring data — heart rate
  /// in the night's own sleeping range with no steps — not a guess, so it
  /// counts in duration and in the base. Stage shares deliberately exclude
  /// it: nothing is known about how deep that stretch was.
  final int unstagedSeconds;

  /// Item 92: minutes inside the night with no ring data at all — a ring on
  /// its charger, or out of battery. Not sleep and not awake, so it is
  /// counted as neither; it exists so the night's parts add up to the night
  /// and so the breakdown can say "Not recorded · 40m" instead of leaving a
  /// hole nobody can account for.
  final int notRecordedSeconds;

  int get asleepSeconds =>
      deepSeconds + lightSeconds + remSeconds + unstagedSeconds;

  /// Staged sleep only, for deep/REM averages.
  int get stagedAsleepSeconds => deepSeconds + lightSeconds + remSeconds;

  int get totalSeconds => asleepSeconds + awakeSeconds;

  /// Fell asleep to woke up: everything the night covered, including the
  /// stretches the ring did not record. This is the number that should
  /// match the two times shown above it.
  int get nightSeconds => totalSeconds + notRecordedSeconds;

  bool get hasAnyStage => totalSeconds > 0;

  Map<String, dynamic> toCloudJson() => {
    'deepSeconds': deepSeconds,
    'lightSeconds': lightSeconds,
    'remSeconds': remSeconds,
    'awakeSeconds': awakeSeconds,
    'asleepSeconds': asleepSeconds,
    'totalSeconds': totalSeconds,
    'notRecordedSeconds': notRecordedSeconds,
    'segmentCount': segmentCount,
  };

  SleepStageBreakdown merge(SleepStageBreakdown other) {
    return SleepStageBreakdown(
      deepSeconds: deepSeconds + other.deepSeconds,
      lightSeconds: lightSeconds + other.lightSeconds,
      remSeconds: remSeconds + other.remSeconds,
      awakeSeconds: awakeSeconds + other.awakeSeconds,
      segmentCount: segmentCount + other.segmentCount,
      unstagedSeconds: unstagedSeconds + other.unstagedSeconds,
      notRecordedSeconds: notRecordedSeconds + other.notRecordedSeconds,
    );
  }

  SleepStageBreakdown withUnstaged(int seconds) => SleepStageBreakdown(
        deepSeconds: deepSeconds,
        lightSeconds: lightSeconds,
        remSeconds: remSeconds,
        awakeSeconds: awakeSeconds,
        segmentCount: segmentCount,
        unstagedSeconds: seconds,
        notRecordedSeconds: notRecordedSeconds,
      );

  /// Item 92: the night's unlabelled minutes, once they have been told
  /// apart. [unstaged] is added to what is already there, because bug
  /// 14(d)'s extension past the ring's end is unstaged sleep too.
  SleepStageBreakdown withGaps({
    required int unstaged,
    required int notRecorded,
  }) =>
      SleepStageBreakdown(
        deepSeconds: deepSeconds,
        lightSeconds: lightSeconds,
        remSeconds: remSeconds,
        awakeSeconds: awakeSeconds,
        segmentCount: segmentCount,
        unstagedSeconds: unstagedSeconds + unstaged,
        notRecordedSeconds: notRecordedSeconds + notRecorded,
      );
}

class SleepStageSegment {
  const SleepStageSegment({
    required this.startTimeStamp,
    required this.durationSeconds,
    required this.sleepType,
  });

  final int startTimeStamp;
  final int durationSeconds;
  final int sleepType;

  String get label => sleepStageLabel(sleepType);

  Map<String, dynamic> toCloudJson() => {
    'startTimeStamp': startTimeStamp,
    'startTime': epochSecondsToIso(startTimeStamp),
    'durationSeconds': durationSeconds,
    'sleepType': sleepType,
    'stage': label,
  };
}

class SleepSessionSummary {
  const SleepSessionSummary({
    required this.source,
    required this.startTimeStamp,
    required this.endTimeStamp,
    required this.isNewSleepProtocol,
    required this.breakdown,
    required this.segments,
  });

  final dynamic source;
  final int? startTimeStamp;
  final int? endTimeStamp;
  final bool isNewSleepProtocol;
  final SleepStageBreakdown breakdown;
  final List<SleepStageSegment> segments;

  factory SleepSessionSummary.fromDynamic(dynamic source) {
    final segments = sleepStageSegments(source);
    final fromSegments = _breakdownFromSegments(segments);
    final deep = readInt(source, const ['deepSleepSeconds']) ?? 0;
    final light = readInt(source, const ['lightSleepSeconds']) ?? 0;
    final rem = readInt(source, const ['remSleepSeconds']) ?? 0;

    return SleepSessionSummary(
      source: source,
      startTimeStamp: readInt(source, const ['startTimeStamp', 'timestamp']),
      endTimeStamp: readInt(source, const ['endTimeStamp']),
      isNewSleepProtocol:
          readBool(source, const ['isNewSleepProtocol']) ?? false,
      breakdown: SleepStageBreakdown(
        deepSeconds: deep == 0 ? fromSegments.deepSeconds : deep,
        lightSeconds: light == 0 ? fromSegments.lightSeconds : light,
        remSeconds: rem == 0 ? fromSegments.remSeconds : rem,
        awakeSeconds: fromSegments.awakeSeconds,
        segmentCount: segments.length,
      ),
      segments: segments,
    );
  }

  String get rangeLabel {
    final start = startTimeStamp == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(startTimeStamp! * 1000);
    final end = endTimeStamp == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(endTimeStamp! * 1000);
    if (start == null && end == null) return 'No time range';
    if (end == null) return 'Started ${timeLabel(start!)}';
    if (start == null) return 'Ended ${timeLabel(end)}';
    return '${timeLabel(start)} - ${timeLabel(end)}';
  }
}

class SleepDaySummary {
  const SleepDaySummary({
    required this.day,
    required this.windowStart,
    required this.windowEnd,
    required this.sections,
    required this.sessions,
    required this.breakdown,
    required this.waveform,
    this.notRecorded = const <SleepGap>[],
  });

  final DateTime day;
  final DateTime windowStart;
  final DateTime windowEnd;
  final List<SleepContinuousSection> sections;
  final List<SleepSessionSummary> sessions;
  final SleepStageBreakdown breakdown;
  final List<SleepWaveSegment> waveform;

  /// Item 92: when the ring recorded nothing inside the night, so the sleep
  /// screen can say where rather than leaving minutes unaccounted for.
  final List<SleepGap> notRecorded;

  int get score => sleepScoreForBreakdown(breakdown);

  String get label {
    final month = day.month.toString().padLeft(2, '0');
    final date = day.day.toString().padLeft(2, '0');
    return '$month/$date sleep';
  }

  String get windowLabel {
    return '${timeOfDayLabel(windowStart)} - ${timeOfDayLabel(windowEnd)}';
  }

  /// When sleep actually began, as far as the ring can say (bug 20).
  ///
  /// A ring cannot measure sleep directly; it estimates it from movement and
  /// heart rate. Where the record opens with awake stages, those are time in
  /// bed, not time asleep, and the night starts at the first real stage.
  ///
  /// This ring does not label them: checked against 25 real nights, every one
  /// opens with a *light sleep* stage and none opens awake — so lying awake
  /// in bed is already counted as light sleep and nothing here can separate
  /// it. Guessing an onset from heart rate would be inventing a number, so
  /// the recorded time stands. See [inBedBeforeSleep].
  DateTime get sleepOnset {
    for (final session in sessions) {
      for (final segment in session.segments) {
        if (segment.sleepType != SleepType.awake) {
          return DateTime.fromMillisecondsSinceEpoch(
            segment.startTimeStamp * 1000,
          );
        }
      }
    }
    return windowStart;
  }

  /// True when the ring recorded time in bed before sleep, so the detail can
  /// show "In bed 23:05 · asleep 23:40" rather than one start time.
  bool get inBedBeforeSleep => sleepOnset.isAfter(windowStart);

  String get inBedLabel =>
      'In bed ${timeOfDayLabel(windowStart)} · asleep '
      '${timeOfDayLabel(sleepOnset)}';
}

class SleepContinuousSection {
  const SleepContinuousSection({
    required this.day,
    required this.windowStart,
    required this.windowEnd,
    required this.sessions,
    required this.breakdown,
    required this.waveform,
  });

  final DateTime day;
  final DateTime windowStart;
  final DateTime windowEnd;
  final List<SleepSessionSummary> sessions;
  final SleepStageBreakdown breakdown;
  final List<SleepWaveSegment> waveform;

  String get windowLabel {
    return '${timeOfDayLabel(windowStart)} - ${timeOfDayLabel(windowEnd)}';
  }
}

class SleepWaveSegment {
  const SleepWaveSegment({
    required this.startTimeStamp,
    required this.endTimeStamp,
    required this.sleepType,
    required this.approximate,
  });

  final int startTimeStamp;
  final int endTimeStamp;
  final int sleepType;
  final bool approximate;

  int get durationSeconds => endTimeStamp - startTimeStamp;
}

class SleepVitalPoint {
  const SleepVitalPoint({required this.time, required this.value});

  final DateTime time;
  final double value;
}

class SleepVitalSeries {
  const SleepVitalSeries({
    required this.label,
    required this.unit,
    required this.points,
  });

  final String label;
  final String unit;
  final List<SleepVitalPoint> points;

  bool get hasPoints => points.isNotEmpty;

  double? get average {
    if (points.isEmpty) return null;
    final total = points.fold<double>(0, (sum, point) => sum + point.value);
    return total / points.length;
  }

  String averageText([int decimals = 0]) {
    final value = average;
    if (value == null) return '-';
    return decimals == 0
        ? value.round().toString()
        : value.toStringAsFixed(decimals);
  }
}

class SleepVitalsSummary {
  const SleepVitalsSummary({required this.series});

  final List<SleepVitalSeries> series;

  List<SleepVitalSeries> get available =>
      series.where((item) => item.hasPoints).toList();

  bool get hasAny => available.isNotEmpty;
}

class _SleepSessionBounds {
  const _SleepSessionBounds({
    required this.session,
    required this.start,
    required this.end,
  });

  final SleepSessionSummary session;
  final int start;
  final int end;
}

const _sleepSectionMergeGapSeconds = 90 * 60;

/// A stretch of sleep the ring gave no stage.
const int kUnknownSleepType = 0;

SleepStageBreakdown _breakdownFromSegments(List<SleepStageSegment> segments) {
  var deep = 0;
  var light = 0;
  var rem = 0;
  var awake = 0;
  for (final segment in segments) {
    switch (segment.sleepType) {
      case SleepType.deepSleep:
        deep += segment.durationSeconds;
        break;
      case SleepType.lightSleep:
        light += segment.durationSeconds;
        break;
      case SleepType.rem:
        rem += segment.durationSeconds;
        break;
      case SleepType.awake:
        awake += segment.durationSeconds;
        break;
    }
  }
  return SleepStageBreakdown(
    deepSeconds: deep,
    lightSeconds: light,
    remSeconds: rem,
    awakeSeconds: awake,
    segmentCount: segments.length,
  );
}

/// Nights the user has confirmed ran on past the ring's end (bug 14(d)),
/// keyed by sleep day. Pushed here by [SleepExtensionController] in the same
/// way [sleepScoreDurationTarget] is, so every screen reads one night.
Map<DateTime, DateTime> sleepNightExtensions = {};

/// Item 92: the one place a night's unlabelled minutes are accounted for.
///
/// [measuring] is how it tells a gap the ring slept through from one where
/// the ring was not there at all. It is optional only so the pure-records
/// path in tests and in [latestSleepDaySummary] still works; everything in
/// the app goes through [RingHistory.sleepNights], which always passes it,
/// so no two screens can reach different numbers for the same night.
List<SleepDaySummary> sleepDaySummaries(
  List<dynamic> sleepRecords, {
  bool Function(DateTime from, DateTime to)? measuring,
}) {
  final grouped = <DateTime, List<SleepContinuousSection>>{};
  for (final section in sleepContinuousSections(sleepRecords)) {
    grouped.putIfAbsent(section.day, () => []).add(section);
  }

  final days = grouped.entries.map((entry) {
    final sections = entry.value
      ..sort((a, b) => a.windowStart.compareTo(b.windowStart));
    final sessions = sections.expand((section) => section.sessions).toList()
      ..sort(
        (a, b) => (a.startTimeStamp ?? 0).compareTo(b.startTimeStamp ?? 0),
      );
    final breakdown = sections.fold(
      _emptySleepStageBreakdown,
      (sum, section) => sum.merge(section.breakdown),
    );
    final waveform = sections.expand((section) => section.waveform).toList()
      ..sort((a, b) => a.startTimeStamp.compareTo(b.startTimeStamp));
    final starts = sections.map((section) => section.windowStart).toList();
    final ends = sections.map((section) => section.windowEnd).toList();
    final windowStart = starts.reduce((a, b) => a.isBefore(b) ? a : b);
    final windowEnd = ends.reduce((a, b) => a.isAfter(b) ? a : b);

    // Bug 14(d): the user confirmed they slept on past the ring's end, so
    // the night runs to the end of that stretch. Stored as unstaged sleep —
    // it lengthens the night without inventing stages for it.
    final extendedTo = sleepNightExtensions[entry.key];
    final extraSeconds = extendedTo != null && extendedTo.isAfter(windowEnd)
        ? extendedTo.difference(windowEnd).inSeconds
        : 0;

    final nightEnd = extraSeconds > 0 ? extendedTo! : windowEnd;
    var filled =
        extraSeconds > 0 ? breakdown.withUnstaged(extraSeconds) : breakdown;
    var notRecorded = const <SleepGap>[];

    // Item 92: whatever the ring did not label, told apart. Without this
    // the night's parts came to less than the night and nothing said why —
    // 00:07 to 09:00 with 0m awake reading as 8h 05m of sleep.
    if (measuring != null) {
      final split = splitSleepGaps(
        windowStart: windowStart,
        // The extension past the ring's end is already unstaged sleep; the
        // gaps to account for are the ones inside what the ring recorded.
        windowEnd: windowEnd,
        labelled: [
          for (final section in sections)
            for (final session in section.sessions)
              if (session.startTimeStamp != null &&
                  session.endTimeStamp != null)
                SleepSpan(
                  from: DateTime.fromMillisecondsSinceEpoch(
                    session.startTimeStamp! * 1000,
                  ),
                  to: DateTime.fromMillisecondsSinceEpoch(
                    session.endTimeStamp! * 1000,
                  ),
                ),
        ],
        measuring: measuring,
      );
      // Item 105: the gaps between records decide what is not recorded;
      // the length is then the span minus awake minus not recorded, so the
      // unlabelled minutes *inside* a record count as sleep too.
      // split.unstagedSeconds is contained in this, not added to it.
      final unlabelled = unlabelledSleepSeconds(
        spanSeconds: windowEnd.difference(windowStart).inSeconds,
        stagedSeconds: breakdown.stagedAsleepSeconds,
        awakeSeconds: breakdown.awakeSeconds,
        notRecordedSeconds: split.notRecordedSeconds,
      );
      filled = filled.withGaps(
        unstaged: unlabelled,
        notRecorded: split.notRecordedSeconds,
      );
      notRecorded = split.notRecorded;
    }

    return SleepDaySummary(
      day: entry.key,
      windowStart: windowStart,
      windowEnd: nightEnd,
      sections: List.unmodifiable(sections),
      sessions: List.unmodifiable(sessions),
      breakdown: filled,
      waveform: List.unmodifiable(waveform),
      notRecorded: notRecorded,
    );
  }).toList()..sort((a, b) => b.day.compareTo(a.day));

  return days;
}

List<SleepContinuousSection> sleepContinuousSections(
  List<dynamic> sleepRecords,
) {
  final sessions = <_SleepSessionBounds>[];
  for (final record in sleepRecords) {
    final session = SleepSessionSummary.fromDynamic(record);
    if (!session.breakdown.hasAnyStage) continue;
    final bounds = _boundsForSleepSession(session);
    if (bounds == null) continue;
    sessions.add(bounds);
  }

  sessions.sort((a, b) => a.start.compareTo(b.start));
  final clusters = <List<_SleepSessionBounds>>[];
  for (final session in sessions) {
    if (clusters.isEmpty) {
      clusters.add([session]);
      continue;
    }

    final current = clusters.last;
    final currentEnd = current
        .map((item) => item.end)
        .reduce((a, b) => a > b ? a : b);
    if (session.start - currentEnd <= _sleepSectionMergeGapSeconds) {
      current.add(session);
    } else {
      clusters.add([session]);
    }
  }

  return clusters.map(_sleepContinuousSectionFromCluster).toList();
}

/// Item 92: takes the history, so the latest night is the same night every
/// screen is looking at. It used to take the records alone, which meant it
/// could not account for the night's unlabelled minutes and so reported a
/// shorter night than the sleep screen beside it.
SleepDaySummary? latestSleepDaySummary(RingHistory history) {
  final days = history.sleepNights;
  return days.isEmpty ? null : days.first;
}

String? sleepSummaryForLatestSleepDay(RingHistory history) {
  final day = latestSleepDaySummary(history);
  if (day == null || day.breakdown.asleepSeconds <= 0) return null;
  return durationText(day.breakdown.asleepSeconds);
}

DateTime sleepDayForSession(SleepSessionSummary session) {
  final bounds = _boundsForSleepSession(session);
  if (bounds == null) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  return sleepDayForSection(
    DateTime.fromMillisecondsSinceEpoch(bounds.start * 1000),
    DateTime.fromMillisecondsSinceEpoch(bounds.end * 1000),
  );
}

DateTime sleepDayForSection(DateTime start, DateTime end) {
  final crossesMidnight =
      start.year != end.year ||
      start.month != end.month ||
      start.day != end.day;
  final day = crossesMidnight || start.hour < 12 ? end : start;
  return DateTime(day.year, day.month, day.day);
}

/// The duration the sleep score's 45 duration points are measured against.
///
/// Eight hours for everyone until the user tells Nova that a shorter night
/// leaves them rested (§14), at which point [PersonalBaselinesController]
/// writes their own usual night here. It lives as a library-level value
/// because [SleepDaySummary.score] is read from dozens of call sites that
/// have no business knowing about baselines — and a score that meant one
/// thing on Home and another on Metrics would be worse than either.
Duration sleepScoreDurationTarget = const Duration(hours: 8);

int sleepScoreForBreakdown(SleepStageBreakdown breakdown) {
  if (breakdown.asleepSeconds <= 0) return 0;

  final asleep = breakdown.asleepSeconds.toDouble();
  final total = breakdown.totalSeconds <= 0
      ? asleep
      : breakdown.totalSeconds.toDouble();
  final targetSeconds = sleepScoreDurationTarget.inSeconds.toDouble();
  final durationScore = (asleep / targetSeconds * 45).clamp(0, 45).toDouble();
  final efficiency = (asleep / total).clamp(0, 1).toDouble();
  final efficiencyScore = ((efficiency - 0.72) / 0.25 * 20)
      .clamp(0, 20)
      .toDouble();
  // Item 105: the stage shares are of *staged* sleep. Dividing by asleep,
  // which includes unstaged minutes, made a night with a long unstaged
  // stretch look short of deep and REM it was never measured for.
  final staged = breakdown.stagedAsleepSeconds.toDouble();
  final deepScore = staged <= 0
      ? 0.0
      : _ratioScore(
          actual: breakdown.deepSeconds / staged,
          target: 0.18,
          points: 15,
        );
  final remScore = staged <= 0
      ? 0.0
      : _ratioScore(
          actual: breakdown.remSeconds / staged,
          target: 0.22,
          points: 15,
        );
  final awakePenalty = (breakdown.awakeSeconds / 60 / 8).clamp(0, 8).toDouble();
  final score =
      durationScore + efficiencyScore + deepScore + remScore + 5 - awakePenalty;
  return score.round().clamp(0, 100);
}

SleepVitalsSummary sleepVitalsForDay(SleepDaySummary day, RingHistory history) {
  return sleepVitalsForDays([day], history);
}

SleepVitalsSummary sleepVitalsForDays(
  Iterable<SleepDaySummary> days,
  RingHistory history,
) {
  final dayList = days.toList();
  return SleepVitalsSummary(
    series: [
      _sleepVitalSeries(
        'Heart rate',
        'bpm',
        [history.heartRate, history.combined],
        const ['heartRate'],
        dayList,
        filter: validHeartRateValue,
      ),
      _sleepVitalSeries(
        'SpO2',
        '%',
        [history.combined],
        const ['bloodOxygen'],
        dayList,
        filter: validSpo2Value,
      ),
      _sleepVitalSeries(
        'HRV',
        'ms',
        [history.combined],
        const ['hrv'],
        dayList,
        filter: validHrvValue,
      ),
      _sleepVitalSeries(
        'Temperature',
        'C',
        [history.combined],
        const ['temperature'],
        dayList,
        filter: validTemperature,
      ),
      _sleepVitalSeries(
        'Stress',
        '',
        [history.combined],
        const [],
        dayList,
        valueOf: stressOfRecord,
      ),
      _sleepVitalSeries(
        'Glucose',
        'mmol/L',
        [history.combined, history.invasive],
        const ['bloodGlucose'],
        dayList,
        filter: validGlucoseValue,
      ),
    ],
  );
}

const _emptySleepStageBreakdown = SleepStageBreakdown(
  deepSeconds: 0,
  lightSeconds: 0,
  remSeconds: 0,
  awakeSeconds: 0,
  segmentCount: 0,
);

double _ratioScore({
  required double actual,
  required double target,
  required double points,
}) {
  final miss = (actual - target).abs() / target;
  return (points * (1 - miss)).clamp(0, points).toDouble();
}

SleepVitalSeries _sleepVitalSeries(
  String label,
  String unit,
  Iterable<List<dynamic>> sources,
  List<String> valueFields,
  List<SleepDaySummary> days, {
  double? Function(double?)? filter,
  double? Function(dynamic record)? valueOf,
}) {
  final points = <SleepVitalPoint>[];
  for (final records in sources) {
    for (final record in records) {
      final timestamp = timestampOf(record);
      final double? value;
      if (valueOf != null) {
        value = valueOf(record);
      } else {
        final rawValue = readDouble(record, valueFields);
        final read = filter == null ? rawValue : filter(rawValue);
        value = read == 0 ? null : read;
      }
      if (timestamp == null ||
          timestamp <= 0 ||
          value == null ||
          !_timestampFallsInSleepDays(timestamp, days)) {
        continue;
      }
      points.add(
        SleepVitalPoint(
          time: DateTime.fromMillisecondsSinceEpoch(timestamp * 1000),
          value: value,
        ),
      );
    }
  }
  points.sort((a, b) => a.time.compareTo(b.time));
  return SleepVitalSeries(
    label: label,
    unit: unit,
    points: List.unmodifiable(points),
  );
}

bool _timestampFallsInSleepDays(int timestamp, List<SleepDaySummary> days) {
  for (final day in days) {
    for (final section in day.sections) {
      final start = section.windowStart.millisecondsSinceEpoch ~/ 1000;
      final end = section.windowEnd.millisecondsSinceEpoch ~/ 1000;
      if (timestamp >= start && timestamp <= end) return true;
    }
    final start = day.windowStart.millisecondsSinceEpoch ~/ 1000;
    final end = day.windowEnd.millisecondsSinceEpoch ~/ 1000;
    if (day.sections.isEmpty && timestamp >= start && timestamp <= end) {
      return true;
    }
  }
  return false;
}

_SleepSessionBounds? _boundsForSleepSession(SleepSessionSummary session) {
  final starts = <int>[
    if (session.startTimeStamp != null && session.startTimeStamp! > 0)
      session.startTimeStamp!,
    for (final segment in session.segments)
      if (segment.startTimeStamp > 0) segment.startTimeStamp,
  ];
  final ends = <int>[
    if (session.endTimeStamp != null && session.endTimeStamp! > 0)
      session.endTimeStamp!,
    for (final segment in session.segments)
      if (segment.startTimeStamp > 0)
        segment.startTimeStamp + segment.durationSeconds,
  ];

  if (starts.isEmpty && ends.isEmpty) return null;
  var start = starts.isEmpty
      ? ends.reduce((a, b) => a < b ? a : b) - session.breakdown.totalSeconds
      : starts.reduce((a, b) => a < b ? a : b);
  var end = ends.isEmpty
      ? start + session.breakdown.totalSeconds
      : ends.reduce((a, b) => a > b ? a : b);

  if (start <= 0 && end > 0) start = end - session.breakdown.totalSeconds;
  if (end <= start) {
    end = start + session.breakdown.totalSeconds.clamp(1, 86400);
  }
  if (start <= 0 || end <= 0) return null;

  return _SleepSessionBounds(session: session, start: start, end: end);
}

SleepContinuousSection _sleepContinuousSectionFromCluster(
  List<_SleepSessionBounds> cluster,
) {
  final sessions = cluster.map((item) => item.session).toList()
    ..sort((a, b) => (a.startTimeStamp ?? 0).compareTo(b.startTimeStamp ?? 0));
  final breakdown = sessions.fold(
    _emptySleepStageBreakdown,
    (sum, session) => sum.merge(session.breakdown),
  );
  final waveform = _sleepWaveformSegments(sessions);
  final starts = <int>[
    for (final item in cluster) item.start,
    for (final segment in waveform) segment.startTimeStamp,
  ];
  final ends = <int>[
    for (final item in cluster) item.end,
    for (final segment in waveform) segment.endTimeStamp,
  ];
  final start = starts.reduce((a, b) => a < b ? a : b);
  var end = ends.reduce((a, b) => a > b ? a : b);
  if (end <= start) end = start + breakdown.totalSeconds.clamp(1, 86400);
  final windowStart = DateTime.fromMillisecondsSinceEpoch(start * 1000);
  final windowEnd = DateTime.fromMillisecondsSinceEpoch(end * 1000);
  final day = sleepDayForSection(windowStart, windowEnd);

  return SleepContinuousSection(
    day: day,
    windowStart: windowStart,
    windowEnd: windowEnd,
    sessions: List.unmodifiable(sessions),
    breakdown: breakdown,
    waveform: List.unmodifiable(waveform),
  );
}

List<SleepWaveSegment> _sleepWaveformSegments(
  List<SleepSessionSummary> sessions,
) {
  final segments = <SleepWaveSegment>[];
  for (final session in sessions) {
    if (session.segments.isNotEmpty) {
      segments.addAll(
        // SVARA leaves some stages open. The chart shows those minutes as
        // sleep without a stage, not as light sleep.
        session.segments.where((s) => s.sleepType != kUnknownSleepType).map(
          (segment) => SleepWaveSegment(
            startTimeStamp: segment.startTimeStamp,
            endTimeStamp: segment.startTimeStamp + segment.durationSeconds,
            sleepType: segment.sleepType,
            approximate: false,
          ),
        ),
      );
    } else {
      segments.addAll(_estimatedWaveformSegments(session));
    }
  }
  segments.sort((a, b) => a.startTimeStamp.compareTo(b.startTimeStamp));
  return segments.where((segment) => segment.durationSeconds > 0).toList();
}

List<SleepWaveSegment> _estimatedWaveformSegments(SleepSessionSummary session) {
  final start = session.startTimeStamp;
  if (start == null || start <= 0) return const [];
  var cursor = start;

  final stages = [
    (SleepType.deepSleep, session.breakdown.deepSeconds),
    (SleepType.lightSleep, session.breakdown.lightSeconds),
    (SleepType.rem, session.breakdown.remSeconds),
    (SleepType.awake, session.breakdown.awakeSeconds),
  ];
  final segments = <SleepWaveSegment>[];
  for (final stage in stages) {
    if (stage.$2 <= 0) continue;
    final end = cursor + stage.$2;
    segments.add(
      SleepWaveSegment(
        startTimeStamp: cursor,
        endTimeStamp: end,
        sleepType: stage.$1,
        approximate: true,
      ),
    );
    cursor = end;
  }
  return segments;
}

/// The plausible heart rate a live [event] carries, received at [now].
///
/// A SVARA says when it took the reading, and that is the time kept.
HeartRateReading? liveHeartRateFrom(Map<dynamic, dynamic> event, DateTime now) {
  final bpm =
      plausibleHeartRate(
        liveInt(event['deviceRealHeartRate'], const ['heartRate', 'value']),
      ) ??
      plausibleHeartRate(
        readInt(event['deviceRealSport'], const ['heartRate']),
      );
  return bpm == null ? null : (at: readingTakenAt(event) ?? now, bpm: bpm);
}

class RingVitals {
  const RingVitals({
    this.battery,
    this.steps,
    this.distanceMeters,
    this.calories,
    this.heartRate,
    this.bloodOxygen,
    this.respirationRate,
    this.hrv,
    this.temperature,
    this.bloodPressure,
    this.pressure,
    this.sleepSummary,
    this.bloodGlucose,
    this.uricAcid,
    this.totalCholesterol,
    this.updatedAt,
  });

  final int? battery;
  final int? steps;
  final int? distanceMeters;
  final int? calories;
  final int? heartRate;
  final int? bloodOxygen;
  final int? respirationRate;
  final int? hrv;
  final double? temperature;
  final String? bloodPressure;
  final double? pressure;
  final String? sleepSummary;
  final double? bloodGlucose;
  final int? uricAcid;
  final double? totalCholesterol;
  final DateTime? updatedAt;

  factory RingVitals.empty() => const RingVitals();

  factory RingVitals.fromHistory(
    RingHistory history,
    DeviceBasicSnapshot? basic,
  ) {
    final latestStep = latestByTimestamp(history.steps);
    final latestHeart = latestByTimestamp(history.heartRate);
    final latestBp = latestByTimestamp(history.bloodPressure);
    final latestCombined = latestByTimestamp(history.combined);
    final latestInvasive = latestByTimestamp(history.invasive);
    final latestSleepDay = latestSleepDaySummary(history);
    final latestTime =
        [
          latestStep,
          latestHeart,
          latestBp,
          latestCombined,
          latestInvasive,
          latestSleepDay?.sessions.isEmpty == true
              ? null
              : latestSleepDay?.sessions.last.source,
        ].map(timestampOf).whereType<int>().fold<int?>(null, (max, value) {
          return max == null || value > max ? value : max;
        });

    // Pick the newest *plausible* value per field so a single loose-contact
    // record (all-zero vitals) or a sensor artefact never becomes the headline.
    return RingVitals(
      battery: basic?.batteryPower,
      steps: readInt(latestStep, const ['step', 'steps']),
      distanceMeters: readInt(latestStep, const ['distance']),
      calories: readInt(latestStep, const ['calories']),
      heartRate:
          latestPlausibleInt(
            history.heartRate,
            const ['heartRate'],
            validHeartRateValue,
          ) ??
          latestPlausibleInt(
            history.combined,
            const ['heartRate'],
            validHeartRateValue,
          ),
      bloodOxygen: latestPlausibleInt(
        history.combined,
        const ['bloodOxygen'],
        validSpo2Value,
      ),
      // The PRANA ring does not report respiration (always 0) — don't surface it.
      respirationRate: null,
      hrv: latestPlausibleInt(history.combined, const ['hrv'], validHrvValue),
      temperature: latestPlausibleValue(
        history.combined,
        const ['temperature'],
        validTemperature,
      ),
      bloodPressure:
          latestPlausibleBloodPressure(history.bloodPressure) ??
          latestPlausibleBloodPressure(history.combined),
      pressure: latestStress(history.combined),
      sleepSummary: latestSleepDay == null
          ? null
          : durationText(latestSleepDay.breakdown.asleepSeconds),
      bloodGlucose:
          latestPlausibleValue(
            history.combined,
            const ['bloodGlucose'],
            validGlucoseValue,
          ) ??
          latestPlausibleValue(
            history.invasive,
            const ['bloodGlucose'],
            validGlucoseValue,
          ),
      uricAcid: latestPlausibleInt(
        history.invasive,
        const ['uricAcid'],
        validUricAcidValue,
      ),
      totalCholesterol: latestPlausibleValue(
        history.invasive,
        const ['totalCholesterol'],
        validCholesterolValue,
      ),
      updatedAt: latestTime == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(latestTime * 1000),
    );
  }

  RingVitals merge(RingVitals fallback) {
    return RingVitals(
      battery: battery ?? fallback.battery,
      steps: steps ?? fallback.steps,
      distanceMeters: distanceMeters ?? fallback.distanceMeters,
      calories: calories ?? fallback.calories,
      heartRate: heartRate ?? fallback.heartRate,
      bloodOxygen: bloodOxygen ?? fallback.bloodOxygen,
      respirationRate: respirationRate ?? fallback.respirationRate,
      hrv: hrv ?? fallback.hrv,
      temperature: temperature ?? fallback.temperature,
      bloodPressure: bloodPressure ?? fallback.bloodPressure,
      pressure: pressure ?? fallback.pressure,
      sleepSummary: sleepSummary ?? fallback.sleepSummary,
      bloodGlucose: bloodGlucose ?? fallback.bloodGlucose,
      uricAcid: uricAcid ?? fallback.uricAcid,
      totalCholesterol: totalCholesterol ?? fallback.totalCholesterol,
      updatedAt: updatedAt ?? fallback.updatedAt,
    );
  }

  RingVitals mergeLiveEvent(Map<dynamic, dynamic> event) {
    int? eventInt(String key, List<String> fields) =>
        liveInt(event[key], fields);
    double? eventDouble(String key, List<String> fields) =>
        liveDouble(event[key], fields);

    return RingVitals(
      battery: battery,
      steps: eventInt('deviceRealStep', const ['step', 'steps']) ?? steps,
      distanceMeters: distanceMeters,
      calories: calories,
      // During an app-started sport the ring streams HR inside the sport frame
      // (deviceRealSport) rather than as a standalone deviceRealHeartRate.
      // Gate every live value through plausibility so a loose-contact spike or
      // zero never overwrites a good reading.
      heartRate: liveHeartRateFrom(event, DateTime.now())?.bpm ?? heartRate,
      bloodOxygen:
          plausibleSpo2(
            eventInt('deviceRealBloodOxygen', const ['bloodOxygen', 'value']),
          ) ??
          bloodOxygen,
      respirationRate: respirationRate,
      hrv:
          plausibleHrv(
            eventInt('deviceRealHRV', const ['hrv', 'value']) ??
                eventInt('deviceRealECGAlgorithmHRV', const ['hrv', 'value']),
          ) ??
          hrv,
      temperature:
          validTemperature(
            eventDouble('deviceRealTemperature', const [
              'temperature',
              'value',
            ]),
          ) ??
          temperature,
      bloodPressure:
          plausibleBloodPressure(
            pressureText(event['deviceRealBloodPressure']),
          ) ??
          bloodPressure,
      // Never from a live event: it comes with the history.
      pressure: pressure,
      sleepSummary: sleepSummary,
      bloodGlucose:
          plausibleGlucose(
            eventDouble('deviceRealBloodGlucose', const [
              'bloodGlucose',
              'value',
            ]),
          ) ??
          bloodGlucose,
      uricAcid: uricAcid,
      totalCholesterol: totalCholesterol,
      updatedAt: event.isEmpty ? updatedAt : DateTime.now(),
    );
  }
}
