import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class ReminderService {
  ReminderService();

  static const int _notificationId = 1701;
  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _notificationSupported = true;

  Future<void> initialize() async {
    if (_initialized) return;
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Phnom_Penh'));
    } on tz.LocationNotFoundException {
      // Some test/minimal platforms omit IANA location data.
      // tz.local remains the safe device-local fallback.
    }

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    try {
      await _notifications.initialize(
        settings: const InitializationSettings(
          android: android,
          iOS: darwin,
          macOS: darwin,
        ),
      );
    } on MissingPluginException {
      _notificationSupported = false;
    } on Error {
      _notificationSupported = false;
    }
    _initialized = true;
  }

  Future<bool> requestPermission() async {
    await initialize();
    final android = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final androidGranted = await android?.requestNotificationsPermission();
    await android?.requestExactAlarmsPermission();

    final ios = _notifications.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    final iosGranted =
        await ios?.requestPermissions(alert: true, badge: true, sound: true);

    final mac = _notifications.resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin>();
    final macGranted =
        await mac?.requestPermissions(alert: true, badge: true, sound: true);
    return androidGranted == true || iosGranted == true || macGranted == true;
  }

  Future<void> sync({
    required bool enabled,
    required int minutesAfterMidnight,
    required bool recordedToday,
    required String language,
  }) async {
    await initialize();
    if (!_notificationSupported) return;
    try {
      await _notifications.cancel(id: _notificationId);
    } on MissingPluginException {
      _notificationSupported = false;
      return;
    } on Error {
      _notificationSupported = false;
      return;
    }
    if (!enabled || recordedToday) return;

    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      minutesAfterMidnight ~/ 60,
      minutesAfterMidnight % 60,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }

    final isKhmer = language == 'km';
    const androidDetails = AndroidNotificationDetails(
      'morning_reminders',
      'Morning reminders',
      channelDescription: 'Daily reminders to record a health reading',
      importance: Importance.high,
      priority: Priority.high,
    );
    final details = NotificationDetails(
      android: androidDetails,
      iOS: const DarwinNotificationDetails(),
      macOS: const DarwinNotificationDetails(),
    );

    try {
      await _notifications.zonedSchedule(
        id: _notificationId,
        title: isKhmer ? 'ការរំលឹកពេលព្រឹក' : 'Morning reminder',
        body: isKhmer
            ? 'ដល់ពេលកត់ត្រាលទ្ធផលសុខភាពថ្ងៃនេះ។'
            : 'Time to record today’s health reading.',
        scheduledDate: scheduled,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } on MissingPluginException {
      _notificationSupported = false;
    } on Error {
      _notificationSupported = false;
    }
  }
}
