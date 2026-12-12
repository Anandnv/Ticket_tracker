# Local notification plugin fork

Based on `flutter_local_notifications` 17.2.4, upstream tag
`flutter_local_notifications-v17.2.4` (commit `672697cad6cebdbf4d3a805e047477e45190e7f8`),
https://github.com/MaikuB/flutter_local_notifications. Upstream license is in
`LICENSE`. Upstream Darwin symlinks were copied as regular files for Windows
checkout compatibility.

Local Android-only changes:

- `AlarmPlaybackService` plays the device alarm tone through a foreground media
  service for at most 60 seconds per active reminder. It uses the same reminder
  notification as the required foreground notification; no second playback card.
- Notifications on `ringing_ticket_alarms_v2` start playback. They remain
  ongoing while ringing, with a dismissal receiver to restore controls if Android
  allows a swipe. Stop/Snooze stop the corresponding playback; a timed-out
  reminder becomes dismissible. Distinct simultaneous reminders keep their own
  notifications, and foreground ownership moves when needed.
- A `cancelScheduledOnly` channel method lets the app refresh future schedules
  without stopping a currently ringing alarm. The existing scheduler, boot
  handling, and Flutter snooze callback otherwise remain in the plugin.
- The plugin manifest declares the non-exported playback service and Android's
  foreground media playback permissions.

This is a maintained local fork: review upstream security fixes, Android
changes, and these patches before upgrading. Audio, process lifecycle, multiple
simultaneous alarms, release/R8, reboot and manufacturer restrictions require
real-device regression testing.

`android/src/test` includes local JVM unit tests for per-notification timer
expiry, replacement and cancellation, and a Robolectric test for restoring
controls after a swipe. These do not replace Android device tests.
