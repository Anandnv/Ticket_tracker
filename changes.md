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
