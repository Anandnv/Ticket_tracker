import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class ReminderSettings {
  const ReminderSettings({
    required this.enabled,
    required this.hour,
    required this.minute,
  });

  final bool enabled;
  final int hour;
  final int minute;

  ReminderSettings copyWith({bool? enabled, int? hour, int? minute}) {
    return ReminderSettings(
      enabled: enabled ?? this.enabled,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
    );
  }

  String get timeLabel {
    final h = hour % 24;
    final m = minute % 60;
    final suffix = h >= 12 ? 'PM' : 'AM';
    final hour12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    final mm = m.toString().padLeft(2, '0');
    return '$hour12:$mm $suffix';
  }
}

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const int _dailyReminderId = 1001;
  static const String _channelId = 'pending_ticket_reminders';
  static const String _channelName = 'Pending ticket reminders';
  static const String _channelDescription =
      'Daily reminders for pending camp travel tickets.';

  static const String _kEnabled = 'reminder.enabled';
  static const String _kHour = 'reminder.hour';
  static const String _kMinute = 'reminder.minute';
  static const String _kPermissionRequested = 'permissions.requested.v1';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _available = false;

  bool get isAvailable => _available;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: android);
      await _plugin.initialize(settings);
      await _configureLocalTimeZone();
      _available = true;
    } catch (e) {
      debugPrint('Notification init unavailable: $e');
      _available = false;
    }
  }

  Future<void> _configureLocalTimeZone() async {
    tz.initializeTimeZones();
    // This app is deployed for a Kerala/India team; use IST consistently.
    // (Avoids flutter_timezone plugin JVM/Gradle compatibility issues.)
    const name = 'Asia/Kolkata';
    try {
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
  }

  Future<ReminderSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    return ReminderSettings(
      enabled: prefs.getBool(_kEnabled) ?? false,
      hour: prefs.getInt(_kHour) ?? 9,
      minute: prefs.getInt(_kMinute) ?? 0,
    );
  }

  Future<void> saveSettings(ReminderSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, settings.enabled);
    await prefs.setInt(_kHour, settings.hour);
    await prefs.setInt(_kMinute, settings.minute);
  }

  Future<bool> requestPermission() async {
    if (!_available) {
      await initialize();
    }
    if (!_available) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    try {
      final granted = await android.requestNotificationsPermission();
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> areNotificationsEnabled() async {
    if (!_available) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    try {
      final enabled = await android.areNotificationsEnabled();
      return enabled ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Requests notification permission once on first launch.
  /// On later launches returns current enabled status.
  Future<bool> requestPermissionIfFirstLaunch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final alreadyRequested = prefs.getBool(_kPermissionRequested) ?? false;
      if (alreadyRequested) {
        return areNotificationsEnabled();
      }
      await prefs.setBool(_kPermissionRequested, true);
      return requestPermission();
    } catch (_) {
      return false;
    }
  }

  Future<void> scheduleDailyReminder({
    required ReminderSettings settings,
    required int pendingCount,
  }) async {
    if (!_available) {
      // Best-effort init (may be unavailable in tests / unsupported platforms).
      await initialize();
    }
    if (!_available) return;
    await cancelDailyReminder();
    if (!settings.enabled) return;

    final title = pendingCount > 0
        ? 'Pending train tickets: $pendingCount'
        : 'All camp train tickets booked';
    final body = pendingCount > 0
        ? 'You have $pendingCount pending ticket${pendingCount == 1 ? '' : 's'} to book. Open the app to review.'
        : 'No pending camp travel tickets right now.';

    final scheduled = _nextInstanceOfTime(settings.hour, settings.minute);
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      ),
    );

    try {
      await _plugin.zonedSchedule(
        _dailyReminderId,
        title,
        body,
        scheduled,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (e) {
      debugPrint('Failed to schedule reminder: $e');
    }
  }

  Future<void> showNow({
    required int pendingCount,
  }) async {
    if (!_available) {
      await initialize();
    }
    if (!_available) {
      throw StateError('Notifications are not available on this device.');
    }
    final title = pendingCount > 0
        ? 'Pending train tickets: $pendingCount'
        : 'All camp train tickets booked';
    final body = pendingCount > 0
        ? 'You have $pendingCount pending ticket${pendingCount == 1 ? '' : 's'} to book.'
        : 'No pending camp travel tickets right now.';

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      ),
    );

    await _plugin.show(_dailyReminderId + 1, title, body, details);
  }

  Future<void> cancelDailyReminder() async {
    if (!_available) return;
    try {
      await _plugin.cancel(_dailyReminderId);
    } catch (_) {
      // Ignore.
    }
  }

  tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }
}
