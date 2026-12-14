# Karunya Camp Travel Desk

Android Flutter app for managing train-ticket booking work for **Karunya Hrudayalaya** and **Swizton Medcare** camp visits.

It helps staff track doctor camp visits, generate the required Tirur/TCR/TVC train-ticket legs, mark tickets booked, share the latest plan across devices with Supabase, and receive reminder notifications for pending tickets.

## Status

**Prototype; device verification is ongoing.**

Core workflow, Supabase sync, local reminders, and per-ticket reminders are implemented. Before production rollout, complete role-based access hardening, backup/retention policy, audit logging, and release QA/signing.

## Features

### Tour plan & visits
- Fresh installations start with an empty plan. Previously saved plans remain in place until changed by the user or normal cloud sync.
- Choose **Import plan** to enter tour plan text, then **Review import** to review parsed visits; headings are optional. Dates and doctor names can be on each line. When a year or month is missing, the app asks for it; it asks separately for each unknown visit location. Recognized TVM/Thrissur labels remain optional context.
- After **Use this plan**, if visits already exist, explicitly choose **Keep old plans + add new** (recommended) or **Replace old plans with new** (destructive). Keep retains every existing visit across all months, including the imported month, adds new visits, and skips exact duplicates while keeping the existing copy. Different places for the same doctor and date are kept with a warning. Replace removes **all** existing visits across **all** months and uses only the imported plan. The choice shows the removal count and warns if booked ticket marks or edited dates would disappear; **Go back** returns to review and dismissal applies nothing. With no existing visits, the choice is skipped and Use this plan applies the import directly.
- For an unknown location, choose Thrissur/Trivandrum or enter a custom From and To / visiting place with an optional return ticket. Numeric dates use day/month/year; two-digit years are interpreted as 2000–2099.
- Add, edit, and delete visits manually. **Add visit** adds to the current plan without deleting unrelated visits. Enter a doctor, visit date, From location and To / visiting place; choose whether to add a return ticket.
- Manual visits create the entered one-way route plus an optional return. The return date defaults to the visit date and can be changed on the ticket. Manual routes remain separate from automatically generated imported routes.
- Duplicate-visit detection and parser warnings (unparsed lines / conflicts) during import.
- Import supports rows such as `October 1 2026 TVM - Dr. Tahsin` or `13/12/26 - Dr. Anand`. Under a heading such as `December 2026`, day-only rows like `14 dr.Anand, dr.sandeep` also work; a dash or colon after the day is optional. The local parser runs first; an optional authenticated AI interpretation can help with inconsistent WhatsApp formats. Ambiguous doctors, dates and locations require confirmation. Check every visit and warning before applying a plan.
- Visit list grouped by date and city.

### Ticket generation (route engine)
- Generates ticket legs per doctor from camp visits. The rules below apply to imported and legacy automatic visits; manual routes use the locations entered by the user.
- Stations:
  - **Tirur** = `TIR` (home/origin/return)
  - **Thrissur** = `TCR`
  - **Trivandrum / TVM** = `TVC`
- Rules:
  - Visits are sorted by date per doctor.
  - Consecutive-day visits are treated as one continuous trip.
  - If the next visit is more than one day later, the trip returns to Tirur and the next trip starts from Tirur.
  - Every trip ends with a return to Tirur.
  - Same-station consecutive stays do not create unnecessary inter-city tickets.
- Suggested travel dates are generated (editable). Camp dates are not treated as confirmed train departure times.

### Ticket workflow
- Ticket checklist with **Pending/Booked** status.
- Mark ticket as booked / undo.
- Edit suggested travel date per ticket.
- Pending-only filter and doctor filter.
- Copy pending-ticket summary to clipboard (WhatsApp-friendly).
- Per-ticket reminder/notification: tap a ticket (or alarm icon) to add/edit/remove a reminder date/time.

### Reminders & notifications
- Requests notification permission on first app launch (Android).
- Daily pending-ticket reminders (configurable time; enable/disable; test alarm) and per-ticket reminders (stored on-device, rescheduled on startup, cancelled when booked/removed).
- On Android, both use a foreground playback service with the system alarm tone, independent of notification audio. Each ringing reminder uses one ongoing notification with Stop and 10-minute Snooze. On devices that allow it to be swiped, the app attempts to restore its controls while the alarm is ringing. Sound stops after one minute or when stopped; after the timeout the notification may be dismissed normally. This is not a full-screen clock app; Android or device policies can still interrupt sound, block playback or affect notification display.
- Android notification receivers support scheduled reminders and reboot rescheduling. The app prefers alarm-clock scheduling with exact-alarm access; if that fails it falls back to exact-while-idle and then inexact. Snooze may be delayed without exact-alarm access. If snooze scheduling fails, the app attempts to show a warning notification. Release builds include R8/Gson and notification-icon keep rules for scheduled notifications; scheduling diagnostics are written to device logs in release as well as debug builds.
- Open the app after updating so existing schedules are refreshed. Allow notifications and Alarms & reminders access, check the alarm volume and the **Ringing travel reminders** notification channel, then test both reminder types, Stop, Snooze and swiping with the screen locked and the app closed. Silent/Do Not Disturb, battery controls and manufacturer policies may affect behavior; do not rely on delivery until tested on the device.

### Cloud sync (Supabase)
- Email/password sign-in (Supabase Auth).
- Shared workspace sync across devices using Supabase `workspace_state` table.
- Realtime subscription for remote updates.
- Local cache remains available offline (`shared_preferences`).
- **Update every synced device before adding custom routes or clearing a shared plan.** Older app versions cannot read custom routes correctly and may repopulate an empty workspace with stale data. Export a backup first.
- Local edits are saved and pushed when signed in; shared updates are applied locally. An existing empty shared plan is distinct from a missing workspace. If it conflicts with a nonempty local plan, choose whether to keep local or use the empty shared plan. Keeping local does not immediately push it, but a later local edit may replace the shared plan. Sync is last-write-wins, not conflict-free; simultaneous edits and old devices can overwrite changes.

### Backup / safety
- Local JSON backup export/copy.
- Restore from backup JSON.
- **More actions → Clear plan** asks for confirmation and recommends a backup. When signed in it first attempts to clear the shared workspace; when signed out it clears only this device and cloud data may return on sign-in. Daily reminder settings are kept; the app attempts to cancel ticket reminders on each device as its plan is cleared. A failed cloud request may have an uncertain outcome; check the shared plan before retrying.
- Corrupt local-data recovery screen (does not silently overwrite unreadable data).
- Import reconciliation keeps booking marks and edited ticket dates where ticket IDs still match, for either import choice. Adding a visit can change routes and invalidate old ticket IDs even when keeping existing visits; the choice warns before applying if booked marks or date edits would be removed.

### UI / app
- Branded loading screen animation.
- Butler-mascot app launcher icon assigned for Android mipmaps.
- Overview dashboard (month/visit/ticket counts, pending/booked stats, sync card, reminders card).

## Route rule examples

- Thrissur Dec 3 → Trivandrum Dec 4 (consecutive days):  
  `TIR → TCR`, `TCR → TVC`, `TVC → TIR`
- Trivandrum Dec 21 → Thrissur Dec 22 (consecutive days):  
  `TIR → TVC`, `TVC → TCR`, `TCR → TIR`
- Thrissur Dec 3 → Trivandrum Dec 6 (gap > 1 day):  
  `TIR → TCR`, `TCR → TIR`, `TIR → TVC`, `TVC → TIR`

## Hybrid travel planning

The generated travel plan uses deterministic routing and independent validation; AI is advisory and never edits campaign records. Gemini is the default AI provider; set `GEMINI_API_KEY` privately in Supabase to enable it. The dashboard separates Automatic Validation and AI Review, and offers Generate, Verify, Review Issues, Apply Verified Corrections, Regenerate and Copy All Routes. Confirmed location and doctor aliases can be managed from More actions. See [hybrid travel architecture and setup](docs/hybrid-travel.md).

## Tech stack

- Flutter (Material 3)
- Dart
- `shared_preferences` (local cache/settings)
- `supabase_flutter` (auth + sync + realtime)
- `flutter_local_notifications` local fork + `timezone` (local reminders; fork details in `third_party/flutter_local_notifications/UPSTREAM.md`)
- `intl` (date formatting)

## Project structure

```text
lib/
  main.dart                # App UI + state + sync/reminder wiring
  models.dart              # Domain models and normalization helpers
  route_planner.dart       # Ticket leg generation rules
  plan_parser.dart         # Tour plan text parser
  plan_import_policy.dart  # Keep/replace previews and ticket reconciliation
  plan_import_choice_dialog.dart # Explicit import choice and warnings
  storage.dart             # Local persistence, migration, backup/restore
  supabase_config.dart     # Supabase URL/key config (public anon/publishable key)
  supabase_sync.dart       # Supabase auth/sync/realtime service
  notification_service.dart# Daily + per-ticket local notifications

test/
  itinerary_test.dart      # Route/parser/reconcile tests
  plan_import_policy_test.dart # Keep/replace, duplicate, conflict and ticket tests
  plan_import_flow_test.dart # Import choice and cancellation widget tests
  storage_test.dart        # Storage migration/corrupt-data/backup tests
  widget_test.dart         # Basic app smoke tests

supabase/migrations/       # SQL migrations applied to Supabase project
assets/icon/app_icon.png   # Master app icon
```

## Supabase setup

The app is preconfigured for the prototype Supabase project in `lib/supabase_config.dart` (public key only; protected by RLS).

- Project ref: `oknfyhpxsytssvnssnpl`
- URL: `https://oknfyhpxsytssvnssnpl.supabase.co`
- Migration files: `supabase/migrations/`

Override at build/run time if needed:

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-or-publishable-key>
```

### Supabase notes
- Shared state table: `public.workspace_state` (single-row sync model used by the app).
- RLS is enabled and restricted to authenticated users.
- Email/password sign-in is enabled (MVP). Before production, add role-based access (manager/staff), tighter policies, and audit logging.
- Do **not** commit Supabase service-role keys or DB passwords.

## Android permissions / notifications

Manifest includes:
- `INTERNET` (Supabase sync)
- `POST_NOTIFICATIONS` (reminders)
- `RECEIVE_BOOT_COMPLETED` / `VIBRATE` (scheduled notification support)

The app asks for notification permission on first launch and also when enabling/sending reminders. Scheduled reminders also request Alarms & reminders access on supported Android versions. Reminder times currently use Asia/Kolkata.

## Build & run

Requires a recent Flutter stable SDK (Dart 3.6+ / Flutter 3.27+ recommended; this repo was developed against newer Flutter) and Android SDK.

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Build APK:

```bash
flutter build apk --release
```

> Note: Use a real release signing config before distributing APKs (Android release currently uses debug signing unless configured).

## Validation checklist (recommended)

- Import a real monthly plan and verify parsed visits.
- Verify generated ticket legs against actual camp schedule.
- Confirm booking status survives app restart.
- Confirm Supabase sign-in and two-device sync.
- Confirm daily reminder permission + delivery.
- Confirm per-ticket reminder add/edit/remove and delivery.
- Confirm backup export/restore.

## Known limitations / next production steps

- No role-based manager/staff permissions yet (authenticated users share workspace).
- No audit log (who changed what/when) beyond basic timestamps.
- No automatic train booking / IRCTC / PNR integration.
- Manual routes remain explicit free text; automatic campaign locations use the bundled Kerala station dataset and confirmed aliases. See [station data](docs/kerala-stations.md) for provenance and limitations.
- No patient/medical records stored (by design).
- Supabase project/config should be reviewed for company ownership and production security policies.
- Full on-device QA and release signing/distribution setup still required.

## Change log

See [`changes.md`](./changes.md) for commit-by-commit changes.
