import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

// The Android fork plays the alarm independently in a foreground service.
// A new silent channel prevents the old notification sound playing over it.
const _alarmChannelId = 'ringing_ticket_alarms_v2';
const _snoozeAction = 'snooze_10_minutes';
const _stopAction = 'stop_alarm';
const _snoozeOffset = 100000;

@visibleForTesting
NotificationDetails ringingReminderDetails() => NotificationDetails(
      android: AndroidNotificationDetails(
        _alarmChannelId,
        'Ringing travel reminders',
        channelDescription: 'Alarm sounds for daily and ticket reminders.',
        importance: Importance.max,
        priority: Priority.max,
        icon: '@mipmap/ic_launcher',
        category: AndroidNotificationCategory.alarm,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        playSound: false,
        ongoing: true,
        autoCancel: false,
        actions: const [
          AndroidNotificationAction(_stopAction, 'Stop'),
          AndroidNotificationAction(_snoozeAction, 'Snooze 10 min'),
        ],
      ),
    );

String _alarmPayload(int originalId, String title, String body) => jsonEncode({
      'id': originalId,
      'title': title,
      'body': body,
    });

/// Notification actions can run in a background Flutter engine when the app
/// is not open. The plugin cancels the currently sounding notification first.
@pragma('vm:entry-point')
void reminderActionBackground(NotificationResponse response) {
  _handleReminderAction(response);
}

Future<void> _handleReminderAction(NotificationResponse response) async {
  if (response.actionId != _snoozeAction || response.payload == null) return;
  try {
    final payload = jsonDecode(response.payload!);
    if (payload is! Map || payload['id'] is! int ||
        payload['title'] is! String || payload['body'] is! String) {
      throw const FormatException('Invalid reminder payload');
    }
    final id = payload['id'] as int;
    // Snoozes use a separate ID, so the next daily alarm remains scheduled.
    final plugin = FlutterLocalNotificationsPlugin();
    tz.initializeTimeZones();
    final when = tz.TZDateTime.now(tz.UTC).add(const Duration(minutes: 10));
    final android = plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    var exact = false;
    try {
      exact = await android?.canScheduleExactNotifications() ?? false;
    } catch (error) {
      debugPrint('Could not check exact alarm access for snooze: $error');
    }
    await scheduleReminderWithFallback(
      preferredMode: exact ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.inexactAllowWhileIdle,
      schedule: (mode) => plugin.zonedSchedule(
        id + _snoozeOffset,
        payload['title'] as String,
        payload['body'] as String,
        when,
        ringingReminderDetails(),
        payload: response.payload,
        androidScheduleMode: mode,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      ),
      onFailure: (mode, error) => debugPrint('Failed to schedule snooze ($mode): $error'),
    );
  } catch (error) {
    debugPrint('Could not snooze reminder: $error');
    // The action has already dismissed the alarm. Leave a visible warning
    // instead of silently implying that another reminder was scheduled.
    try {
      await FlutterLocalNotificationsPlugin().show(
        response.id ?? 1002,
        'Could not snooze reminder',
        'Open the app and set another reminder.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'reminder_errors_v1',
            'Reminder errors',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
        ),
      );
    } catch (warningError) {
      debugPrint('Could not display snooze error: $warningError');
    }
  }
}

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

class TicketReminder {
  const TicketReminder({required this.enabled, required this.scheduledAt});

  final bool enabled;
  final DateTime scheduledAt;

  TicketReminder copyWith({bool? enabled, DateTime? scheduledAt}) {
    return TicketReminder(
      enabled: enabled ?? this.enabled,
      scheduledAt: scheduledAt ?? this.scheduledAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'scheduledAt': scheduledAt.toIso8601String(),
      };

  static TicketReminder? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final scheduledAt = DateTime.tryParse((raw['scheduledAt'] ?? '').toString());
    if (scheduledAt == null) return null;
    return TicketReminder(
      enabled: raw['enabled'] == true,
      scheduledAt: scheduledAt,
    );
  }
}

/// Tries Android's alarm-clock mode first, then less precise alternatives.
///
/// The callback returns when the operating system accepts the scheduling
/// request; this does not prove the notification will be delivered on time.
@visibleForTesting
Future<AndroidScheduleMode> scheduleReminderWithFallback({
  required AndroidScheduleMode preferredMode,
  required Future<void> Function(AndroidScheduleMode mode) schedule,
  void Function(AndroidScheduleMode mode, Object error)? onFailure,
}) async {
  final modes = preferredMode == AndroidScheduleMode.alarmClock
      ? <AndroidScheduleMode>[
          AndroidScheduleMode.alarmClock,
          AndroidScheduleMode.exactAllowWhileIdle,
          AndroidScheduleMode.inexactAllowWhileIdle,
        ]
      : <AndroidScheduleMode>[preferredMode];

  for (final mode in modes) {
    try {
      await schedule(mode);
      return mode;
    } catch (error) {
      onFailure?.call(mode, error);
      if (mode == modes.last) rethrow;
    }
  }
  throw StateError('No reminder scheduling mode was available.');
}

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const int _dailyReminderId = 1001;

  static const String _kEnabled = 'reminder.enabled';
  static const String _kHour = 'reminder.hour';
  static const String _kMinute = 'reminder.minute';
  static const String _kPermissionRequested = 'permissions.requested.v1';
  static const String _kTicketReminders = 'reminders.tickets.v1';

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
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: _handleReminderAction,
        onDidReceiveBackgroundNotificationResponse: reminderActionBackground,
      );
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

  Future<bool> requestExactAlarmPermission() async {
    if (!_available) {
      await initialize();
    }
    if (!_available) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    try {
      final canExact = await android.canScheduleExactNotifications() ?? false;
      if (canExact) return true;
      final granted = await android.requestExactAlarmsPermission() ?? false;
      return granted;
    } catch (_) {
      return false;
    }
  }

  void _logScheduleDiagnostic(String message) {
    // Keep scheduling diagnostics in release logs as well: an accepted request
    // is not proof that Android delivered the reminder at the intended time.
    debugPrint('Reminder diagnostics: $message');
  }

  Future<AndroidScheduleMode> _preferredAndroidScheduleMode() async {
    if (!_available) {
      _logScheduleDiagnostic('Notification service unavailable; using inexact mode.');
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) {
      _logScheduleDiagnostic('Android notification implementation unavailable; using inexact mode.');
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
    try {
      final canExact = await android.canScheduleExactNotifications();
      _logScheduleDiagnostic('Exact alarm permission check: $canExact');
      if (canExact == true) return AndroidScheduleMode.alarmClock;
    } catch (e) {
      _logScheduleDiagnostic('Exact alarm permission check failed: $e');
    }
    return AndroidScheduleMode.inexactAllowWhileIdle;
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
        return await areNotificationsEnabled();
      }
      await prefs.setBool(_kPermissionRequested, true);
      return await requestPermission();
    } catch (_) {
      return false;
    }
  }

  /// Remove a pending occurrence without silencing an alarm already ringing.
  Future<void> _cancelScheduledOnly(int id) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      const channel = MethodChannel('dexterous.com/flutter/local_notifications');
      await channel.invokeMethod<void>('cancelScheduledOnly', id);
    } else {
      await _plugin.cancel(id);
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
    if (!settings.enabled) {
      await cancelDailyReminder();
      return;
    }
    // Replacing the next daily occurrence must not silence a ringing alarm
    // or cancel a separately scheduled snooze.
    await _cancelScheduledOnly(_dailyReminderId);

    final title = pendingCount > 0
        ? 'Pending train tickets: $pendingCount'
        : 'All camp train tickets booked';
    final body = pendingCount > 0
        ? 'You have $pendingCount pending ticket${pendingCount == 1 ? '' : 's'} to book. Open the app to review.'
        : 'No pending camp travel tickets right now.';

    final scheduled = _nextInstanceOfTime(settings.hour, settings.minute);
    final details = ringingReminderDetails();

    final scheduleMode = await _preferredAndroidScheduleMode();
    _logScheduleDiagnostic('Daily reminder requested for $scheduled (${tz.local.name}), preferred mode: $scheduleMode');
    try {
      final acceptedMode = await scheduleReminderWithFallback(
        preferredMode: scheduleMode,
        schedule: (mode) => _plugin.zonedSchedule(
          _dailyReminderId,
          title,
          body,
          scheduled,
          details,
          payload: _alarmPayload(_dailyReminderId, title, body),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
        ),
        onFailure: (mode, error) =>
            debugPrint('Failed to schedule daily reminder ($mode): $error'),
      );
      _logScheduleDiagnostic('Daily reminder scheduling request accepted: $acceptedMode');
    } catch (_) {
      // Failure is logged above; leave the saved settings intact for retry.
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

    final details = ringingReminderDetails();

    await _plugin.show(
      _dailyReminderId + 1, title, body, details,
      payload: _alarmPayload(_dailyReminderId + 1, title, body),
    );
  }

  Future<void> cancelDailyReminder() async {
    if (!_available) return;
    try {
      await _plugin.cancel(_dailyReminderId);
      await _plugin.cancel(_dailyReminderId + _snoozeOffset);
    } catch (_) {
      // Ignore.
    }
  }

  int _ticketNotificationId(String legId) {
    var hash = 0;
    for (final code in legId.codeUnits) {
      hash = ((hash * 31) + code) & 0x7fffffff;
    }
    return 20000 + (hash % 30000);
  }

  Future<Map<String, TicketReminder>> loadTicketReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kTicketReminders);
    if (raw == null || raw.isEmpty) return <String, TicketReminder>{};
    try {
      final map = <String, TicketReminder>{};
      final dynamic json = jsonDecode(raw);
      if (json is Map) {
        for (final entry in json.entries) {
          final reminder = TicketReminder.fromJson(entry.value);
          if (reminder != null) {
            map[entry.key.toString()] = reminder;
          }
        }
      }
      return map;
    } catch (_) {
      return <String, TicketReminder>{};
    }
  }

  Future<void> saveTicketReminders(Map<String, TicketReminder> reminders) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = <String, dynamic>{
      for (final entry in reminders.entries) entry.key: entry.value.toJson(),
    };
    final saved = await prefs.setString(_kTicketReminders, _encodeJson(payload));
    if (!saved) throw StateError('Could not save ticket reminders on this device.');
  }

  String _encodeJson(Object value) => const JsonEncoder().convert(value);

  Future<void> scheduleTicketReminder({
    required String legId,
    required String doctorName,
    required String route,
    required DateTime travelDate,
    required TicketReminder reminder,
  }) async {
    if (!_available) {
      await initialize();
    }
    if (!_available) return;
    final id = _ticketNotificationId(legId);
    if (!reminder.enabled) {
      await cancelTicketReminder(legId);
      return;
    }
    await _cancelScheduledOnly(id);

    final scheduled = tz.TZDateTime(
      tz.local,
      reminder.scheduledAt.year,
      reminder.scheduledAt.month,
      reminder.scheduledAt.day,
      reminder.scheduledAt.hour,
      reminder.scheduledAt.minute,
    );
    if (!scheduled.isAfter(tz.TZDateTime.now(tz.local))) {
      // Don't schedule past reminders; keep the saved setting for user visibility.
      _logScheduleDiagnostic('Ticket reminder not scheduled: $scheduled is in the past (${tz.local.name}).');
      return;
    }

    final details = ringingReminderDetails();

    final title = 'Ticket reminder: $doctorName';
    final body = '$route on ${travelDate.day}/${travelDate.month}/${travelDate.year} is still pending booking.';
    final scheduleMode = await _preferredAndroidScheduleMode();
    _logScheduleDiagnostic('Ticket reminder requested for $scheduled (${tz.local.name}), preferred mode: $scheduleMode');
    try {
      final acceptedMode = await scheduleReminderWithFallback(
        preferredMode: scheduleMode,
        schedule: (mode) => _plugin.zonedSchedule(
          id,
          title,
          body,
          scheduled,
          details,
          payload: _alarmPayload(id, title, body),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        ),
        onFailure: (mode, error) =>
            debugPrint('Failed to schedule ticket reminder ($mode): $error'),
      );
      _logScheduleDiagnostic('Ticket reminder scheduling request accepted: $acceptedMode');
    } catch (_) {
      // Failure is logged above; leave the saved reminder intact for retry.
    }
  }

  Future<void> cancelTicketReminder(String legId, {bool strict = false}) async {
    if (!_available && strict) await initialize();
    if (!_available) {
      if (strict) throw StateError('Notifications are unavailable.');
      return;
    }
    try {
      final id = _ticketNotificationId(legId);
      await _plugin.cancel(id);
      await _plugin.cancel(id + _snoozeOffset);
    } catch (_) {
      if (strict) rethrow;
      // Other refreshes are best effort.
    }
  }

  Future<void> syncTicketReminders({
    required List<Map<String, String>> pendingTickets,
    required Map<String, TicketReminder> reminders,
  }) async {
    // Re-schedule enabled reminders for still-pending tickets.
    for (final entry in reminders.entries) {
      final ticket = pendingTickets.where((t) => t['legId'] == entry.key).toList();
      if (ticket.isEmpty) {
        await cancelTicketReminder(entry.key);
        continue;
      }
      final t = ticket.first;
      final travelDate = DateTime.tryParse(t['travelDate'] ?? '') ?? DateTime.now();
      await scheduleTicketReminder(
        legId: entry.key,
        doctorName: t['doctor'] ?? 'Doctor',
        route: t['route'] ?? 'Ticket',
        travelDate: travelDate,
        reminder: entry.value,
      );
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
