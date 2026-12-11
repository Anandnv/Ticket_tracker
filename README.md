# Karunya Camp Travel Desk — Android MVP prototype

A Flutter prototype for tracking doctor travel tickets for Karunya Hrudayalaya / Swizton Medcare camp visits.

## What this prototype does

- Starts with the December 2026 tour plan shared in the conversation.
- Imports the same text-style tour plan, parses it, and displays a review step before replacing the current plan.
- Allows visits to be added, edited, or removed in the Tour plan tab.
- Generates a ticket checklist for each doctor and camp sequence.
- Lets staff mark a ticket booked/pending and edit the suggested train travel date.
- Saves the current prototype data on that phone using `shared_preferences`.
- Includes route-engine tests for both city orders and for trips separated by more than one day.

## Route rules currently implemented

- Tirur is the home station (`TIR`); Thrissur is `TCR`; Trivandrum is `TVC`.
- For each doctor, visits are sorted by date.
- Consecutive-day visits are treated as one trip and linked in date order. For example: `TIR → TVC → TCR → TIR`.
- If the next visit is more than one day later, the current trip returns to Tirur, and the later trip starts from Tirur.
- A return-to-Tirur leg is generated at the end of every trip.
- Suggested train travel dates are defaults only. The tour plan provides camp dates, not train departure times, so staff must check and edit the date against the actual itinerary.

## Important: not production-ready yet

This is the first local prototype so the organization can review the workflow and route suggestions. Data is currently stored **on one device only**. Shared manager/staff sign-in, online synchronization, access control, and scheduled Android notifications have **not** been connected yet. The prototype must not be used as the only source of truth for real ticket bookings.

The next implementation step is to connect a company-owned Firebase project (Firebase Authentication + Firestore) and add daily pending-ticket reminders. Before launch, configure role-based access, backups, notification permissions, and a deletion/retention policy. Doctor travel schedules are sensitive operational/personal data; only authorized staff should be able to access them.

## Build on a machine with Flutter installed

Requires a recent Flutter stable SDK (Flutter 3.27+ / Dart 3.6+; the committed `pubspec.lock` was resolved with Flutter 3.47 / Dart 3.13) and Android SDK. From this folder:

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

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
