# Local notification plugin fork

Based on `flutter_local_notifications` 17.2.4, upstream tag
`flutter_local_notifications-v17.2.4` (commit `672697cad6cebdbf4d3a805e047477e45190e7f8`),
https://github.com/MaikuB/flutter_local_notifications. Upstream license is in
`LICENSE`. Upstream Darwin symlinks were copied as regular files for Windows
checkout compatibility.

Local Android-only changes:

- `AlarmPlaybackService` plays the device alarm tone through a foreground media
  service for at most 60 seconds per active reminder. An active-playback
  notification is required by Android and offers a separate Stop ringing action.
- Notifications on `ringing_ticket_alarms_v2` start playback. Notification
  actions and cancellation stop the corresponding playback. The existing
  scheduling, boot handling, and Flutter snooze callback remain in the plugin.
- The plugin manifest declares the non-exported playback service and Android's
  foreground media playback permissions.

This is a maintained local fork: review upstream security fixes, Android
changes, and these patches before upgrading. Audio, process lifecycle, multiple
simultaneous alarms, release/R8, reboot and manufacturer restrictions require
real-device regression testing.

`android/src/test` includes local JVM unit tests for per-notification timer
expiry, replacement and cancellation; these do not replace Android device tests.
