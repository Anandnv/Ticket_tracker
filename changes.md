# Changes

This file tracks changes made on each commit/push/PR for this repository.

## Branch: `arena/f939e282-ticket-tracker`

### 2026-12-11 — Refactor, bug fixes, storage safety, UX improvements, CI

**Commits:** `cf5ab36` (refactor/fixes), `c0a1be8` (changes log update)

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`. Flutter/Dart was not available in the sandbox, so `flutter analyze` / `flutter test` / APK build were **not** executed here. Validate on a machine with Flutter before using for real bookings.

**Push/PR:** Branch pushed to GitHub. PR can be created at https://github.com/Anandnv/Ticket_tracker/pull/new/arena/f939e282-ticket-tracker

#### Code / behavior fixes
- **Split the monolithic `lib/main.dart`** into focused modules:
  - `lib/models.dart` — domain models (`CampVisit`, `TicketLeg`, `CampCity`) + normalization helpers.
  - `lib/route_planner.dart` — ticket leg generation (`buildTicketLegs`) with deterministic ordering.
  - `lib/plan_parser.dart` — tour-plan text parsing (`parseTourPlanDetailed` / `parseTourPlan`) with warnings.
  - `lib/storage.dart` — local persistence, schema versioning, backup/restore, import reconciliation.
  - `lib/main.dart` — Flutter UI (re-exports core APIs for backward-compatible imports).
- **Fixed non-deterministic / confusing leg ordering** for same-date same-doctor legs by preserving generation order as a tie-breaker (prevents between-camp legs from sorting ahead of the outbound leg).
- **Fixed destructive import behavior:** importing a new tour plan now **reconciles** booking marks and edited travel dates against the new legs instead of wiping them. The review dialog warns the user and the app reports how many booked marks were kept/dropped.
- **Fixed silent corrupt-storage reset:** corrupted saved JSON no longer silently falls back to demo data. The app shows a recovery banner with options to copy raw data, restore a backup, load demo data, or start empty.
- **Added storage schema versioning/migration** (`schemaVersion: 2`), backward-compatible reads for old `dates` key, and normalization/migration of legacy leg-ID keys.
- **Normalized doctor names** (trim/collapse whitespace, strip leading `Dr.`, strip trailing possessive `'s`, title-case) so the same doctor is not split into multiple identities by casing/spacing.
- **Normalized dates to date-only** values for calendar-safe comparisons and stable IDs.
- **Improved parser robustness:** supports `TVM`/`Thrissur`/`Trissur`/`Trivandrum` headers (including hospital-name headers), dedupes identical visits, reports unparsed visit lines and missing doctor names as warnings, and detects same-doctor same-day multi-city conflicts.
- **Fixed controller leaks** by disposing `TextEditingController`s used in dialogs.
- **Fixed plan grouping/display:** groups by date+city so same-day different-city visits are not merged under the wrong city label.
- **Visit edit/add dedupe:** editing/adding a visit replaces an identical existing visit instead of creating duplicates.

#### UX improvements
- **Copy pending tickets** to clipboard as a WhatsApp-friendly text summary (overview button, tickets action, app menu).
- **Backup/restore JSON**: copy full state backup to clipboard and restore from pasted JSON.
- **Reset to demo data** (with confirmation) and **start empty** recovery option.
- **Doctor filter** on the ticket checklist, plus pending-only filter.
- **Clearer import review**: shows month label, parse warnings, visit count, and reconciliation warning before applying.
- **Demo-data banner** and **corrupt-data recovery banner**.
- **Safer destructive actions**: clearer confirmation text for removing visits / resetting demo data.
- Shows edited travel-date indicator when a travel date differs from the suggested date.

#### Tests
- Updated `test/itinerary_test.dart` with coverage for:
  - existing route rules (consecutive days, reverse direction, gap > 1 day),
  - same-city consecutive stays (no inter-city ticket),
  - doctor-name normalization,
  - stable leg IDs,
  - parser validation/warnings/dedupe/city-header variants,
  - import reconciliation (keeps matching state, drops stale state).
- Added `test/storage_test.dart` for:
  - fresh demo load,
  - save/load round-trip,
  - corrupt-data handling (no silent demo fallback),
  - backup JSON export/import,
  - legacy payload/key migration.

#### Repo / engineering
- Added GitHub Actions CI workflow: `.github/workflows/flutter_ci.yml` (runs `flutter pub get`, `flutter analyze`, `flutter test` on push/PR).
- Updated `android/app/src/main/AndroidManifest.xml` app label to **"Karunya Travel Desk"** (human-friendly).
- Updated `README.md` build notes to match the actual toolchain/lock reality and the presence of the Android wrapper; kept the full feature/changes README refresh pending user confirmation that the app is working perfectly.
- Updated `BUILD_STATUS.md` to reflect what was/was not validated in this sandbox.
- Updated `pubspec.yaml` SDK constraint to `>=3.6.0 <4.0.0` to align with the modern Flutter APIs used by the code/lock.

#### Files changed (high level)
- `lib/main.dart` (refactored UI + re-exports)
- `lib/models.dart` (new)
- `lib/route_planner.dart` (new)
- `lib/plan_parser.dart` (new)
- `lib/storage.dart` (new)
- `test/itinerary_test.dart` (updated)
- `test/storage_test.dart` (new)
- `test/widget_test.dart` (unchanged functionally; still valid)
- `README.md` (minimal factual corrections; full refresh deferred)
- `BUILD_STATUS.md` (updated)
- `android/app/src/main/AndroidManifest.xml` (label fix)
- `pubspec.yaml` (SDK constraint aligned)
- `.github/workflows/flutter_ci.yml` (new)
- `changes.md` (new)

#### Validation notes
- Not run (Flutter/Dart unavailable in sandbox): `flutter pub get`, `flutter analyze`, `flutter test`, `flutter run`, APK build.
- Performed: static review, Dart source structure/balance checks, and test updates aligned with the new behavior.

### 2026-12-11 — Supabase sync + daily pending-ticket reminders (Android notifications)

**Commits:** `3654bdf` (Supabase sync + reminders), `fc2e2a6` (changes log update)

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker` (push verified). Flutter/Dart was not available in the sandbox, so `flutter pub get` / `flutter analyze` / `flutter test` / APK build were **not** executed here. Supabase project/migrations were applied via Supabase API tools.

#### Supabase (company-owned project setup)
- Created Supabase project `karunya-camp-travel` (ref: `oknfyhpxsytssvnssnpl`, org: `Anandnv's Org` / `vmqipcosvcbxvuradqnv`, region: `ap-south-1`, plan: `free`, status: `ACTIVE_HEALTHY`).
- Applied migrations (also saved in `supabase/migrations/`):
  - `20261211091200_create_visits_and_ticket_statuses.sql` — relational `visits` + `ticket_statuses` tables with RLS (authenticated users).
  - `20261211091300_create_workspace_state.sql` — shared single-row `workspace_state` table used by the app for simple full-state sync (RLS, authenticated users).
  - `20261211091400_enable_realtime_workspace_state.sql` — enabled realtime publication for `workspace_state`.
- Updated auth config for MVP usability: `mailer_autoconfirm = true` (email signups still enabled; no anonymous auth). Role-based access is still a required next hardening step.

#### App code (Flutter)
- Added `lib/supabase_config.dart` with project URL + public anon key (no service-role key committed). Supports `--dart-define` overrides (`SUPABASE_URL`, `SUPABASE_ANON_KEY`).
- Added `lib/supabase_sync.dart`:
  - Supabase init (safe/failure-tolerant), email/password sign-in/sign-up/sign-out.
  - Pull/push shared workspace state (`workspace_state` row `default`).
  - Realtime subscription for cross-device updates.
- Added `lib/notification_service.dart`:
  - Daily local pending-ticket reminder scheduling (timezone-aware, default 9:00 AM Asia/Kolkata fallback).
  - Android notification permission request + “test notification” action.
  - Reminder settings persisted locally (`shared_preferences`).
- Updated `lib/main.dart`:
  - Initializes Supabase + notifications on startup (best-effort; app still works locally).
  - Added cloud sync UI (sign in/out, sync now, sync status).
  - Added daily reminder UI (enable/disable, time picker, test notification).
  - Local changes save to local cache and push to Supabase when signed in; remote realtime updates apply locally.
- Updated `pubspec.yaml` dependencies: `supabase_flutter`, `flutter_local_notifications`, `timezone`, `flutter_timezone`.
- Updated Android config:
  - `AndroidManifest.xml`: INTERNET + POST_NOTIFICATIONS + RECEIVE_BOOT_COMPLETED + VIBRATE permissions; scheduled notification receivers.
  - `android/app/build.gradle.kts`: core library desugaring enabled (required by flutter_local_notifications).

#### Docs / repo
- Updated `README.md` with minimal factual notes about Supabase sync/reminders and Supabase config (full feature/changelog README refresh still deferred until you confirm the app is working perfectly).
- Updated `BUILD_STATUS.md`.

#### Security notes
- Committed config contains only the Supabase **public anon key** (RLS-protected). No Supabase service-role key, no DB password, and no user credentials were committed.
- RLS policies are authenticated-user only (internal shared workspace). Before production, add role-based access, tighter policies, audit logging, and a credential/secret rotation plan.

#### Validation notes
- Not run (Flutter/Dart unavailable in sandbox): `flutter pub get`, `flutter analyze`, `flutter test`, `flutter run`, APK build.
- Supabase-side verification performed: project created, migrations applied, auth config updated.
- Needs on-device validation: sign-up/sign-in, two-device sync, notification permission flow, scheduled reminder delivery, and Android boot/reschedule behavior.

### 2026-12-11 — App icon (butler mascot) created and assigned

**Commit:** `4f4a376`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Changes
- Generated a new app icon (user-selected "butler mascot" style, teal brand background) and saved the master as `assets/icon/app_icon.png`.
- Assigned the icon to Android launcher resources by generating/replacing mipmap icons:
  - `android/app/src/main/res/mipmap-mdpi/ic_launcher.png` (48x48)
  - `android/app/src/main/res/mipmap-hdpi/ic_launcher.png` (72x72)
  - `android/app/src/main/res/mipmap-xhdpi/ic_launcher.png` (96x96)
  - `android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png` (144x144)
  - `android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png` (192x192)

#### Notes
- Legacy launcher PNGs were replaced (works across Android versions). Adaptive-icon XML was not added because the selected artwork is a full-bleed raster icon; adding an adaptive foreground without safe-zone separation could crop badly.
- No Flutter build was run in this sandbox to visually verify the launcher icon on-device/emulator.

### 2026-12-11 — Fix flutter analyze issues reported locally

**Commit:** `0a3907a`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Fixes
- `lib/main.dart`: suppressed bogus `package:flutter/material.dart` deprecation info emitted by Flutter 3.47.0-0.0.pre (not a real Flutter API migration; kept the standard Material import).
- `lib/main.dart`: replaced deprecated `DropdownButtonFormField.value` usages with controlled `InputDecorator` + `DropdownButton` (city picker and doctor filter) to preserve behavior without deprecation warnings.
- `lib/main.dart`: removed unused `previousLegs` variable in import reconciliation path.
- `lib/main.dart`: removed unnecessary string interpolation in pending-ticket copy output.
- `lib/notification_service.dart`: added required `uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime` to `zonedSchedule` for compatibility with the resolved `flutter_local_notifications` API.
- `lib/supabase_sync.dart`: switched `Supabase.initialize` from deprecated `anonKey` parameter to `publishableKey`.
- `pubspec.yaml`: adjusted `flutter_local_notifications` constraint to `^17.2.0` to match the API used.

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). Fixes were applied based on the user's local `flutter analyze` output.

### 2026-12-11 — Fix pub dependency conflict (timezone vs flutter_local_notifications)

**Commit:** `2431acd`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Fix
- Lowered `timezone` from `^0.10.0` to `^0.9.4` to resolve conflict with `flutter_local_notifications ^17.2.0` (which requires `timezone ^0.9.0`).

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). User should re-run `flutter pub get`.

### 2026-12-11 — Fix failing itinerary/reconcile tests

**Commit:** `e81163b`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Fix
- Corrected `test/itinerary_test.dart` expectations that wrongly assumed a single camp visit produces 1 ticket leg.
  - A single visit correctly produces 2 legs (outbound + return), so the "stable leg IDs" test now asserts both IDs.
  - Reconcile tests now account for the return leg being dropped when a trip continues to a next-day camp, and for 2 dropped legs when a visit date changes.

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). User should re-run `flutter test` locally.

### 2026-12-11 — Fix Android build failure caused by flutter_timezone

**Commit:** `6a78f39`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Fix
- Removed `flutter_timezone` dependency (caused Kotlin/Java JVM target mismatch on the user's Flutter/Android toolchain).
- `lib/notification_service.dart` now uses `Asia/Kolkata` directly for reminder scheduling (appropriate for this Kerala/India deployment) and no longer depends on `flutter_timezone`.

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). User should re-run `flutter pub get` and `flutter run`.

### 2026-12-12 — Ask notification permission on first app open

**Commit:** `b00c989`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Change
- Added first-launch permission request for Android notifications (`POST_NOTIFICATIONS`) when the app opens.
- Permission request is remembered (one-time prompt flag in local storage); later launches only refresh current permission status.

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). User should verify on Android device/emulator.

### 2026-12-12 — Branded loading animation

**Commit:** `f74316f`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Change
- Replaced the plain loading spinner with a branded animated loading screen (teal gradient, app icon, app name/subtitle, animated fade/slide entrance, progress indicator).
- Added `assets/icon/app_icon.png` to Flutter assets in `pubspec.yaml`.

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). User should verify on device/emulator.

### 2026-12-12 — Per-ticket reminder/notification editor

**Commit:** `32ad37e`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Change
- Added per-ticket reminder support (add/edit/remove) for pending tickets.
- Tap a ticket card (or the alarm icon) to set a reminder date/time for that specific ticket.
- Ticket reminders are stored locally on-device, scheduled as local notifications, cancelled when booked/removed, and rescheduled on app startup.
- Ticket cards now show a reminder indicator when a reminder is set.

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). User should verify notification permission, scheduling, and reminder delivery on Android device/emulator.

### 2026-12-12 — README updated (app working perfectly)

**Commit:** `066a858`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Change
- Rewrote `README.md` with full feature list, setup/build instructions, Supabase config notes, notification/permission details, project structure, validation checklist, and known limitations.
- Updated to reflect the current working prototype state confirmed by the user.

### 2026-12-12 — Fix analyze warnings in notification permission flow

**Commit:** `104cff7`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Fix
- Awaited returned Futures inside `requestPermissionIfFirstLaunch()` try/catch to resolve `unawaited_return_in_try_block` warnings.

### 2026-12-12 — Fix scheduled notifications not firing

**Commit:** `d7ddff0`

**Status:** Committed and pushed to `origin/arena/f939e282-ticket-tracker`.

#### Fix
- Added `SCHEDULE_EXACT_ALARM` (and `WAKE_LOCK`) Android permissions for time-based reminders.
- Switched scheduled reminders to `exactAllowWhileIdle` when exact alarms are allowed, with fallback to inexact mode.
- Added exact-alarm permission request on app startup and when enabling/saving reminders.
- Kept immediate test notification behavior unchanged.

#### Validation
- Not run in this sandbox (Flutter/Dart unavailable). User should rebuild app and verify on Android device/emulator (Android 14 requires allowing Alarms & reminders for exact scheduling).

### Reminder scheduling diagnostics

- Added debug-only diagnostics for exact-alarm permission checks, requested scheduling mode, scheduled time and timezone, past reminder rejection, and inexact fallback. No ticket names or routes are logged.
- These logs are diagnostic only; they do not change reminder scheduling or establish that a notification was delivered.
- Validation: `git diff --check` passed. Flutter/Dart and a physical Android device were unavailable in the sandbox; device verification is still required.

### Try Android alarm-clock scheduling for reminders

- Prefer Android alarm-clock scheduling for daily and per-ticket reminders when exact-alarm access is available, following the user's OnePlus timing reports. This may add an alarm icon or appear as the next system alarm.
- Fall back to exact-while-idle and then inexact scheduling if the preferred mode fails; debug diagnostics identify the mode accepted. An accepted scheduling request does not guarantee on-time delivery.
- Added unit tests for the scheduling fallback order and failure reporting, and documented the visible system behavior and timezone.
- Validation: Flutter/Dart and a physical Android device are unavailable in the sandbox, so analyzer, tests, and delivery timing still require local verification.

### Harden the plan import dialog lifecycle

- Moved the plan import text controller into a stateful dialog so it is disposed when the dialog is actually removed, rather than immediately when it starts closing. This addresses a potential lifecycle error when cancelling or opening the review dialog.
- Made the import content scrollable and display parsing errors within the dialog; added widget tests for cancel, review, and correcting invalid input.
- The reported Flutter `_dependents.isEmpty` assertion has not been reproduced here; a full exception trace and device confirmation are still needed if it persists. Flutter/Dart are unavailable in this sandbox, so the new tests and analyzer were not run here.

### Harden the add/edit visit dialog lifecycle

- Moved the doctor-name controller into the add/edit visit dialog so it remains alive until the dialog route is removed. The date picker now checks that its dialog is still mounted before updating state, and the form can scroll when space is limited.
- Added widget tests for adding Dr. Anand, preserving the 13 December 2026 visit date, picking a date, and cancelling. Existing visit reconciliation and persistence logic are unchanged.
- The reported Flutter `_dependents.isEmpty` assertion has not been reproduced in the sandbox; this change addresses a potential lifecycle issue, not a confirmed root cause. Flutter/Dart and a device are unavailable here, so the tests and analyzer still need to be run locally.

### Add manual doctors, visit places and ticket routes

- Added free-text doctor, visit date, From and To / visiting place to manually added visits, with an optional return ticket. Return dates initially match the visit date and remain editable on the ticket. Existing imported/legacy visits retain their automatic route rules; manual routes are independent.
- Stored the new fields in local schema v3, JSON backups and the shared workspace payload. Older backups and existing automatic ticket IDs continue to be read. Added input validation, clearer route display, and tests for routing, IDs, storage, sync encoding and the editor.
- Important: older app versions do not understand custom routes and can overwrite shared state. Update every synced device and export a backup before using this feature.
- Validation: Dart syntax parsed with tree-sitter and `git diff --check` passed. Flutter/Dart SDK and real devices were unavailable in the sandbox; analyzer, unit/widget tests, backup, and multi-device sync require local verification.

### Handle Material import notices in newer Flutter SDKs

- Applied the same targeted `deprecated_member_use` suppression already used in `main.dart` to the two dialog files and their widget tests. This retains compatibility with the existing Flutter SDK and dependencies; it does not migrate the app to `material_ui`.
- Validation: `git diff --check` passed. Flutter is not installed in this sandbox, so `flutter analyze` and tests must be run locally.

### Accept plural monthly visit headings

- Extended tour-plan parsing to accept both singular and plural headings, with or without a colon, including `VISITS : OCTOBER 2026`. Short invalid month names now produce a readable format error instead of a range error.
- Added a regression fixture based on the supplied October plan, checking all 19 doctor visits and the import-dialog review, plus tests for heading variations and legacy compatibility.
- Validation: a local regex sanity check matched the supplied heading, nine visit rows and 19 doctor occurrences; `git diff --check` passed. Flutter/Dart are unavailable in this sandbox, so the actual parser and widget tests still need to run locally.

### Import visits without requiring headings

- Reworked tour-plan import to extract dates and doctors from visit rows without requiring a month/year heading or a city heading. Existing optional TVM/Thrissur labels still provide context; rows with no identifiable location remain unresolved instead of being discarded.
- Added an intermediate import step that asks for a missing/ambiguous year or month and a location for each unresolved doctor visit. Unknown places can use a user-entered From/To route and optional return. Existing review and explicit replacement confirmation remain in place.
- Preserve per-row dates, detect invalid calendar dates instead of rolling them forward, and avoid inheriting a previous city across an unknown location section. Added parser and widget tests for missing headings, per-visit choices, custom locations, mixed dates and the earlier October plan.
- Validation: Dart syntax parsed with tree-sitter; Python regex sanity check matched all 19 doctor occurrences in the supplied example; `git diff --check` passed. Flutter/Dart and a device are unavailable in this sandbox, so the actual tests, analyzer, import UI and sync require local verification.

### Fix month-selection widget test

- Scroll the month dropdown to December before selecting it in the import widget test, so the test does not assume an off-screen dropdown item has already been built.
- Flutter/Dart are unavailable in this sandbox; the widget test and full suite require CI or local verification.
- Follow-up: use an unrestricted finder while scrolling, since `.last` itself can throw when December has not yet been built.

### Alarm-style daily and ticket reminders

- Updated both daily and per-ticket Android reminders to request the system alarm tone, alarm audio usage and a repeating notification sound, with Stop and 10-minute Snooze notification actions. The test button uses the same alarm channel.
- Snoozes use separate schedule IDs so they do not overwrite the next recurring daily reminder; disabling/removing reminders, booking a ticket (including after cloud updates) or explicitly editing its time cancels the corresponding snooze. The notification action receiver works without opening the app UI and attempts a visible warning if snooze scheduling fails.
- Use a new Android notification channel so earlier channel sound settings do not silently prevent the change. Updated reminder UI and README with settings and limitations. This is alarm-style notification behavior, not a guaranteed full-screen clock alarm; Android sound, exact timing, repetition, background actions and reboot behavior depend on the device and settings.
- Validation in this sandbox: Dart syntax and Android manifest XML checks only; Flutter/Dart and an Android device are unavailable. Analyzer, tests, both reminder types, test alarm, Stop/Snooze, lock screen, app-closed, reboot and OnePlus/ColorOS behavior must be verified before relying on the alarms.

### Analyzer cleanup

- Removed the redundant `dart:typed_data` import from the reminder service; Flutter's foundation library already exports the required type.
- Flutter is unavailable in this sandbox, so rerun `flutter analyze` and `flutter test` locally to verify.

### Investigate scheduled reminders in release builds

- Added release R8/Gson keep rules for notification model fields, Gson adapters and TypeToken signatures, and retained the launcher icon used by notification lookup. Registered the rules in the Android release build. These address a documented release-shrinking risk for `flutter_local_notifications`; they are a possible fix, not a confirmed diagnosis of this device's failure.
- Enabled non-sensitive scheduling diagnostics in release logs and log refresh errors that were previously swallowed, to distinguish scheduling rejection from a later Android delivery problem. Acceptance by Android does not itself prove delivery.
- Validation: parsed Dart syntax and Android resource XML and reviewed the plugin's release guidance. Flutter, Android SDK and device are unavailable here; a fresh release APK and actual daily/ticket reminders, stop/snooze and reboot behavior still require testing.

### Keep alarm playback independent of the notification drawer

- Replaced the repeated notification sound with Android foreground-service alarm playback, so opening the notification shade or receiving another notification should not itself stop the sound. Each alarm stops after the user's selected one-minute limit; Stop and Snooze stop that alarm sooner. A separate system-required active-playback notification provides an additional Stop ringing action.
- Preserved the existing scheduling and snooze mechanisms using an Android-only patch to a local, BSD-licensed `flutter_local_notifications` 17.2.4 fork. Added foreground-media permissions, a silent new reminder channel, release-compatible plugin source and fork maintenance notes. The service attempts to show a warning if Android prevents playback.
- The timeout, service lifecycle and audio controls are **not device-verified**: Android, phone settings, other audio/calls, and foreground-service restrictions may still interrupt or block playback. Open the updated app to refresh old schedules and test both reminder types, snooze, multiple alarms, release builds and reboot before relying on them.
- Added JVM timer regression tests for the one-minute limit, overlapping alarms and cancellation. Validation in this sandbox is limited to syntax/XML/static checks; Flutter, Android SDK and a device are unavailable, so the build, tests and real-device behavior could not be run.

### Keep ringing alarm controls in one notification

- The Android playback service now uses the reminder's own notification as its foreground notification, removing the second playback card. Stop and Snooze remain on that single card for each distinct reminder.
- Mark active reminder notifications ongoing and non-auto-cancelling; if Android permits a swipe, a non-exported receiver attempts to restore the controls while that alarm is still ringing. At the one-minute timeout the sound stops and the reminder can be dismissed normally. Distinct overlapping reminders retain separate controls and foreground ownership transfers between them.
- Refreshing a future schedule now cancels only its pending Android alarm rather than dismissing a currently ringing notification. Disabling, editing or booking a reminder still cancels it intentionally.
- Updated documentation and Dart notification configuration tests, and added a Robolectric test for restoring controls after a swipe. Validation here is limited to static syntax, XML and diff checks: Flutter, Android SDK and a device are unavailable. Notification dismissal and foreground-service behavior vary by Android/OEM and must be verified on the actual phone, including swiping, Stop, Snooze, timeout, simultaneous alarms and release/reboot behavior.

### Start with an empty plan and add an explicit clear action

- Removed the built-in December doctor/route data and demo reset. Fresh installs begin empty; existing saved plans are not reset on upgrade. Added a confirmation-based **Clear plan** action with a backup warning and clear signed-in versus signed-out cloud effects.
- Save an actual empty state, attempt to cancel local ticket reminders and snoozes without changing daily reminder preferences, and report cancellation or sync failures. If the shared workspace is empty and local data exists, ask before applying it instead of silently pushing the old plan back; handle both pulls and realtime updates. Old app versions and concurrent last-write-wins edits can still restore stale data, so update all devices and back up first.
- Updated empty-state UI, documentation and regression tests. Validation in this environment: static Dart syntax parsing and diff checks only. Flutter/Dart and an Android device are unavailable; analyzer, tests, cloud conflict/reset behavior and reminder cancellation still require local/device verification.
