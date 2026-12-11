# Build status

Flutter/Dart was **not** available in the sandbox used for these changes, so `flutter pub get`, `flutter analyze`, `flutter test`, and APK builds were **not** executed here.

What was done instead:

- Static code review and refactor of the Dart/Flutter source.
- Added/updated unit and widget tests to cover the fixed behavior (route planner, parser, storage reconciliation/migration, corrupt-data handling).
- Added a GitHub Actions CI workflow (`.github/workflows/flutter_ci.yml`) to run `flutter analyze` and `flutter test` on push/PR.
- Added Supabase sync code (auth + shared `workspace_state` sync + realtime subscription) and daily local reminder notification code (Android permission + scheduled notification).
- Created a Supabase project and applied the SQL migrations via Supabase tools (see `supabase/migrations/` and `changes.md` for details).

Before use, run on a machine with Flutter installed:

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Then validate:
- sign-in/sync across two devices (same Supabase project),
- notification permission prompt and daily reminder delivery on Android,
- generated ticket routes and travel-date suggestions against real camp plans.
