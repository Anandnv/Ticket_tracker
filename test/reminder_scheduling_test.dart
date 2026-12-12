import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/notification_service.dart';

void main() {
  test('ringing reminders use the alarm channel and offer stop and snooze', () {
    final details = ringingReminderDetails().android!;
    expect(details.channelId, 'ringing_ticket_alarms_v1');
    expect(details.category, AndroidNotificationCategory.alarm);
    expect(details.audioAttributesUsage, AudioAttributesUsage.alarm);
    expect(details.sound, isA<UriAndroidNotificationSound>());
    expect(details.sound!.sound, 'content://settings/system/alarm_alert');
    expect(details.additionalFlags, contains(4));
    expect(details.actions!.map((action) => action.title), ['Stop', 'Snooze 10 min']);
  });

  group('reminder scheduling fallback', () {
    test('uses alarm-clock mode when accepted', () async {
      final attempts = <AndroidScheduleMode>[];
      final accepted = await scheduleReminderWithFallback(
        preferredMode: AndroidScheduleMode.alarmClock,
        schedule: (mode) async => attempts.add(mode),
      );

      expect(accepted, AndroidScheduleMode.alarmClock);
      expect(attempts, [AndroidScheduleMode.alarmClock]);
    });

    test('tries exact idle mode when alarm-clock mode fails', () async {
      final attempts = <AndroidScheduleMode>[];
      final failures = <AndroidScheduleMode>[];
      final accepted = await scheduleReminderWithFallback(
        preferredMode: AndroidScheduleMode.alarmClock,
        schedule: (mode) async {
          attempts.add(mode);
          if (mode == AndroidScheduleMode.alarmClock) {
            throw StateError('alarm-clock mode unavailable');
          }
        },
        onFailure: (mode, error) => failures.add(mode),
      );

      expect(accepted, AndroidScheduleMode.exactAllowWhileIdle);
      expect(attempts, [
        AndroidScheduleMode.alarmClock,
        AndroidScheduleMode.exactAllowWhileIdle,
      ]);
      expect(failures, [AndroidScheduleMode.alarmClock]);
    });

    test('falls back to inexact mode if both exact modes fail', () async {
      final attempts = <AndroidScheduleMode>[];
      final accepted = await scheduleReminderWithFallback(
        preferredMode: AndroidScheduleMode.alarmClock,
        schedule: (mode) async {
          attempts.add(mode);
          if (mode != AndroidScheduleMode.inexactAllowWhileIdle) {
            throw StateError('exact mode unavailable');
          }
        },
      );

      expect(accepted, AndroidScheduleMode.inexactAllowWhileIdle);
      expect(attempts, [
        AndroidScheduleMode.alarmClock,
        AndroidScheduleMode.exactAllowWhileIdle,
        AndroidScheduleMode.inexactAllowWhileIdle,
      ]);
    });

    test('does not attempt exact modes when the preferred mode is inexact', () async {
      final attempts = <AndroidScheduleMode>[];
      final accepted = await scheduleReminderWithFallback(
        preferredMode: AndroidScheduleMode.inexactAllowWhileIdle,
        schedule: (mode) async => attempts.add(mode),
      );

      expect(accepted, AndroidScheduleMode.inexactAllowWhileIdle);
      expect(attempts, [AndroidScheduleMode.inexactAllowWhileIdle]);
    });

    test('reports failures and propagates the final error', () async {
      final failures = <AndroidScheduleMode>[];
      await expectLater(
        scheduleReminderWithFallback(
          preferredMode: AndroidScheduleMode.alarmClock,
          schedule: (mode) async => throw StateError('unavailable'),
          onFailure: (mode, error) => failures.add(mode),
        ),
        throwsA(isA<StateError>()),
      );
      expect(failures, [
        AndroidScheduleMode.alarmClock,
        AndroidScheduleMode.exactAllowWhileIdle,
        AndroidScheduleMode.inexactAllowWhileIdle,
      ]);
    });
  });
}
