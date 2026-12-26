import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:flutter/widgets.dart' show Color;

import '../wellness/wellness_state.dart';

/// The white-on-transparent silhouette every notification uses as its small
/// icon. Android throws the colour away and tints by alpha, so this is the
/// only shape that survives the status bar.
const String kNotificationIcon = '@drawable/ic_notification';

/// Same as `@drawable/ic_notification` without the prefix —
/// AndroidNotificationDetails takes the bare resource name.
const String kNotificationIconName = 'ic_notification';

/// The gold from the mark. Android ≥ O tints the small icon and the app
/// name in the shade with this, so the row reads as Vyana.
const Color kNotificationAccent = Color(0xFFE3A448);


/// Local notifications for the hands-off "Monitor all vitals" flow: the user
/// taps once, sets the phone aside, and gets pinged with their state of being
/// when the run finishes. Single channel, no scheduling — fire-and-forget.
/// Item 109: the notifications that are about the ring, and so go when the
/// ring does. The weekly plan reminder (4307) is not one of them.
const List<int> kRingAlertNotificationIds = [4301, 4302, 4303, 4306];

// ── Item 141: the sitting-still nudge's answers ───────────────────────────
const String kSitStillQuietFromKey = 'vyana.nudge.sit_still.quiet_from';
const String kSitStillPayload = 'sitStill';
const String kSitStillCategory = 'sitStill';
const String kSitStillGuideAction = 'guide';

/// Any answer starts two quiet hours.
Future<void> markSitStillAnswered() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
        kSitStillQuietFromKey, DateTime.now().millisecondsSinceEpoch);
  } on Object catch (error) {
    debugPrint('[VitalsNotificationService] answer not saved: $error');
  }
}

/// Taking a break and Not now are answered without opening the app, so the
/// OS runs this in a background isolate.
@pragma('vm:entry-point')
void sitStillResponseInBackground(NotificationResponse response) {
  if (response.payload != kSitStillPayload) return;
  DartPluginRegistrant.ensureInitialized();
  unawaited(markSitStillAnswered());
}

/// The out-of-reach alert for a ring that takes no readings.
const String kRingAwayTitle = 'Your ring is out of reach';
const String kRingAwayBody =
    'It has been away for two hours. Open Vyana with it near to reconnect.';

class VitalsNotificationService {
  VitalsNotificationService._();

  /// Item 141: what "Guide me", or a tap on the nudge, opens. Set by the app.
  void Function()? onSitStillGuide;

  static final VitalsNotificationService instance =
      VitalsNotificationService._();

  static const _channelId = 'vyana_vitals';
  static const _channelName = 'Vitals monitoring';
  static const _channelDescription =
      'Tells you when a health check has finished.';
  static const _progressId = 4201;
  static const _resultId = 4202;

  static const _practiceEndId = 4205;
  static const _staleRingId = 4302;
  static const _ringOfflineId = 4303;
  static const _overnightBatteryId = 4306;
  static const _planReminderId = 4307;

  /// The plan reminder's id, so a test can hold it apart from ring alerts.
  @visibleForTesting
  static const planReminderId = _planReminderId;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _tzReady = false;

  /// Safe to call multiple times; initialises the plugin and creates the
  /// Android channel on first use.
  Future<void> ensureInitialized() async {
    if (_ready) return;
    try {
      // The status bar masks a small icon to its alpha and tints it, so
      // @mipmap/ic_launcher — the full-colour mark — arrived as a solid
      // white blob. ic_notification is the same mark drawn as a
      // white-on-transparent silhouette, which is what that mask wants.
      const android = AndroidInitializationSettings(kNotificationIcon);
      final darwin = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        notificationCategories: [
          DarwinNotificationCategory(
            kSitStillCategory,
            actions: [
              DarwinNotificationAction.plain('break', 'Taking a break'),
              DarwinNotificationAction.plain(
                kSitStillGuideAction,
                'Guide me',
                options: {DarwinNotificationActionOption.foreground},
              ),
              DarwinNotificationAction.plain('later', 'Not now'),
            ],
          ),
        ],
      );
      await _plugin.initialize(
        settings: InitializationSettings(android: android, iOS: darwin),
        onDidReceiveNotificationResponse: _onResponse,
        onDidReceiveBackgroundNotificationResponse:
            sitStillResponseInBackground,
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              _channelId,
              _channelName,
              description: _channelDescription,
              importance: Importance.high,
            ),
          );
      _ready = true;
    } on Object catch (error) {
      debugPrint('[VitalsNotificationService] init failed: $error');
    }
  }

  void _onResponse(NotificationResponse response) {
    if (response.payload != kSitStillPayload) return;
    unawaited(markSitStillAnswered());
    if (response.actionId == null ||
        response.actionId == kSitStillGuideAction) {
      onSitStillGuide?.call();
    }
  }

  /// Whether the app was opened by tapping the nudge or its "Guide me".
  Future<bool> launchedForSitStillGuide() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      final r = details?.notificationResponse;
      if (details?.didNotificationLaunchApp != true ||
          r?.payload != kSitStillPayload) {
        return false;
      }
      unawaited(markSitStillAnswered());
      return r!.actionId == null || r.actionId == kSitStillGuideAction;
    } on Object catch (_) {
      return false;
    }
  }

  /// Item 141: "Looks like you've been sitting still for 2 hours".
  Future<void> showSitStillNudge() async {
    await ensureInitialized();
    if (!_ready) return;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        visibility: NotificationVisibility.private,
        icon: kNotificationIconName,
        color: kNotificationAccent,
        importance: Importance.high,
        priority: Priority.high,
        actions: const [
          AndroidNotificationAction('break', 'Taking a break'),
          AndroidNotificationAction(kSitStillGuideAction, 'Guide me',
              showsUserInterface: true),
          AndroidNotificationAction('later', 'Not now'),
        ],
      ),
      iOS: const DarwinNotificationDetails(
          categoryIdentifier: kSitStillCategory),
    );
    try {
      await _plugin.show(
        id: 4308,
        title: "Looks like you've been sitting still for 2 hours",
        body: 'Time for a break?',
        notificationDetails: details,
        payload: kSitStillPayload,
      );
    } on Object catch (error) {
      debugPrint('[VitalsNotificationService] nudge failed: $error');
    }
  }

  /// Loads the timezone database and the device's zone, which `zonedSchedule`
  /// needs. Separate from [ensureInitialized] because only scheduling pays
  /// this cost.
  Future<bool> _ensureTimezone() async {
    if (_tzReady) return true;
    try {
      tzdata.initializeTimeZones();
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      _tzReady = true;
    } on Object catch (error) {
      debugPrint('[VitalsNotificationService] timezone init failed: $error');
    }
    return _tzReady;
  }

  NotificationDetails _alertDetails(String body) => NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          // Item 81: alerts name values - a low battery percentage, a
          // resting heart rate, a readiness score. Private, so a locked
          // phone shows that Vyana has something to say without saying
          // it to the room.
          visibility: NotificationVisibility.private,
          icon: kNotificationIconName,
          color: kNotificationAccent,
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(),
      );

  /// Schedules [title]/[body] for [at]. Delivered by the OS, so it arrives
  /// even if the app has been swiped away or killed — which is the whole
  /// point for the practice bell and the 24-hour stale-ring alert.
  Future<void> _scheduleAt({
    required int id,
    required DateTime at,
    required String title,
    required String body,
  }) async {
    await ensureInitialized();
    if (!_ready) return;
    if (!await _ensureTimezone()) return;
    if (!at.isAfter(DateTime.now())) return;
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: _alertDetails(body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } on Object catch (error) {
      debugPrint('[VitalsNotificationService] schedule failed: $error');
    }
  }

  /// Bug 12 (3): the end of a timed practice, scheduled at start so it still
  /// fires with the phone locked and face down.
  Future<void> schedulePracticeEnd({
    required DateTime at,
    required String activityName,
  }) async {
    await cancelPracticeEnd();
    await _scheduleAt(
      id: _practiceEndId,
      at: at,
      title: "Time's up",
      body: 'Your $activityName is complete.',
    );
  }

  Future<void> cancelPracticeEnd() async {
    try {
      await _plugin.cancel(id: _practiceEndId);
    } on Object catch (_) {}
  }

  /// Bug 6 (2): the stale-ring alert, scheduled for lastSync + 24h and
  /// re-scheduled on every successful sync, so it fires even when the app
  /// never runs in between.
  Future<void> scheduleStaleRingAlert(
    DateTime lastSync, {
    bool tracksBody = true,
  }) async {
    await cancelStaleRingAlert();
    await _scheduleAt(
      id: _staleRingId,
      at: lastSync.add(const Duration(hours: 24)),
      title: 'Your ring has not synced for a day',
      body: tracksBody
          ? "Today's readiness is missing. Open Vyana with the ring nearby "
              'to catch up.'
          : 'Open Vyana with the ring nearby to catch up.',
    );
  }

  Future<void> cancelStaleRingAlert() async {
    try {
      await _plugin.cancel(id: _staleRingId);
    } on Object catch (_) {}
  }

  /// Bug 6: the two-hour "nothing is reading you" alert, handed to the OS at
  /// the moment the ring was last confirmed connected.
  ///
  /// This is deliberately a scheduled notification rather than a background
  /// task: the alert is purely a function of elapsed time since a known
  /// moment, so the OS can deliver it with the app dead, on both platforms,
  /// with no isolate that would have no Bluetooth connection to inspect
  /// anyway. Cancelled the moment the ring is confirmed back.
  Future<void> scheduleRingOfflineAlert(
    DateTime lastConnected, {
    bool tracksBody = true,
  }) async {
    await cancelRingOfflineAlert();
    await _scheduleAt(
      id: _ringOfflineId,
      at: lastConnected.add(const Duration(hours: 2)),
      title: tracksBody ? 'Nothing is reading you right now' : kRingAwayTitle,
      body: tracksBody
          ? 'Your ring has been out of reach for two hours — the readings it '
              'takes now are not reaching your phone.'
          : kRingAwayBody,
    );
  }

  /// Item 46: the plan reminder — one notification on a planned day at the
  /// user's usual start time, and only while the practice is not done.
  /// Scheduled in advance, because on iOS there is no background timer
  /// (bug 47) and on Android there is no reason to run one.
  Future<void> schedulePlanReminder({
    required DateTime at,
    required String activityName,
  }) async {
    await cancelPlanReminder();
    await _scheduleAt(
      id: _planReminderId,
      at: at,
      title: '$activityName today',
      body: "It's on your week. Twenty minutes is still a session.",
    );
  }

  Future<void> cancelPlanReminder() async {
    try {
      await _plugin.cancel(id: _planReminderId);
    } on Object catch (_) {}
  }

  /// Takes back every ring alert already handed to the OS.
  ///
  /// Item 64: a scheduled notification outlives the thing it is about. The
  /// ring can be unpaired, reset, or given away, and the OS will still
  /// deliver "Nothing is reading you right now" at the appointed hour
  /// unless it is told otherwise.
  Future<void> cancelRingAlerts() async {
    await cancelStaleRingAlert();
    await cancelRingOfflineAlert();
    // Item 109: not 4307. That is the weekly plan reminder
    // ([_planReminderId]), not a ring alert, and unpairing used to drop it.
    for (final id in kRingAlertNotificationIds) {
      try {
        await _plugin.cancel(id: id);
      } on Object catch (_) {
        // One that was never scheduled is not an error.
      }
    }
  }

  Future<void> cancelRingOfflineAlert() async {
    try {
      await _plugin.cancel(id: _ringOfflineId);
    } on Object catch (_) {}
  }

  /// Bug 47: the evening battery check, handed to the OS in advance.
  ///
  /// On Android the foreground service evaluates it live on each heartbeat
  /// (bug 44 (4)). iOS has no background timer at all, so the only honest
  /// option is to schedule it from the last percentage the ring reported and
  /// cancel it the moment the ring is charged — which [cancelOvernightBattery]
  /// does. Its own id, so it can never collide with the live Android alert.
  Future<void> scheduleOvernightBattery({
    required int battery,
    required DateTime at,
  }) async {
    await cancelOvernightBattery();
    await _scheduleAt(
      id: _overnightBatteryId,
      at: at,
      title: 'Your ring was at $battery%',
      body: 'That will not last the night. Charge it before bed or there '
          'will be no sleep data in the morning.',
    );
  }

  Future<void> cancelOvernightBattery() async {
    try {
      await _plugin.cancel(id: _overnightBatteryId);
    } on Object catch (_) {}
  }

  /// §5 "Forgotten session": the app cannot tell you later that a session is
  /// still recording, so it says so while it still matters. Once per session.
  Future<void> showForgottenSession({
    required String activityName,
    int? settledMinutesAgo,
  }) async {
    final body = settledMinutesAgo == null
        ? 'It has been running longer than usual.'
        : 'Your heart rate settled $settledMinutesAgo minutes ago.';
    await showAlert(
      id: 4206,
      title: 'Still on your ${activityName.toLowerCase()}?',
      body: body,
    );
  }

  /// Ask the OS for permission (Android 13+ and iOS). Best-effort — a denied
  /// permission just means no banner; the in-app summary still shows.
  Future<void> requestPermissions() async {
    await ensureInitialized();
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } on Object catch (error) {
      debugPrint('[VitalsNotificationService] permission request failed: $error');
    }
  }

  /// A quiet, ongoing notification while the run is in progress so the user can
  /// keep the phone aside and still see it is working.
  Future<void> showProgress({required int done, required int total}) async {
    await ensureInitialized();
    if (!_ready) return;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        // Item 81: alerts name values - a low battery percentage, a
        // resting heart rate, a readiness score. Private, so a locked
        // phone shows that Vyana has something to say without saying
        // it to the room.
        visibility: NotificationVisibility.private,
        icon: kNotificationIconName,
        color: kNotificationAccent,
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        onlyAlertOnce: true,
        showProgress: true,
        maxProgress: total,
        progress: done,
        indeterminate: total == 0,
      ),
      iOS: const DarwinNotificationDetails(presentSound: false),
    );
    await _safeShow(
      _progressId,
      'Reading your vitals…',
      total == 0 ? 'Getting ready' : 'Captured $done of $total',
      details,
    );
  }

  /// The completion ping, framed as a state of being rather than numbers.
  /// [retakeNote] surfaces any vitals that couldn't be read (loose contact).
  Future<void> showResult(WellnessState state, {String? retakeNote}) async {
    await ensureInitialized();
    if (!_ready) return;
    await cancelProgress();
    final base = state.hasData
        ? wellnessResultSentence(state)
        : 'Monitoring finished, but no clean readings came through. '
            'Make sure the ring is snug and try again.';
    final body = retakeNote == null ? base : '$base\n$retakeNote';
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        // Item 81: alerts name values - a low battery percentage, a
        // resting heart rate, a readiness score. Private, so a locked
        // phone shows that Vyana has something to say without saying
        // it to the room.
        visibility: NotificationVisibility.private,
        icon: kNotificationIconName,
        color: kNotificationAccent,
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(body),
      ),
      iOS: const DarwinNotificationDetails(),
    );
    await _safeShow(_resultId, 'Vitals check-in complete', body, details);
  }

  /// Tell the user the run could not finish (e.g. ring never reconnected).
  Future<void> showFailure(String reason) async {
    await ensureInitialized();
    if (!_ready) return;
    await cancelProgress();
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        // Item 81: alerts name values - a low battery percentage, a
        // resting heart rate, a readiness score. Private, so a locked
        // phone shows that Vyana has something to say without saying
        // it to the room.
        visibility: NotificationVisibility.private,
        icon: kNotificationIconName,
        color: kNotificationAccent,
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(reason),
      ),
      iOS: const DarwinNotificationDetails(),
    );
    await _safeShow(_resultId, "Couldn't finish your check-in", reason, details);
  }

  /// A one-off push alert (ring offline / stale / low battery, or a health
  /// alert). Each caller owns its [id] so an alert replaces itself rather
  /// than stacking.
  Future<void> showAlert({
    required int id,
    required String title,
    required String body,
  }) async {
    await ensureInitialized();
    if (!_ready) return;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        // Item 81: alerts name values - a low battery percentage, a
        // resting heart rate, a readiness score. Private, so a locked
        // phone shows that Vyana has something to say without saying
        // it to the room.
        visibility: NotificationVisibility.private,
        icon: kNotificationIconName,
        color: kNotificationAccent,
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(body),
      ),
      iOS: const DarwinNotificationDetails(),
    );
    await _safeShow(id, title, body, details);
  }

  Future<void> cancelProgress() async {
    try {
      await _plugin.cancel(id: _progressId);
    } on Object catch (_) {}
  }

  Future<void> _safeShow(
    int id,
    String title,
    String body,
    NotificationDetails details,
  ) async {
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } on Object catch (error) {
      debugPrint('[VitalsNotificationService] show failed: $error');
    }
  }
}
