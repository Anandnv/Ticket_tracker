# Karunya Camp Travel Desk — Android MVP prototype

A Flutter prototype for tracking doctor travel tickets for Karunya Hrudayalaya / Swizton Medcare camp visits.

## What this prototype does

- Starts with the December 2026 tour plan shared in the conversation.
- Imports the same text-style tour plan, parses it, and displays a review step before replacing the current plan.
- Allows visits to be added, edited, or removed in the Tour plan tab.
- Generates a ticket checklist for each doctor and camp sequence.
- Lets staff mark a ticket booked/pending and edit the suggested train travel date.
- Saves a local cache on device using `shared_preferences` (works offline).
- Syncs the shared plan and booking status to Supabase when signed in (email/password staff sign-in).
- Supports daily local pending-ticket reminder notifications (with Android notification permission).
- Includes tests for route generation, parser behavior, storage migration/reconciliation, and basic app launch.

## Route rules currently implemented

- Tirur is the home station (`TIR`); Thrissur is `TCR`; Trivandrum is `TVC`.
- For each doctor, visits are sorted by date.
- Consecutive-day visits are treated as one trip and linked in date order. For example: `TIR → TVC → TCR → TIR`.
- If the next visit is more than one day later, the current trip returns to Tirur, and the later trip starts from Tirur.
- A return-to-Tirur leg is generated at the end of every trip.
- Suggested train travel dates are defaults only. The tour plan provides camp dates, not train departure times, so staff must check and edit the date against the actual itinerary.

## Important: not production-ready yet

This is a working prototype for review and field validation. Cloud sync and local reminders are wired in code, but the app has **not** been verified on a Flutter-capable device in this sandbox (no APK build / no on-device test run here).

- **Cloud sync (Supabase):** Shared workspace table (`workspace_state`) with email/password sign-in and authenticated RLS policies. A local cache remains on-device for offline use.
- **Reminders:** Daily local pending-ticket notifications are supported (Android notification permission required; reminder time configurable in-app).
- **Still needed before production use:** role-based access (manager/staff roles), production auth hardening, backup/retention/deletion policy, audit logging, QA on real devices, and release signing/Play-distribution setup.

Doctor travel schedules are sensitive operational/personal data; only authorized staff should be able to access them.

## Build on a machine with Flutter installed

Requires a recent Flutter stable SDK (Flutter 3.27+ / Dart 3.6+; the committed `pubspec.lock` was resolved with Flutter 3.47 / Dart 3.13) and Android SDK. From this folder:

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

### Supabase configuration

The app is preconfigured for the Supabase project created for this prototype (`oknfyhpxsytssvnssnpl`, ap-south-1) in `lib/supabase_config.dart` (public anon key only; protected by RLS). You can override at build/run time:

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-or-publishable-key>
```

The required DB schema is in `supabase/migrations/` (also applied to the configured project).

If the Android wrapper is missing or incomplete, regenerate it with:

```bash
flutter create --platforms=android --org com.karunya --project-name karunya_camp_travel .
```

An Android release APK can be built after Firebase configuration and a real release signing config are set up:

```bash
flutter build apk --release
```

## Project files

- `lib/main.dart` — app UI, tour-plan text parser, local persistence, and route-generation logic.
- `test/itinerary_test.dart` — route and sample-import tests.
- `pubspec.yaml` — Flutter package configuration.
