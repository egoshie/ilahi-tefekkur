import 'package:flutter/foundation.dart';
import '../../l10n/language.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'verse_rotation.dart';
import 'community_link.dart';
import 'scripture_library.dart';
import '../services/prayer_service.dart';
import '../data/hourly_verses.g.dart';

class NotificationAndWidgetService {
  static final NotificationAndWidgetService instance =
      NotificationAndWidgetService._();
  NotificationAndWidgetService._();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  static const MethodChannel _nativeChannel =
      MethodChannel('com.ilahi.tefekkur/native_bridge');
  bool _initialized = false;

  static const int _prayerNotificationIdBase = 260000;
  static const int _prayerReminderIdBase = 261000;
  static const String _prayerNotificationsEnabledKey =
      'huzur_prayer_notifications_enabled';

  Future<bool> arePrayerNotificationsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prayerNotificationsEnabledKey) ?? false;
  }

  Future<bool> enablePrayerNotifications({
    required List<PrayerNotificationTime> prayerTimes,
    required String maqam,
    required int preReminderMinutes,
  }) async {
    final scheduled = await _schedulePrayerNotifications(
      prayerTimes: prayerTimes,
      maqam: maqam,
      preReminderMinutes: preReminderMinutes,
      requestPermission: true,
    );

    if (scheduled) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prayerNotificationsEnabledKey, true);
    }

    return scheduled;
  }

  Future<bool> refreshPrayerNotifications({
    required List<PrayerNotificationTime> prayerTimes,
    required String maqam,
    required int preReminderMinutes,
  }) async {
    if (!await arePrayerNotificationsEnabled()) return false;

    return _schedulePrayerNotifications(
      prayerTimes: prayerTimes,
      maqam: maqam,
      preReminderMinutes: preReminderMinutes,
      requestPermission: false,
    );
  }

  Future<void> disablePrayerNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prayerNotificationsEnabledKey, false);
    await _cancelManagedPrayerNotifications();
  }

  Future<void> _cancelManagedPrayerNotifications() async {
    // Önceki tek-vakitli hatırlatıcının kayıtlarını da temizle.
    await _notifications.cancel(id: 101);
    await _notifications.cancel(id: 10101);

    final pending = await _notifications.pendingNotificationRequests();
    for (final request in pending) {
      final isPrayerNotification = request.id >= _prayerNotificationIdBase &&
          request.id < _prayerNotificationIdBase + 100;
      final isPrayerReminder = request.id >= _prayerReminderIdBase &&
          request.id < _prayerReminderIdBase + 100;

      if (isPrayerNotification || isPrayerReminder) {
        await _notifications.cancel(id: request.id);
      }
    }
  }

  Future<bool> _schedulePrayerNotifications({
    required List<PrayerNotificationTime> prayerTimes,
    required String maqam,
    required int preReminderMinutes,
    required bool requestPermission,
  }) async {
    await initialize();

    if (requestPermission) {
      final iosPlugin = _notifications.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

      if (iosPlugin != null) {
        final granted = await iosPlugin.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        if (granted != true) return false;
      } else {
        final androidPlugin =
            _notifications.resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        if (androidPlugin != null) {
          final granted = await androidPlugin.requestNotificationsPermission();
          if (granted == false) return false;
        }
      }
    }

    final now = DateTime.now();
    final upcoming = prayerTimes
        .where((entry) => entry.time.isAfter(now))
        .toList()
      ..sort((a, b) => a.time.compareTo(b.time));

    if (upcoming.isEmpty) return false;

    await _cancelManagedPrayerNotifications();

    final androidDetails = AndroidNotificationDetails(
      'huzur_prayer_alerts_v2',
      appText.prayerNotifications,
      channelDescription: appText.soundRemindersForUpcomingPrayers,
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
    );

    const iosDetails = DarwinNotificationDetails(
      presentBanner: true,
      presentList: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final safeMinutes = preReminderMinutes.clamp(0, 180).toInt();
    var scheduledCount = 0;

    for (final entry in upcoming) {
      final slot = entry.dayOffset * 5 + entry.prayerIndex;
      final prayerId = _prayerNotificationIdBase + slot;
      final reminderId = _prayerReminderIdBase + slot;

      if (safeMinutes > 0) {
        final reminderTime =
            entry.time.subtract(Duration(minutes: safeMinutes));

        if (reminderTime.isAfter(now)) {
          await _notifications.zonedSchedule(
            id: reminderId,
            title: appText.isApproaching(localizedPrayer(entry.prayerName)),
            body: appText.minutesUntilGetReadyForPrayer(
                localizedPrayer(entry.prayerName), safeMinutes),
            scheduledDate: tz.TZDateTime.from(reminderTime, tz.local),
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
            payload: 'prayer_reminder:${entry.prayerName}',
          );
          scheduledCount++;
        }
      }

      await _notifications.zonedSchedule(
        id: prayerId,
        title: appText.timeFor(localizedPrayer(entry.prayerName)),
        body: appText.itIsTimeForTakeA(localizedPrayer(entry.prayerName)),
        scheduledDate: tz.TZDateTime.from(entry.time, tz.local),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'prayer_time:${entry.prayerName}',
      );
      scheduledCount++;
    }

    return scheduledCount > 0;
  }

  Future<void>? _initializing;

  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initializing ??= _initialize()
        .timeout(const Duration(seconds: 15))
        .whenComplete(() => _initializing = null);
  }

  Future<void> _initialize() async {
    tz.initializeTimeZones();
    try {
      final deviceTimeZone = await _nativeChannel
          .invokeMethod<String>('getLocalTimeZone')
          .timeout(const Duration(seconds: 5));

      if (deviceTimeZone != null && deviceTimeZone.trim().isNotEmpty) {
        tz.setLocalLocation(tz.getLocation(deviceTimeZone));
      }
    } catch (error) {
      debugPrint('Device time zone: ${error.runtimeType}');
    }
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false);
    await _notifications.initialize(
      settings: const InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      ),
      onDidReceiveNotificationResponse: (response) => CommunityLink.local(response.payload),
    );
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final launch=await _notifications.getNotificationAppLaunchDetails();
        if(launch?.didNotificationLaunchApp==true){
          CommunityLink.local(launch?.notificationResponse?.payload);
        }
      }catch (_) { /* Local reminders must still initialize. */ }
    }
    try {
      await _notifications.cancel(id: 777);
    } catch (error) {
      debugPrint('Local storage: ${error.runtimeType}');
    }

    final retiredSupportPrefs = await SharedPreferences.getInstance();
    for (final key in const [
      'huzur_support_session_id',
      'huzur_support_short_code',
      'huzur_support_user_name',
      'huzur_support_status',
      'huzur_support_privacy_consent',
      'huzur_support_messages',
      'huzur_fcm_token',
      'huzur_cached_fcm_push_token_v1',
      'huzur_push_permission_status_v1',
      'huzur_device_push_id',
      'huzur_apns_device_token',
    ]) {
      await retiredSupportPrefs.remove(key);
    }

    _initialized = true;
  }

  Future<void> showCommunityNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    await initialize();

    final androidDetails = AndroidNotificationDetails(
      'huzur_community_milestones',
      appText.communityNotifications,
      channelDescription: appText.milestonesForAmeenReactionsToYour,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentBanner: true,
      presentList: true,
      presentSound: true,
    );

    await _notifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      ),
      payload: payload,
    );
  }

  // Store scripture coordinates, never a previously rendered translation.
  static const _pinnedKey = 'widget.quran.ayah';
  Future<bool> syncHourlyVerseToWidget({
    required int manualOffset,
    required List<int> order,
    bool forceAuto = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (forceAuto) await prefs.remove(_pinnedKey);
      final key = prefs.getString(_pinnedKey);
      final language = appText.localeName;
      final index = order[(VerseRotation.hour + manualOffset) % order.length];
      final verse = key == null
          ? kHourlyWidgetShortVerses[index]
          : kHourlyWidgetShortVerses.where((v) => v.ayahKey == key).firstOrNull;
      final pinned = verse == null
          ? (await ScriptureLibrary.quran())
              .firstWhere((v) => '${v.surah}:${v.number}' == key)
          : null;
      if (key != prefs.getString(_pinnedKey) ||
          language != appText.localeName) {
        return false;
      }
      return await _nativeChannel.invokeMethod<bool>(
            'enableHourlyLockScreenVerse',
            {
              'ayahKey':verse?.ayahKey??key,
              'arabic': verse?.arabicShort ?? pinned!.text,
              'translation':
                  verse?.meaning(language) ?? pinned!.meaning(language),
              'reference': verse?.citation(language) ?? '${pinned!.title} $key',
              'badge': key == null
                  ? appText.dailyInspirationShort
                  : appText.selectedVerse,
              'source': key == null ? 'auto' : 'pinned',
              'offset': manualOffset,
              'order': order,
              'language': language,
            },
          ).timeout(const Duration(seconds: 4)) ??
          false;
    } catch (e) {
      debugPrint('Widget sync: ${e.runtimeType}');
      return false;
    }
  }

  Future<bool> pinCustomVerseToWidget(String ayahKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rotation = VerseRotation.restore(prefs);
      if (!await prefs.setString(_pinnedKey, ayahKey)) return false;
      return await syncHourlyVerseToWidget(
          manualOffset: rotation.offset, order: rotation.order);
    } catch (e) {
      debugPrint('Widget pin: ${e.runtimeType}');
      return false;
    }
  }

  Future<bool> scheduleExactPrayerAlarm({
    required int id,
    required String prayerName,
    required DateTime prayerTime,
    required String maqam,
    required int preReminderMinutes,
  }) async {
    await initialize();

    final now = DateTime.now();
    if (!prayerTime.isAfter(now)) return false;

    final iosPlugin = _notifications.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();

    if (iosPlugin != null) {
      final permissionGranted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );

      if (permissionGranted != true) return false;
    }

    final safePreReminderMinutes = preReminderMinutes.clamp(0, 180).toInt();
    final reminderId = id + 10000;

    await _notifications.cancel(id: id);
    await _notifications.cancel(id: reminderId);

    final androidDetails = AndroidNotificationDetails(
      'huzur_adhan_channel',
      appText.huzurPrayerTimes,
      importance: Importance.max,
      priority: Priority.max,
    );

    const iosDetails = DarwinNotificationDetails(
      presentBanner: true,
      presentList: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    if (safePreReminderMinutes > 0) {
      final reminderTime = prayerTime.subtract(
        Duration(minutes: safePreReminderMinutes),
      );

      if (reminderTime.isAfter(now)) {
        await _notifications.zonedSchedule(
          id: reminderId,
          title: appText.isApproaching(localizedPrayer(prayerName)),
          body: appText.minutesUntilGetReady(
              localizedPrayer(prayerName), safePreReminderMinutes),
          scheduledDate: tz.TZDateTime.from(reminderTime, tz.local),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        );
      }
    }

    await _notifications.zonedSchedule(
      id: id,
      title: appText.timeFor(localizedPrayer(prayerName)),
      body: appText.timeForYourAdhanMaqamIs(
          localizedPrayer(prayerName), localizedMaqam(maqam)),
      scheduledDate: tz.TZDateTime.from(prayerTime, tz.local),
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );

    return true;
  }
}

// ============================================================================
